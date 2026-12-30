//! O protocolo Varanda: HTTP na rede de casa, descrito em PROTOCOLO.md.
use crate::http::{self, OutOfRange, Request};
use crate::journal;
use crate::lang::Lang;
use crate::roku::{self, Tv};
use crate::services::{self, Desk};
use crate::session::{Config, ReadError, Session, Stats, Wanted, CACHE_SUFFIX};
use crate::util::{hex, is_local, json, home_address, local_toward, lock, random_bytes, same_secret, save_private, unhex};
use std::collections::HashMap;
use std::io;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

pub const PORT: u16 = 11480;
pub const TEXT_FONT: &[u8] = include_bytes!("../desktop/text.ttf");
pub const TITLE_FONT: &[u8] = include_bytes!("../desktop/titulo.ttf");
pub const STRONG_FONT: &[u8] = include_bytes!("../desktop/strong.ttf");
const PAGE: &str = include_str!("painel.html");
const ART_HOSTS: [&str; 2] = ["images.metahub.space", "image.tmdb.org"];
const MAX_CONNECTIONS: usize = 48;
/// Do limite acima, quanto cabe a este aparelho e a cada TV conectada; o resto da casa divide `MAX_STRANGERS`.
const MAX_KNOWN: usize = 20;
const MAX_STRANGER: usize = 8;
const MAX_STRANGERS: usize = 20;
/// Quanto tempo a pessoa tem para dizer sim na TV.
const OFFER_LASTS: Duration = Duration::from_secs(300);
/// Sem notícias da TV por esse tempo, o vídeo é encerrado e apagado.
const ABANDONED: Duration = Duration::from_secs(180);
const PAIRED_FILE: &str = "pareados.txt";
const SHARING_FILE: &str = "compartilhar.txt";

pub struct Options {
    pub port: u16,
    /// Onde ficam as TVs conectadas.
    pub data_dir: PathBuf,
    /// Nome deste aparelho, mostrado na TV.
    pub name: String,
    pub session: Config,
}

#[derive(Clone)]
struct Paired {
    token: String,
    tv: Tv,
}

#[derive(Default)]
struct Tvs {
    paired: Vec<Paired>,
    /// Oferecidas, à espera do sim na TV.
    offered: Vec<(Paired, Instant)>,
    found: Vec<Tv>,
    searching: bool,
}

impl Tvs {
    /// A chave é de uma TV conectada, usada do endereço dela.
    fn has(&self, token: &str, from: IpAddr) -> bool {
        self.paired.iter().any(|p| p.tv.ip == from && same_secret(&p.token, token))
    }
}

/// Por que um vídeo não abriu.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Refusal {
    Stopped,
    Forgotten,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Link {
    New,
    /// Esperando o sim na TV.
    Waiting,
    Connected,
}

/// Tudo o que o painel mostra.
#[derive(Clone, Default)]
pub struct View {
    pub address: Option<String>,
    pub searching: bool,
    pub sharing: bool,
    pub tvs: Vec<(Tv, Link)>,
    pub video: Option<Stats>,
}

pub struct Server {
    options: Options,
    /// Só quem abriu o programa conhece esta chave; ela libera o painel.
    pub control: String,
    pub port: u16,
    tvs: Mutex<Tvs>,
    current: Mutex<Option<Arc<Session>>>,
    stopped: AtomicBool,
    /// Conexões abertas por endereço.
    connections: Mutex<HashMap<IpAddr, usize>>,
    /// Configuração dos serviços da TV.
    pub desk: Arc<Desk>,
}

impl Server {
    pub fn start(options: Options) -> io::Result<Arc<Self>> {
        let port = options.port;
        let started = Self::begin(options);
        match &started {
            Ok(server) => {
                let known = lock(&server.tvs).paired.len();
                journal::note(format!("Servidor ligado em {}. TVs conectadas: {known}.", server.address().unwrap_or_else(|| "nenhuma rede".into())));
            }
            Err(problem) => journal::note(format!("O servidor não ligou na porta {port}: {problem}")),
        }
        started
    }

    fn begin(options: Options) -> io::Result<Arc<Self>> {
        std::fs::create_dir_all(&options.data_dir)?;
        std::fs::create_dir_all(&options.session.cache_dir)?;
        let listener = TcpListener::bind((Ipv4Addr::UNSPECIFIED, options.port))?;
        clear_leftovers(&options.session.cache_dir);
        let paired = std::fs::read_to_string(options.data_dir.join(PAIRED_FILE)).map(|text| text.lines().filter_map(read_paired).collect()).unwrap_or_default();
        if let Ok(choice) = std::fs::read_to_string(options.data_dir.join(SHARING_FILE)) {
            options.session.sharing.store(choice.trim() == "sim", Relaxed);
        }
        let server = Arc::new(Self {
            port: listener.local_addr()?.port(),
            desk: Desk::new(&options.name),
            options,
            control: hex(&random_bytes::<16>()),
            tvs: Mutex::new(Tvs { paired, ..Tvs::default() }),
            current: Mutex::default(),
            stopped: AtomicBool::new(false),
            connections: Mutex::default(),
        });
        let accepting = Arc::clone(&server);
        thread::spawn(move || accepting.accept(&listener));
        let watching = Arc::clone(&server);
        thread::spawn(move || watching.watch());
        server.search();
        Ok(server)
    }

    pub fn stop(&self) {
        if !self.stopped.swap(true, Relaxed) {
            journal::note("Servidor desligado.");
        }
        self.close(None);
        // Acorda quem espera conexões, para soltar a porta.
        let _ = TcpStream::connect_timeout(&SocketAddr::from((Ipv4Addr::LOCALHOST, self.port)), Duration::from_secs(1));
    }

    /// Encerra e apaga o vídeo aberto, sem desligar o servidor.
    pub fn close_video(&self) {
        self.close(None);
    }

    pub fn is_stopped(&self) -> bool {
        self.stopped.load(Relaxed)
    }

    /// Espera até alguém desligar o servidor.
    pub fn wait(&self) {
        while !self.stopped.load(Relaxed) {
            thread::sleep(Duration::from_millis(200));
        }
    }

    pub fn panel(&self) -> String {
        format!("http://127.0.0.1:{}/#{}", self.port, self.control)
    }

    pub fn address(&self) -> Option<String> {
        home_address().map(|ip| self.address_on(ip))
    }

    fn address_on(&self, ip: IpAddr) -> String {
        format!("http://{ip}:{}", self.port)
    }

    fn accept(self: Arc<Self>, listener: &TcpListener) {
        for stream in listener.incoming() {
            if self.stopped.load(Relaxed) {
                return;
            }
            let Ok(stream) = stream else {
                thread::sleep(Duration::from_millis(50));
                continue;
            };
            let Some(from) = stream.peer_addr().ok().map(|a| a.ip()).filter(|ip| is_local(*ip)) else { continue };
            let known = self.known_tvs();
            {
                let mut open = lock(&self.connections);
                if !has_room(&open, from, |ip| ip.is_loopback() || known.contains(&ip)) {
                    continue;
                }
                *open.entry(from).or_default() += 1;
            }
            let server = Arc::clone(&self);
            thread::spawn(move || {
                let guard = Slot(server, from);
                let _ = guard.0.attend(stream);
            });
        }
    }

    /// As TVs conectadas e as que ainda têm prazo para dizer sim: a primeira conexão delas também precisa de lugar.
    fn known_tvs(&self) -> Vec<IpAddr> {
        let tvs = lock(&self.tvs);
        let waiting = tvs.offered.iter().filter(|(_, at)| at.elapsed() < OFFER_LASTS).map(|(p, _)| p.tv.ip);
        tvs.paired.iter().map(|p| p.tv.ip).chain(waiting).collect()
    }

    fn watch(&self) {
        let mut told: Option<(String, &str, Instant)> = None;
        while !self.stopped.load(Relaxed) {
            thread::sleep(Duration::from_secs(2));
            self.follow_video(&mut told);
            let idle = lock(&self.current).as_ref().filter(|s| s.idle() > ABANDONED).map(|s| s.id.clone());
            if idle.is_some() {
                journal::note("A TV parou de pedir o vídeo.");
                self.close(idle.as_deref());
            }
        }
    }

    /// Anota cada mudança de situação do vídeo e, no meio delas, um resumo por minuto.
    fn follow_video(&self, told: &mut Option<(String, &'static str, Instant)>) {
        let Some((id, stats)) = lock(&self.current).as_ref().map(|s| (s.id.clone(), s.stats())) else { return };
        if told.as_ref().is_some_and(|(before, state, when)| *before == id && *state == stats.state && when.elapsed() < Duration::from_secs(60)) {
            return;
        }
        journal::note(format!("Vídeo: {}.", tell(&stats)));
        *told = Some((id, stats.state, Instant::now()));
    }

    /// Como o servidor está agora, para o relatório.
    pub fn summary(&self) -> String {
        let View { address, sharing, tvs, video, .. } = self.view();
        let mut out = format!("Servidor ligado em {}
Compartilhar: {}
", address.unwrap_or_else(|| "nenhuma rede".into()), if sharing { "sim" } else { "não" });
        for (tv, link) in tvs {
            let state = match link {
                Link::New => "encontrada, não conectada",
                Link::Waiting => "esperando confirmação",
                Link::Connected => "conectada",
            };
            out += &format!("TV {}: {state}\n", tv.ip);
        }
        out + &video.map_or_else(|| "Nenhum vídeo aberto".into(), |stats| format!("Vídeo: {}", tell(&stats)))
    }

    // ---- vídeo ----

    fn session(&self, id: &str) -> Option<Arc<Session>> {
        lock(&self.current).as_ref().filter(|s| same_secret(&s.id, id)).map(Arc::clone)
    }

    /// Um vídeo por vez: abrir outro encerra o anterior. O mesmo vídeo continua de onde estava.
    /// Nada se o servidor já foi desligado ou a TV acabou de ser desconectada: ninguém encerraria esse vídeo depois.
    fn open(&self, wanted: Wanted, token: &str, from: IpAddr) -> Result<Arc<Session>, Refusal> {
        let mut current = lock(&self.current);
        if self.stopped.load(Relaxed) {
            return Err(Refusal::Stopped);
        }
        // Quem desconecta tira a TV da lista e só depois encerra o vídeo, que espera por `current`.
        if !lock(&self.tvs).has(token, from) {
            return Err(Refusal::Forgotten);
        }
        if let Some(session) = current.as_ref() {
            if session.wanted.hash == wanted.hash && session.wanted.file == wanted.file && session.stats().error.is_none() {
                session.touch();
                return Ok(Arc::clone(session));
            }
            journal::note(format!("Vídeo trocado: {}.", tell(&session.stats())));
            session.stop();
        }
        journal::note(format!("A TV pediu um vídeo, a partir de {:.0}%. Trackers no link: {}.", wanted.resume * 100.0, wanted.trackers.len()));
        let session = Session::open(wanted, self.options.session.clone());
        *current = Some(Arc::clone(&session));
        Ok(session)
    }

    fn close(&self, id: Option<&str>) {
        let mut current = lock(&self.current);
        if current.as_ref().is_some_and(|s| id.is_none_or(|id| s.id == id)) {
            if let Some(session) = current.take() {
                journal::note(format!("Vídeo fechado: {}.", tell(&session.stats())));
                session.stop();
            }
        }
    }

    // ---- TVs ----

    pub fn search(self: &Arc<Self>) {
        if std::mem::replace(&mut lock(&self.tvs).searching, true) {
            return;
        }
        let server = Arc::clone(self);
        thread::spawn(move || {
            let found = roku::discover();
            journal::note(format!("Procura de TVs: {}.", if found.is_empty() { "nenhuma respondeu".into() } else { found.iter().map(|tv| tv.ip.to_string()).collect::<Vec<_>>().join(", ") }));
            let mut tvs = lock(&server.tvs);
            tvs.found = found;
            tvs.searching = false;
        });
    }

    pub fn offer(&self, ip: IpAddr) -> bool {
        let known = lock(&self.tvs).found.iter().find(|tv| tv.ip == ip).cloned();
        // O endereço que a TV alcança: com VPN, o da saída para a internet seria outro.
        let (Some(tv), Some(address)) = (known.or_else(|| roku::identify(ip)), local_toward(ip).map(|own| self.address_on(own))) else {
            journal::note(format!("Conectar {ip}: nenhuma Roku respondeu nesse endereço."));
            return false;
        };
        let token = hex(&random_bytes::<16>());
        if !roku::offer(ip, &address, &token, &self.options.name) {
            journal::note(format!("Conectar {ip}: o Varanda não respondeu. A tela Torrents estava fechada?"));
            return false;
        }
        journal::note(format!("Conectar {ip}: esperando confirmação na TV."));
        let mut tvs = lock(&self.tvs);
        tvs.offered.retain(|(p, _)| p.tv.ip != ip);
        tvs.offered.push((Paired { token, tv }, Instant::now()));
        true
    }

    /// Confere a chave da TV. O primeiro uso confirma a conexão, e só vale vindo da própria TV e dentro do prazo:
    /// a chave viaja sem criptografia, e outro aparelho pode tê-la lido. Pelo mesmo motivo, depois ela continua valendo
    /// só no endereço da TV: se ele mudar, é preciso conectar de novo.
    fn authorized(&self, request: &Request, from: IpAddr) -> bool {
        let Some(token) = request.bearer() else { return false };
        let mut tvs = lock(&self.tvs);
        if tvs.has(token, from) {
            return true;
        }
        tvs.offered.retain(|(_, at)| at.elapsed() < OFFER_LASTS);
        let Some(at) = tvs.offered.iter().position(|(p, _)| p.tv.ip == from && same_secret(&p.token, token)) else { return false };
        let (new, _) = tvs.offered.swap_remove(at);
        journal::note(format!("TV {} conectada.", new.tv.ip));
        tvs.paired.retain(|p| p.tv.ip != new.tv.ip);
        tvs.paired.push(new);
        self.save(&tvs.paired);
        true
    }

    fn save(&self, paired: &[Paired]) {
        let text: String = paired.iter().map(|p| format!("{} {} {}\n", p.token, p.tv.ip, p.tv.name)).collect();
        if let Err(problem) = save_private(&self.options.data_dir.join(PAIRED_FILE), &text) {
            journal::note(format!("Não foi possível guardar as TVs conectadas: {problem}"));
        }
    }

    pub fn share(&self, on: bool) {
        self.options.session.sharing.store(on, Relaxed);
        journal::note(if on { "Compartilhar: ligado." } else { "Compartilhar: desligado." });
        if let Err(problem) = std::fs::write(self.options.data_dir.join(SHARING_FILE), if on { "sim" } else { "nao" }) {
            journal::note(format!("Não foi possível guardar a escolha de compartilhar: {problem}"));
        }
    }

    pub fn forget(&self, ip: IpAddr) {
        journal::note(format!("TV {ip} desconectada."));
        let mut tvs = lock(&self.tvs);
        tvs.paired.retain(|p| p.tv.ip != ip);
        tvs.offered.retain(|(p, _)| p.tv.ip != ip);
        self.save(&tvs.paired);
        drop(tvs);
        self.close(None);
    }

    // ---- pedidos ----

    fn attend(self: &Arc<Self>, mut stream: TcpStream) -> io::Result<()> {
        let Some(request) = http::read_request(&mut stream) else { return Ok(()) };
        let from = stream.peer_addr()?.ip();
        let local = from.is_loopback();
        let parts: Vec<&str> = request.path.trim_start_matches('/').split('/').collect();
        match (request.method.as_str(), parts.as_slice()) {
            ("GET", ["v1", "ola"]) => {
                let paired = self.authorized(&request, from);
                // O nome costuma ser o do aparelho: só quem está conectado precisa dele.
                let text = format!(r#"{{"app":"varanda-servidor","protocol":1,"version":{},"name":{},"paired":{paired}}}"#, json(env!("CARGO_PKG_VERSION")), json(if paired { &self.options.name } else { "" }));
                reply(&mut stream, 200, &text)
            }
            ("GET" | "HEAD", ["v1", "stream", file]) => {
                let id = file.split('.').next().unwrap_or_default();
                match self.session(id) {
                    Some(session) => self.stream(stream, &request, &session),
                    None => problem(&mut stream, 404, "closed"),
                }
            }
            (_, ["v1", "sessions", ..]) if !self.authorized(&request, from) => {
                journal::note(format!("Pedido recusado: {} não está conectada a este servidor, ou mudou de endereço.", from));
                problem(&mut stream, 401, "token")
            }
            ("POST", ["v1", "sessions"]) => match read_wanted(&request) {
                Some(wanted) => match self.open(wanted, request.bearer().unwrap_or_default(), from) {
                    Ok(session) => reply(&mut stream, 201, &describe(&session)),
                    Err(Refusal::Stopped) => problem(&mut stream, 503, "closed"),
                    Err(Refusal::Forgotten) => problem(&mut stream, 401, "token"),
                },
                None => problem(&mut stream, 400, "request"),
            },
            ("GET", ["v1", "sessions", id]) => match self.session(id) {
                Some(session) => {
                    session.touch();
                    reply(&mut stream, 200, &describe(&session))
                }
                None => problem(&mut stream, 404, "closed"),
            },
            ("DELETE", ["v1", "sessions", id]) => {
                self.close(Some(id));
                http::respond(&mut stream, 204, "text/plain", "", b"")
            }
            ("GET", [""]) if local => http::respond(&mut stream, 200, "text/html; charset=utf-8", "Content-Security-Policy: default-src 'none'; img-src 'self' https://images.metahub.space https://image.tmdb.org; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; font-src 'self'; frame-ancestors 'none'\r\n", request_lang(&request).page(PAGE).as_bytes()),
            ("GET", ["letra", name]) if local => http::respond(&mut stream, 200, "font/ttf", "", match *name { "titulo.ttf" => TITLE_FONT, "forte.ttf" => STRONG_FONT, _ => TEXT_FONT }),
            ("GET", ["icone", name]) if local && services::icon(name).is_some() => http::respond(&mut stream, 200, "image/png", "", services::icon(name).unwrap_or_default()),
            (method, ["painel", action]) if local && self.controls(&request) => self.control_panel(&mut stream, method, action, &request),
            _ => problem(&mut stream, 404, "path"),
        }
    }

    /// Pedido do próprio painel: chave certa e endereço local, para outro site não se passar por ele.
    fn controls(&self, request: &Request) -> bool {
        let host = format!("127.0.0.1:{}", self.port);
        request.header("host") == Some(host.as_str()) && request.header("x-varanda-painel").is_some_and(|key| same_secret(key, &self.control))
    }

    fn control_panel(self: &Arc<Self>, stream: &mut TcpStream, method: &str, action: &str, request: &Request) -> io::Result<()> {
        let form = request.form();
        let ip = form.iter().find(|(k, _)| k == "ip").and_then(|(_, v)| v.trim().parse::<IpAddr>().ok()).filter(|ip| is_local(*ip));
        match (method, action, ip) {
            ("GET", "estado", _) => reply(stream, 200, &self.panel_state()),
            ("GET", "relatorio", _) => http::respond(stream, 200, "text/plain; charset=utf-8", "", journal::report(&self.summary()).as_bytes()),
            ("GET", "guias", _) => reply(stream, 200, &services::guides_json(request_lang(request))),
            ("GET", "servicos", _) => {
                self.desk.poke();
                reply(stream, 200, &self.desk.to_json())
            }
            ("POST", "entrar", Some(ip)) => reply(stream, 200, &format!(r#"{{"ok":{}}}"#, self.desk.enter(ip))),
            ("POST", "enviar", _) => {
                let get = |name: &str| form.iter().find(|(k, _)| k == name).map_or("", |(_, v)| v.as_str());
                reply(stream, 200, &format!(r#"{{"ok":{}}}"#, self.desk.send(get("servico"), get("texto"))))
            }
            ("POST", "procurar", _) => {
                self.search();
                reply(stream, 200, r#"{"ok":true}"#)
            }
            ("POST", "conectar", Some(ip)) => reply(stream, 200, &format!(r#"{{"ok":{}}}"#, self.offer(ip))),
            ("POST", "esquecer", Some(ip)) => {
                self.forget(ip);
                reply(stream, 200, r#"{"ok":true}"#)
            }
            ("POST", "compartilhar", _) => {
                self.share(form.iter().any(|(k, v)| k == "ligado" && v == "1"));
                reply(stream, 200, r#"{"ok":true}"#)
            }
            ("POST", "parar", _) => {
                self.close(None);
                reply(stream, 200, r#"{"ok":true}"#)
            }
            ("POST", "desligar", _) => {
                reply(stream, 200, r#"{"ok":true}"#)?;
                self.stop();
                Ok(())
            }
            _ => problem(stream, 400, "request"),
        }
    }

    pub fn view(&self) -> View {
        let tvs = lock(&self.tvs);
        let mut all = tvs.found.clone();
        for paired in &tvs.paired {
            if !all.iter().any(|tv| tv.ip == paired.tv.ip) {
                all.push(paired.tv.clone());
            }
        }
        let state = |tv: &Tv| {
            if tvs.paired.iter().any(|p| p.tv.ip == tv.ip) {
                Link::Connected
            } else if tvs.offered.iter().any(|(p, at)| p.tv.ip == tv.ip && at.elapsed() < OFFER_LASTS) {
                Link::Waiting
            } else {
                Link::New
            }
        };
        let all = all.into_iter().map(|tv| (state(&tv), tv)).map(|(link, tv)| (tv, link)).collect();
        let searching = tvs.searching;
        drop(tvs);
        let video = lock(&self.current).as_ref().map(|s| s.stats());
        View { address: self.address(), searching, sharing: self.options.session.sharing.load(Relaxed), tvs: all, video }
    }

    fn panel_state(&self) -> String {
        let View { address, searching, sharing, tvs, .. } = self.view();
        let list: Vec<String> = tvs
            .iter()
            .map(|(tv, link)| {
                let state = match link {
                    Link::New => "nova",
                    Link::Waiting => "esperando",
                    Link::Connected => "conectada",
                };
                format!(r#"{{"ip":"{}","nome":{},"estado":"{state}"}}"#, tv.ip, json(&tv.name))
            })
            .collect();
        let video = lock(&self.current).as_ref().map_or_else(|| "null".into(), describe);
        let address = address.map_or_else(|| "null".into(), |a| json(&a));
        format!(r#"{{"nome":{},"endereco":{address},"procurando":{searching},"compartilhar":{sharing},"tvs":[{}],"video":{video}}}"#, json(&self.options.name), list.join(","))
    }

    fn stream(&self, mut stream: TcpStream, request: &Request, session: &Arc<Session>) -> io::Result<()> {
        session.touch();
        let Some(file) = session.file(Duration::from_secs(60)) else {
            journal::note("A TV pediu os bytes, mas o torrent ainda não foi encontrado.");
            return problem(&mut stream, 503, "searching");
        };
        let (status, start, end, extra) = match http::parse_range(request.header("range"), file.size) {
            Ok(Some((start, end))) => (206, start, end, format!("Accept-Ranges: bytes\r\nContent-Range: bytes {start}-{end}/{}\r\n", file.size)),
            Ok(None) => (200, 0, file.size - 1, "Accept-Ranges: bytes\r\n".to_string()),
            Err(OutOfRange) => return http::respond(&mut stream, 416, "text/plain", &format!("Content-Range: bytes */{}\r\n", file.size), b""),
        };
        stream.set_nonblocking(true)?;
        let _ = stream.set_nodelay(true);
        let alive = || !session.is_stopped() && session.idle() < ABANDONED;
        http::send_all(&mut stream, http::head(status, file.mime(), end - start + 1, &extra).as_bytes(), alive)?;
        if request.method == "HEAD" {
            return Ok(());
        }
        journal::note(format!("A TV lê a partir de {:.1}% do arquivo.", start as f64 * 100.0 / file.size as f64));
        let reader = session.reader();
        let mut buffer = vec![0; 256 * 1024];
        let mut position = start;
        while position <= end {
            let want = buffer.len().min((end - position + 1).min(buffer.len() as u64) as usize);
            match reader.read(position, &mut buffer[..want], Duration::from_secs(1)) {
                Ok(count) => {
                    http::send_all(&mut stream, &buffer[..count], alive)?;
                    session.touch();
                    position += count as u64;
                }
                // Ainda baixando: continua só se a TV não desistiu desta conexão.
                Err(ReadError::TimedOut) if alive() && still_open(&stream) => {}
                Err(ReadError::Disk) => {
                    journal::note("Falha ao ler o vídeo do disco.");
                    return Ok(());
                }
                Err(_) => return Ok(()),
            }
        }
        // Espera a TV receber o fim antes de fechar.
        stream.set_nonblocking(false)?;
        stream.shutdown(std::net::Shutdown::Write)
    }
}

/// Devolve a vaga da conexão ao terminar, mesmo se algo falhar no meio.
struct Slot(Arc<Server>, IpAddr);

impl Drop for Slot {
    fn drop(&mut self) {
        let mut open = lock(&self.0.connections);
        if let Some(count) = open.get_mut(&self.1) {
            *count -= 1;
            if *count == 0 {
                open.remove(&self.1);
            }
        }
    }
}

/// Cabe mais uma conexão de `from`? Um aparelho sozinho não pode ocupar as vagas da TV e do painel.
fn has_room(open: &HashMap<IpAddr, usize>, from: IpAddr, known: impl Fn(IpAddr) -> bool) -> bool {
    let own = open.get(&from).copied().unwrap_or(0);
    if open.values().sum::<usize>() >= MAX_CONNECTIONS {
        return false;
    }
    if known(from) {
        return own < MAX_KNOWN;
    }
    own < MAX_STRANGER && open.iter().filter(|(ip, _)| !known(**ip)).map(|(_, count)| count).sum::<usize>() < MAX_STRANGERS
}

fn still_open(stream: &TcpStream) -> bool {
    match stream.peek(&mut [0]) {
        Ok(count) => count > 0,
        Err(e) => e.kind() == io::ErrorKind::WouldBlock,
    }
}

fn reply(stream: &mut TcpStream, status: u16, text: &str) -> io::Result<()> {
    http::respond(stream, status, "application/json; charset=utf-8", "", text.as_bytes())
}

fn problem(stream: &mut TcpStream, status: u16, code: &str) -> io::Result<()> {
    reply(stream, status, &format!(r#"{{"error":"{code}"}}"#))
}

/// A situação do vídeo em uma frase, sem o nome dele.
fn tell(stats: &Stats) -> String {
    let megas = |bytes: u64| format!("{:.1} MB", bytes as f64 / 1_048_576.0);
    let state = match (stats.error, stats.state) {
        (Some("disk"), _) => "falta espaço em disco",
        (Some("empty"), _) => "o torrent não tem vídeo",
        (Some("unsupported"), _) => "tipo de torrent não aceito",
        (Some(other), _) => other,
        (None, "searching") => "procurando quem tem o arquivo",
        (None, "buffering") => "preparando o começo",
        (None, _) => "pronto para tocar",
    };
    let mut out = format!("{state}, {}%, conexões: {}, {}/s, baixado {}, enviado {}", stats.percent, stats.peers, megas(stats.speed), megas(stats.downloaded), megas(stats.uploaded));
    if stats.size > 0 {
        out += &format!(", arquivo .{} de {}", stats.extension, megas(stats.size));
    }
    out
}

fn describe(session: &Arc<Session>) -> String {
    let Stats { state, error, name, extension, size, peers, speed, percent, downloaded, uploaded, title, art } = session.stats();
    let id = &session.id;
    let safe = !extension.is_empty() && extension.len() <= 5 && extension.bytes().all(|b| b.is_ascii_alphanumeric());
    let end = if safe { format!(".{extension}") } else { String::new() };
    format!(
        r#"{{"id":"{id}","state":"{state}","error":{},"stream":"/v1/stream/{id}{end}","name":{},"size":{size},"peers":{peers},"speed":{speed},"percent":{percent},"downloaded":{downloaded},"uploaded":{uploaded},"title":{},"art":{}}}"#,
        error.map_or_else(|| "null".into(), json),
        json(&name),
        json(&title),
        json(&art)
    )
}

/// O painel fala o idioma do navegador que o abriu.
fn request_lang(request: &Request) -> Lang {
    Lang::of(request.header("accept-language").unwrap_or_default())
}

fn read_wanted(request: &Request) -> Option<Wanted> {
    let mut wanted = Wanted { file: -1, ..Wanted::default() };
    let mut has_hash = false;
    for (key, value) in request.form() {
        match key.as_str() {
            "hash" => {
                wanted.hash = unhex(&value)?;
                has_hash = true;
            }
            "file" => wanted.file = value.parse().ok()?,
            "name" => wanted.name = value.chars().take(300).collect(),
            "resume" => wanted.resume = value.parse::<f64>().ok().filter(|r| (0.0..=1.0).contains(r))?,
            "title" => wanted.title = value.chars().filter(|c| !c.is_control()).take(200).collect(),
            "art" => wanted.art = read_art(value),
            "tr" if wanted.trackers.len() < 30 => wanted.trackers.push(value),
            _ => {}
        }
    }
    has_hash.then_some(wanted)
}

/// O endereço da imagem vem da rede: só valem os dois sites de capas que o app da TV usa.
fn read_art(value: String) -> String {
    let known = ART_HOSTS.iter().any(|host| value.strip_prefix("https://").and_then(|rest| rest.strip_prefix(host)).is_some_and(|path| path.starts_with('/')));
    let plain = value.len() <= 300 && value.bytes().all(|b| b.is_ascii_alphanumeric() || b"/:._-".contains(&b));
    if known && plain { value } else { String::new() }
}

fn read_paired(line: &str) -> Option<Paired> {
    let mut parts = line.splitn(3, ' ');
    let (token, ip, name) = (parts.next()?, parts.next()?, parts.next()?);
    unhex::<16>(token)?;
    Some(Paired { token: token.into(), tv: Tv { ip: ip.parse().ok()?, name: name.into() } })
}

/// Vídeos que sobraram de um desligamento brusco. Só apaga arquivos com o nome que este programa cria.
pub fn clear_leftovers(dir: &Path) {
    for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
        let name = entry.file_name();
        let ours = name.to_str().and_then(|n| n.strip_suffix(CACHE_SUFFIX)).is_some_and(|id| unhex::<16>(id).is_some());
        if ours {
            let _ = std::fs::remove_file(entry.path());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A política de segurança do painel só aceita imagens de dois sites: uma embutida no estilo ficaria em branco.
    #[test]
    fn the_panel_has_no_embedded_images() {
        assert!(!PAGE.contains("data:image"));
    }
    use std::io::{Read, Write};

    fn server(name: &str) -> (Arc<Server>, PathBuf) {
        let dir = std::env::temp_dir().join(format!("varanda-servidor-{name}-{}", std::process::id()));
        let session = Config { cache_dir: dir.join("cache"), cache_bytes: 1 << 30, upload_rate: 0, sharing: Default::default(), public_network: false, allow_local: true };
        (Server::start(Options { port: 0, data_dir: dir.clone(), name: "Teste".into(), session }).unwrap(), dir)
    }

    fn hello(server: &Server, token: &str) -> String {
        let mut stream = TcpStream::connect(("127.0.0.1", server.port)).unwrap();
        stream.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
        write!(stream, "GET /v1/ola HTTP/1.1\r\nAuthorization: Bearer {token}\r\n\r\n").unwrap();
        let mut reply = String::new();
        stream.read_to_string(&mut reply).unwrap();
        reply
    }

    #[test]
    fn the_offered_key_only_works_from_that_tv_and_for_a_while() {
        let (server, dir) = server("chave");
        let token = "00112233445566778899aabbccddeeff";
        let offer = |ip: &str, at| lock(&server.tvs).offered = vec![(Paired { token: token.into(), tv: Tv { ip: ip.parse().unwrap(), name: "Sala".into() } }, at)];
        offer("192.168.0.9", Instant::now());
        assert!(hello(&server, token).contains(r#""paired":false"#), "outro aparelho usou a chave");
        if let Some(old) = Instant::now().checked_sub(OFFER_LASTS) {
            offer("127.0.0.1", old);
            assert!(hello(&server, token).contains(r#""paired":false"#), "o prazo passou");
        }
        offer("127.0.0.1", Instant::now());
        assert!(hello(&server, token).contains(r#""paired":true"#));
        server.stop();
        thread::sleep(Duration::from_millis(200));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn the_key_of_a_tv_only_works_from_its_address() {
        let (server, dir) = server("endereco");
        let token = "00112233445566778899aabbccddeeff";
        let pair = |ip: &str| lock(&server.tvs).paired = vec![Paired { token: token.into(), tv: Tv { ip: ip.parse().unwrap(), name: "Sala".into() } }];
        pair("192.168.0.9");
        assert!(hello(&server, token).contains(r#""paired":false"#), "outro aparelho usou a chave da TV");
        pair("127.0.0.1");
        assert!(hello(&server, token).contains(r#""paired":true"#));
        // Desconectada entre a conferência da chave e a abertura do vídeo.
        let home = Ipv4Addr::LOCALHOST.into();
        assert!(server.open(Wanted::default(), token, home).is_ok());
        server.forget(home);
        assert_eq!(server.open(Wanted::default(), token, home).err(), Some(Refusal::Forgotten));
        assert!(lock(&server.current).is_none());
        server.stop();
        thread::sleep(Duration::from_millis(200));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn a_tv_about_to_say_yes_has_room() {
        let (server, dir) = server("vaga");
        let ip: IpAddr = "192.168.0.9".parse().unwrap();
        let offer = |at| lock(&server.tvs).offered = vec![(Paired { token: String::new(), tv: Tv { ip, name: "Sala".into() } }, at)];
        offer(Instant::now());
        assert_eq!(server.known_tvs(), [ip]);
        if let Some(old) = Instant::now().checked_sub(OFFER_LASTS) {
            offer(old);
            assert!(server.known_tvs().is_empty());
        }
        server.stop();
        thread::sleep(Duration::from_millis(200));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn silent_connections_do_not_block_the_others() {
        let (stranger, other, tv): (IpAddr, IpAddr, IpAddr) = ("192.168.0.50".parse().unwrap(), "192.168.0.51".parse().unwrap(), "192.168.0.9".parse().unwrap());
        let mut open = HashMap::new();
        let known = |ip: IpAddr| ip == tv || ip.is_loopback();
        let fill = |open: &mut HashMap<IpAddr, usize>, ip| while has_room(open, ip, known) { *open.entry(ip).or_default() += 1 };
        fill(&mut open, stranger);
        assert_eq!(open[&stranger], MAX_STRANGER);
        assert!(has_room(&open, other, known) && has_room(&open, tv, known));
        (60..90).for_each(|end| fill(&mut open, IpAddr::from([192, 168, 0, end])));
        assert_eq!(open.values().sum::<usize>(), MAX_STRANGERS);
        fill(&mut open, tv);
        assert_eq!(open[&tv], MAX_KNOWN);
        assert!(has_room(&open, Ipv4Addr::LOCALHOST.into(), known), "o painel ainda abre");
    }

    #[test]
    fn nothing_opens_after_the_server_stops() {
        let (server, dir) = server("parado");
        assert!(!server.is_stopped());
        server.stop();
        assert!(server.is_stopped());
        assert_eq!(server.open(Wanted::default(), "", Ipv4Addr::LOCALHOST.into()).err(), Some(Refusal::Stopped));
        thread::sleep(Duration::from_millis(200));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn art_only_from_known_sites() {
        for good in ["https://images.metahub.space/background/medium/tt0241527/img", "https://image.tmdb.org/t/p/w1280/a.jpg"] {
            assert_eq!(read_art(good.into()), good);
        }
        for bad in ["http://image.tmdb.org/a", "https://image.tmdb.org.mal.com/a", "https://image.tmdb.org@10.0.0.1/a", "https://192.168.0.1/a", "https://image.tmdb.org/a\" onload=x", ""] {
            assert_eq!(read_art(bad.into()), "");
        }
    }
}
