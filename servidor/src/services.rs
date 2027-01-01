//! Configura os serviços da TV por este aparelho: os guias, e a conversa com a tela Ajustes > Serviços do Varanda.
//! A TV só atende com essa tela aberta, e só depois de alguém confirmar nela.
use crate::http;
use crate::journal;
use crate::lang::{txt, Lang};
use crate::roku::{self, Tv, PAIR_PORT};
use crate::util::{hex, json, lock, random_bytes};
use std::collections::HashMap;
use std::net::{IpAddr, SocketAddr};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

pub struct Guide {
    pub id: &'static str,
    /// Assunto. Os grupos e a ordem são os mesmos da tela Serviços da TV.
    pub group: &'static str,
    pub name: &'static str,
    pub price: &'static str,
    pub about: &'static str,
    pub steps: &'static [&'static str],
    /// Texto do botão e a página que ele abre.
    pub site: (&'static str, &'static str),
    /// Rótulo e exemplo do que a pessoa digita. Sem ele, o serviço dá um código para aprovar.
    pub field: Option<(&'static str, &'static str)>,
}

/// Outro jeito de preencher a TV ao vivo: uma caixa para cada dado do provedor (Xtream). A TV recebe os três juntos.
pub const LOGIN: [(&str, &str); 3] = [("Servidor", "http://servidor:8080"), ("Usuário", "o que o provedor deu"), ("Senha", "a que o provedor deu")];
/// O nome de cada jeito: o campo único do guia e as caixas de `LOGIN`.
pub const WAYS: [&str; 2] = ["Link da lista M3U", "Servidor, usuário e senha"];

impl Guide {
    /// Aceita também os dados de `LOGIN`?
    pub fn has_login(&self) -> bool {
        self.id == "iptv"
    }
}

/// Junta as caixas no formato que a TV lê. `None` se alguma ficou vazia.
pub fn join_login(parts: &[String]) -> Option<String> {
    let parts: Vec<&str> = parts.iter().map(|part| part.trim()).collect();
    (!parts.iter().any(|part| part.is_empty())).then(|| parts.join(" "))
}

pub const TV_STEP: &str = "Na TV, abra o Varanda, vá em Ajustes e depois Serviços. Ela aparece aqui sozinha.";

pub const GUIDES: [Guide; 14] = [
    Guide {
        id: "addon",
        group: "Vídeos e canais",
        name: "Addons",
        price: "Grátis",
        about: "Trazem os catálogos e as fontes dos vídeos. São os mesmos do Stremio e do Nuvio.",
        steps: &["Na página do addon, escolha as opções e copie o endereço dele. Ele termina em manifest.json.", "Cole o endereço aqui e envie."],
        site: ("Ver addons", "https://stremio-addons.net"),
        field: Some(("Endereço do addon", "https://…/manifest.json")),
    },
    Guide {
        id: "jellyfin",
        group: "Vídeos e canais",
        name: "Jellyfin",
        price: "Grátis",
        about: "Para quem tem filmes e séries em um computador: eles aparecem na TV junto com o resto.",
        steps: &[
            "Instale o Jellyfin no computador onde os vídeos estão.",
            "Nesse computador, abra localhost:8096 no navegador, crie seu usuário e escolha as pastas dos vídeos.",
            "Digite aqui o IP desse computador e envie.",
            "Vai aparecer um código. No Jellyfin, clique na sua foto, abra Conexão rápida e digite o código.",
        ],
        site: ("Baixar o Jellyfin", "https://jellyfin.org/downloads"),
        field: Some(("Endereço do servidor", "192.168.0.10:8096")),
    },
    Guide {
        id: "emby",
        group: "Vídeos e canais",
        name: "Emby",
        price: "Grátis",
        about: "Faz o mesmo que o Jellyfin, para quem já usa o Emby.",
        steps: &["Deixe o servidor Emby ligado, na mesma rede da TV.", "Digite aqui o endereço dele e envie.", "Na TV, digite o seu usuário e a sua senha do Emby."],
        site: ("Baixar o Emby", "https://emby.media/download.html"),
        field: Some(("Endereço do servidor", "192.168.0.10:8096")),
    },
    Guide {
        id: "plex",
        group: "Vídeos e canais",
        name: "Plex",
        price: "Grátis",
        about: "Faz o mesmo que o Jellyfin, para quem já usa o Plex.",
        steps: &["Deixe o servidor Plex ligado.", "Peça o código aqui.", "Abra a página, entre na sua conta e digite o código."],
        site: ("Baixar o Plex", "https://www.plex.tv/media-server-downloads/"),
        field: None,
    },
    Guide {
        id: "iptv",
        group: "Vídeos e canais",
        name: "TV ao vivo",
        price: "Depende da lista",
        about: "Canais do seu provedor ou de uma lista M3U, com guia de programação, busca e favoritos.",
        steps: &["Tem um link de lista M3U, ou quer usar uma pública? Escolha Link da lista M3U e cole o link.", "Recebeu servidor, usuário e senha (Xtream)? Escolha essa opção e preencha cada um na sua caixa.", "Envie. Cabem até 5."],
        site: ("Ver listas públicas", "https://github.com/iptv-org/iptv"),
        field: Some(("Link da lista M3U", "https://…/lista.m3u")),
    },
    Guide {
        id: "guide",
        group: "Vídeos e canais",
        name: "Endereço do guia",
        price: "Grátis",
        about: "Só se os canais ficarem sem a programação. Normalmente ela vem com a lista.",
        steps: &["Conecte antes a TV ao vivo.", "Consiga com o seu provedor o endereço do guia XMLTV. Arquivos .xml.gz também servem.", "Cole o endereço aqui e envie."],
        site: ("Sobre o XMLTV", "https://wiki.xmltv.org"),
        field: Some(("Endereço do guia", "https://…/guia.xml")),
    },
    Guide {
        id: "realdebrid",
        group: "Torrents",
        name: "Real-Debrid",
        price: "Pago",
        about: "Baixa o torrent nos servidores dele e entrega o vídeo pronto, sem nada ligado em casa.",
        steps: &["Crie a conta e assine no site.", "Peça o código aqui.", "Abra a página, digite o código e aprove."],
        site: ("Criar conta", "https://real-debrid.com"),
        field: None,
    },
    Guide {
        id: "torbox",
        group: "Torrents",
        name: "TorBox",
        price: "Pago",
        about: "Faz o mesmo que o Real-Debrid. A TV usa um serviço desses por vez.",
        steps: &["Crie a conta e assine no site.", "Peça o código aqui.", "Abra a página, confira o código e aprove."],
        site: ("Criar conta", "https://torbox.app"),
        field: None,
    },
    Guide {
        id: "premiumize",
        group: "Torrents",
        name: "Premiumize",
        price: "Pago",
        about: "Faz o mesmo que o Real-Debrid. A TV usa um serviço desses por vez.",
        steps: &["Crie a conta e assine no site.", "Na página Account, copie a API key.", "Cole a chave aqui e envie."],
        site: ("Abrir o Premiumize", "https://www.premiumize.me/account"),
        field: Some(("Chave (API key)", "letras e números")),
    },
    Guide {
        id: "tmdb",
        group: "Catálogos e notas",
        name: "TMDB",
        price: "Grátis",
        about: "Abre as pastas de coleções que usam o TMDB. Sem elas, não faz falta.",
        steps: &["Entre em themoviedb.org e crie sua conta.", "Em Configurações, abra API, peça uma chave e copie a Chave da API.", "Cole a chave aqui e envie."],
        site: ("Abrir o TMDB", "https://www.themoviedb.org/settings/api"),
        field: Some(("Chave da API", "32 letras e números")),
    },
    Guide {
        id: "collections",
        group: "Catálogos e notas",
        name: "Coleções de um arquivo",
        price: "Grátis",
        about: "Pastas de catálogos no Início. As da sua conta Nuvio já aparecem sozinhas.",
        steps: &["Publique em um endereço o arquivo JSON exportado pelo Nuvio, ou use um que alguém publicou.", "Cole o endereço aqui e envie."],
        site: ("Abrir o Nuvio", "https://nuvio.tv"),
        field: Some(("Endereço do arquivo", "https://…/colecoes.json")),
    },
    Guide {
        id: "mdblist",
        group: "Catálogos e notas",
        name: "Notas do MDBList",
        price: "Grátis",
        about: "Mostra as notas do Rotten Tomatoes, Metacritic, Letterboxd e outras na página do título.",
        steps: &["Entre em mdblist.com e crie sua conta.", "No site, abra Preferences e procure API Access. Crie a chave e copie.", "Cole a chave aqui e envie."],
        site: ("Abrir o MDBList", "https://mdblist.com/preferences/"),
        field: Some(("Chave (API Key)", "letras e números")),
    },
    Guide {
        id: "trakt",
        group: "Histórico",
        name: "Trakt",
        price: "Grátis",
        about: "Guarda o histórico do que você termina de ver e mostra sua lista no Início. Vale para o perfil que está aberto na TV.",
        steps: &[
            "Crie sua conta em trakt.tv e abra a página de criar aplicativo, no botão abaixo.",
            "Dê um nome qualquer, salve e copie o Client ID.",
            "Cole o Client ID aqui e envie.",
            "Vai aparecer um código. Abra a página, confira o código e aprove.",
        ],
        site: ("Criar aplicativo", "https://app.trakt.tv/settings/apps/api/new"),
        field: Some(("Client ID", "letras e números")),
    },
    Guide {
        id: "simkl",
        group: "Histórico",
        name: "Simkl",
        price: "Grátis",
        about: "Guarda o histórico do que você termina de ver. Vale para o perfil que está aberto na TV.",
        steps: &[
            "Crie sua conta em simkl.com e abra a página de criar aplicativo, no botão abaixo.",
            "Dê um nome qualquer, salve e copie o Client ID.",
            "Cole o Client ID aqui e envie.",
            "Vai aparecer um código. Abra a página, confira o código e aprove.",
        ],
        site: ("Criar aplicativo", "https://simkl.com/settings/developer/new/"),
        field: Some(("Client ID", "letras e números")),
    },
];

/// O ícone de um serviço, em PNG: os mesmos da TV.
pub fn icon(id: &str) -> Option<&'static [u8]> {
    macro_rules! icons {
        ($($name:literal),*) => { match id { $($name => Some(include_bytes!(concat!("../../app/images/sv_", $name, ".png"))),)* _ => None } };
    }
    icons!("addon", "jellyfin", "emby", "plex", "iptv", "guide", "realdebrid", "torbox", "premiumize", "tmdb", "collections", "mdblist", "trakt", "simkl")
}

/// Quantas TVs cabem na lista.
const MAX_TVS: usize = 16;

/// A TV vista daqui.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Door {
    /// A tela Serviços não está aberta.
    Closed,
    /// Aberta, sem permissão ainda.
    Ask,
    /// Esperando o sim na TV.
    Waiting,
    Open,
}

/// O que a TV conta: o aviso da tela, os serviços ligados e o código à espera de aprovação.
#[derive(Clone, Default, PartialEq, Debug)]
pub struct Board {
    pub note: String,
    pub on: Vec<&'static str>,
    pub login: Option<Login>,
}

#[derive(Clone, PartialEq, Debug)]
pub struct Login {
    pub service: &'static str,
    pub code: String,
    /// Vazio quando a TV mandou um endereço que não é o do serviço.
    pub link: String,
}

#[derive(Clone, Default)]
pub struct State {
    pub searching: bool,
    pub tvs: Vec<(Tv, Door)>,
    pub board: Option<Board>,
}

#[derive(Default)]
struct Inner {
    state: State,
    /// Uma chave por endereço: um aparelho que se passe por TV não aprende a chave das outras.
    keys: HashMap<IpAddr, String>,
    /// A TV que a pessoa escolheu. Só ela pode receber os serviços.
    chosen: Option<IpAddr>,
    /// TV em uso, enquanto a tela dela continuar aberta.
    open: Option<IpAddr>,
    searched: Option<Instant>,
    /// Endereço do Jellyfin que a pessoa mandou daqui: a única página dele que pode ser aberta.
    jellyfin: String,
    asking: bool,
}

pub struct Desk {
    name: String,
    port: u16,
    inner: Mutex<Inner>,
}

impl Inner {
    /// O resultado de uma procura: sai quem não está mais atendendo, para a lista não crescer para sempre.
    fn found(&mut self, found: Vec<Tv>) {
        let (chosen, open) = (self.chosen, self.open);
        self.state.tvs.retain(|(tv, door)| *door != Door::Closed || Some(tv.ip) == chosen || Some(tv.ip) == open || found.iter().any(|new| new.ip == tv.ip));
        for tv in found {
            if self.state.tvs.len() >= MAX_TVS {
                break;
            }
            if !self.state.tvs.iter().any(|(known, _)| known.ip == tv.ip) {
                self.state.tvs.push((tv, Door::Closed));
            }
        }
        self.forget_keys();
    }

    /// A TV que a pessoa digitou entra mesmo com a lista cheia.
    fn add(&mut self, tv: Tv) {
        if self.state.tvs.len() >= MAX_TVS {
            if let Some(at) = self.state.tvs.iter().rposition(|(old, _)| Some(old.ip) != self.open) {
                self.state.tvs.remove(at);
            }
        }
        self.state.tvs.push((tv, Door::Closed));
        self.forget_keys();
    }

    fn forget_keys(&mut self) {
        let tvs = &self.state.tvs;
        self.keys.retain(|ip, _| tvs.iter().any(|(tv, _)| tv.ip == *ip));
    }
}

impl Desk {
    pub fn new(name: &str) -> Arc<Self> {
        Self::on_port(name, PAIR_PORT)
    }

    fn on_port(name: &str, port: u16) -> Arc<Self> {
        Arc::new(Self { name: name.into(), port, inner: Mutex::default() })
    }

    pub fn state(&self) -> State {
        lock(&self.inner).state.clone()
    }

    /// Chamada de tempos em tempos com a tela de serviços à vista. O trabalho vai para outra linha.
    pub fn poke(self: &Arc<Self>) {
        let mut inner = lock(&self.inner);
        let lost = inner.open.is_none();
        if lost && !inner.state.searching && inner.searched.is_none_or(|at| at.elapsed() > Duration::from_secs(20)) {
            inner.state.searching = true;
            let desk = Arc::clone(self);
            thread::spawn(move || {
                let found = roku::discover();
                let mut inner = lock(&desk.inner);
                inner.found(found);
                inner.state.searching = false;
                inner.searched = Some(Instant::now());
            });
        }
        if !std::mem::replace(&mut inner.asking, true) {
            let desk = Arc::clone(self);
            thread::spawn(move || {
                desk.look();
                lock(&desk.inner).asking = false;
            });
        }
    }

    /// Pergunta às TVs conhecidas; com uma em uso, só a ela.
    fn look(&self) {
        let ips: Vec<IpAddr> = {
            let inner = lock(&self.inner);
            inner.open.map_or_else(|| inner.state.tvs.iter().map(|(tv, _)| tv.ip).collect(), |ip| vec![ip])
        };
        let jellyfin = lock(&self.inner).jellyfin.clone();
        let answers: Vec<(IpAddr, Door, Option<Board>)> = thread::scope(|scope| {
            let jellyfin = jellyfin.as_str();
            let asks: Vec<_> = ips.into_iter().map(|ip| scope.spawn(move || self.ask(ip, jellyfin))).collect();
            asks.into_iter().filter_map(|ask| ask.join().ok()).collect()
        });
        let mut inner = lock(&self.inner);
        for (ip, door, board) in answers {
            // Dizer que já deixou não basta: a pessoa precisa ter escolhido essa TV.
            let door = if door == Door::Open && inner.chosen != Some(ip) { Door::Ask } else { door };
            if let Some(known) = inner.state.tvs.iter_mut().find(|(tv, _)| tv.ip == ip) {
                known.1 = door;
            }
            if door == Door::Open {
                if inner.open != Some(ip) {
                    journal::note(format!("Serviços: a TV {ip} deixou configurar por aqui."));
                }
                inner.open = Some(ip);
                inner.state.board = board;
            } else if inner.open == Some(ip) {
                inner.open = None;
                inner.state.board = None;
            }
        }
    }

    fn ask(&self, ip: IpAddr, jellyfin: &str) -> (IpAddr, Door, Option<Board>) {
        match self.call(ip, "GET", "") {
            Some((200, text)) => (ip, Door::Open, Some(read_board(&text, jellyfin))),
            Some((401, text)) => (ip, if text.trim() == "wait=1" { Door::Waiting } else { Door::Ask }, None),
            _ => (ip, Door::Closed, None),
        }
    }

    fn call(&self, ip: IpAddr, method: &str, body: &str) -> Option<(u16, String)> {
        let key = lock(&self.inner).keys.entry(ip).or_insert_with(|| hex(&random_bytes::<16>())).clone();
        http::fetch_with(SocketAddr::new(ip, self.port), method, "/servicos", &format!("Authorization: Bearer {key}\r\n"), body).ok()
    }

    /// Pede permissão. Falso se a tela Serviços não está aberta nessa TV.
    pub fn enter(&self, ip: IpAddr) -> bool {
        let known = lock(&self.inner).state.tvs.iter().any(|(tv, _)| tv.ip == ip);
        if !known {
            let Some(tv) = roku::identify(ip) else { return false };
            lock(&self.inner).add(tv);
        }
        let answered = self.call(ip, "POST", &format!("action=entrar&name={}", http::escape(&self.name))).is_some_and(|(status, _)| status == 200);
        if answered {
            let mut inner = lock(&self.inner);
            inner.chosen = Some(ip);
            if inner.open.is_some_and(|open| open != ip) {
                inner.open = None;
                inner.state.board = None;
            }
            if let Some(known) = inner.state.tvs.iter_mut().find(|(tv, _)| tv.ip == ip) {
                known.1 = Door::Waiting;
            }
        }
        answered
    }

    /// Manda um serviço para a TV em uso. Falso se ela não recebeu.
    pub fn send(&self, service: &str, text: &str) -> bool {
        let Some(guide) = GUIDES.iter().find(|g| g.id == service) else { return false };
        let Some(ip) = lock(&self.inner).open else { return false };
        if service == "jellyfin" {
            lock(&self.inner).jellyfin = text.trim().into();
        }
        let body = format!("action=conectar&service={}&text={}", guide.id, http::escape(text.trim()));
        let received = self.call(ip, "POST", &body).is_some_and(|(status, _)| status == 200);
        // O texto pode ser uma chave: fica fora dos registros.
        journal::note(format!("Serviços: {} {} à TV {ip}.", guide.name, if received { "enviado" } else { "não chegou" }));
        if received {
            if let Some(board) = &mut lock(&self.inner).state.board {
                board.note = txt("Enviado para a TV…").into();
                board.login = None;
            }
        }
        received
    }

    pub fn to_json(&self) -> String {
        let State { searching, tvs, board } = self.state();
        let tvs: Vec<String> = tvs
            .iter()
            .map(|(tv, door)| {
                let door = match door {
                    Door::Closed => "fechada",
                    Door::Ask => "pedir",
                    Door::Waiting => "esperando",
                    Door::Open => "aberta",
                };
                format!(r#"{{"ip":"{}","nome":{},"porta":"{door}"}}"#, tv.ip, json(&tv.name))
            })
            .collect();
        let board = board.map_or_else(
            || "null".into(),
            |b| {
                let login = b.login.map_or_else(|| "null".into(), |l| format!(r#"{{"servico":"{}","codigo":{},"link":{}}}"#, l.service, json(&l.code), json(&l.link)));
                format!(r#"{{"nota":{},"ligados":[{}],"entrada":{login}}}"#, json(&b.note), b.on.iter().map(|id| json(id)).collect::<Vec<_>>().join(","))
            },
        );
        format!(r#"{{"procurando":{searching},"tvs":[{}],"quadro":{board}}}"#, tvs.join(","))
    }
}

pub fn guides_json(lang: Lang) -> String {
    let json = |text: &str| json(lang.say(text));
    let list: Vec<String> = GUIDES
        .iter()
        .map(|g| {
            let steps: Vec<String> = g.steps.iter().map(|s| json(s)).collect();
            let login = if g.has_login() {
                let boxes: Vec<String> = LOGIN.iter().map(|(label, example)| format!(r#"{{"rotulo":{},"exemplo":{}}}"#, json(label), json(example))).collect();
                format!(r#"{{"nomes":[{},{}],"caixas":[{}]}}"#, json(WAYS[0]), json(WAYS[1]), boxes.join(","))
            } else {
                "null".into()
            };
            let field = g.field.map_or_else(|| "null".into(), |(label, example)| format!(r#"{{"rotulo":{},"exemplo":{}}}"#, json(label), json(example)));
            format!(r#"{{"id":"{}","grupo":{},"nome":{},"preco":{},"sobre":{},"passos":[{}],"botao":{},"site":{},"campo":{field},"acesso":{login}}}"#, g.id, json(g.group), json(g.name), json(g.price), json(g.about), steps.join(","), json(g.site.0), json(g.site.1))
        })
        .collect();
    format!(r#"{{"passoTv":{},"guias":[{}]}}"#, json(TV_STEP), list.join(","))
}

fn read_board(text: &str, jellyfin: &str) -> Board {
    let known = |id: &str| GUIDES.iter().map(|g| g.id).find(|known| *known == id);
    let mut board = Board::default();
    let (mut service, mut code, mut link) = (None, String::new(), String::new());
    for (key, value) in http::parse_form(text) {
        match key.as_str() {
            "note" => board.note = value.chars().filter(|c| !c.is_control()).take(300).collect(),
            "on" => board.on.extend(known(&value)),
            "login" => service = known(&value),
            "code" if value.len() <= 16 && value.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-') => code = value,
            "link" => link = value,
            _ => {}
        }
    }
    board.login = service.filter(|_| !code.is_empty()).map(|service| Login { service, code, link: safe_link(service, link, jellyfin) });
    board
}

/// O endereço vem da rede e será aberto no navegador: só vale o do próprio serviço.
/// O Jellyfin fica no endereço que a própria pessoa mandou (`jellyfin`), e a TV não pode trocá-lo por outro.
fn safe_link(service: &str, link: String, jellyfin: &str) -> String {
    let plain = link.len() <= 500 && link.bytes().all(|b| b.is_ascii_alphanumeric() || b"/:._-?=&#%~+".contains(&b));
    let hosts: &[&str] = match service {
        "simkl" => &["simkl.com", "www.simkl.com"],
        "trakt" => &["trakt.tv", "www.trakt.tv", "auth.trakt.tv"],
        "realdebrid" => &["real-debrid.com"],
        "torbox" => &["torbox.app", "tor.box"],
        "plex" => &["plex.tv"],
        "jellyfin" if plain && same_server(&link, jellyfin) => return link,
        _ => &[],
    };
    let host = link.strip_prefix("https://").and_then(|rest| rest.split(['/', '?', '#']).next()).unwrap_or_default();
    if plain && hosts.contains(&host) { link } else { String::new() }
}

/// `link` abre no servidor que a pessoa digitou? Como na TV, sem `http` e sem porta vale a porta 8096.
fn same_server(link: &str, typed: &str) -> bool {
    let split = |text: &str| {
        let text = text.trim().to_ascii_lowercase();
        let (scheme, rest) = text.split_once("://").map_or((String::new(), text.clone()), |(scheme, rest)| (scheme.into(), rest.into()));
        (scheme, rest.split(['/', '?', '#']).next().unwrap_or_default().to_string())
    };
    let ((scheme, server), (typed_scheme, typed)) = (split(link), split(typed));
    if !matches!(scheme.as_str(), "http" | "https") || typed.is_empty() || server.contains('@') {
        return false;
    }
    if typed_scheme.is_empty() { server == typed || server == format!("{typed}:8096") } else { (scheme, server) == (typed_scheme, typed) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_guide_has_an_icon() {
        for guide in &GUIDES {
            assert!(icon(guide.id).is_some_and(|png| png.starts_with(b"\x89PNG")), "{}", guide.id);
        }
        assert!(icon("../lista").is_none());
    }
    use std::net::{Ipv4Addr, TcpListener};

    #[test]
    fn the_login_boxes_become_one_text() {
        let boxes = |list: [&str; 3]| list.map(String::from);
        assert_eq!(join_login(&boxes([" http://a:80 ", "ana", "12 "])).as_deref(), Some("http://a:80 ana 12"));
        assert_eq!(join_login(&boxes(["http://a:80", " ", "12"])), None);
        assert!(guides_json(Lang::English).contains(r#""acesso":{"nomes":["#) && GUIDES.iter().filter(|g| g.has_login()).count() == 1);
    }

    #[test]
    fn reads_what_the_tv_tells() {
        let board = read_board("note=Ol%C3%A1%20%26%20at%C3%A9&on=mdblist&on=torbox&on=outro&login=simkl&code=AB-12&link=https%3A%2F%2Fsimkl.com%2Fpin%2FAB-12", "");
        assert_eq!((board.note.as_str(), board.on.as_slice()), ("Olá & até", ["mdblist", "torbox"].as_slice()));
        assert_eq!(board.login, Some(Login { service: "simkl", code: "AB-12".into(), link: "https://simkl.com/pin/AB-12".into() }));
        assert_eq!(read_board("login=simkl&code=<b>", "").login, None);
    }

    #[test]
    fn opens_only_pages_of_the_service() {
        for (service, good) in [("plex", "https://plex.tv/link"), ("simkl", "https://simkl.com/pin/AB"), ("trakt", "https://trakt.tv/activate/AB12"), ("trakt", "https://auth.trakt.tv/activate/AB12"), ("torbox", "https://torbox.app/oauth/device?app=Varanda&code=1"), ("jellyfin", "http://192.168.0.10:8096/web/#/quickconnect")] {
            assert_eq!(safe_link(service, good.into(), "192.168.0.10"), good);
        }
        for (service, bad) in [("plex", "https://plex.tv.mal.com/link"), ("emby", "http://192.168.0.10:8096/"), ("simkl", "https://simkl.com.mal.com/"), ("simkl", "https://simkl.com@mal.com/"), ("simkl", "http://simkl.com/"), ("jellyfin", "file:///c:/a"), ("jellyfin", "calc.exe"), ("jellyfin", "http://a/\" x"), ("mdblist", "https://mdblist.com/")] {
            assert_eq!(safe_link(service, bad.into(), "192.168.0.10"), "", "{bad}");
        }
    }

    #[test]
    fn the_jellyfin_page_is_the_one_that_was_typed() {
        for (typed, link) in [
            ("192.168.0.10", "http://192.168.0.10:8096/web/#/quickconnect"),
            ("192.168.0.10:9000", "http://192.168.0.10:9000/web/#/quickconnect"),
            ("Casa.Exemplo.org", "https://casa.exemplo.org/web/#/quickconnect"),
            ("https://casa.org/jelly", "https://casa.org/jelly/web/#/quickconnect"),
        ] {
            assert_eq!(safe_link("jellyfin", link.into(), typed), link);
        }
        for (typed, link) in [
            ("", "http://192.168.0.10:8096/web/"),
            ("192.168.0.10", "http://192.168.0.66:8096/web/"),
            ("192.168.0.10", "http://192.168.0.10:80/web/"),
            ("https://casa.org", "http://casa.org/web/"),
            ("https://casa.org", "https://casa.org@mal.com/web/"),
            ("https://casa.org", "https://casa.org.mal.com/web/"),
        ] {
            assert_eq!(safe_link("jellyfin", link.into(), typed), "", "{typed} {link}");
        }
    }

    #[test]
    fn the_list_of_tvs_does_not_grow_forever() {
        let tv = |end: u8| Tv { ip: IpAddr::from([192, 168, 0, end]), name: "Sala".into() };
        let mut inner = Inner::default();
        for round in 0..10 {
            inner.found((0..16).map(|i| tv(round * 16 + i)).collect());
            inner.keys.insert(tv(round * 16).ip, String::new());
            assert!(inner.state.tvs.len() <= MAX_TVS && inner.keys.len() <= MAX_TVS);
        }
        assert_eq!(inner.state.tvs[0].0, tv(144), "só ficam as que ainda respondem");
        inner.state.tvs[3].1 = Door::Open;
        inner.open = Some(tv(147).ip);
        inner.add(tv(250));
        assert!(inner.state.tvs.len() == MAX_TVS && inner.state.tvs.iter().any(|(t, _)| *t == tv(250)));
        inner.found(Vec::new());
        assert_eq!(inner.state.tvs.iter().map(|(t, _)| t.clone()).collect::<Vec<_>>(), [tv(147)]);
    }

    /// Outro aparelho da rede diz que é uma TV que já deixou configurar: não pode receber nada, nem a chave da TV escolhida.
    #[test]
    fn only_the_chosen_tv_receives() {
        let good = TcpListener::bind(("127.0.0.2", 0)).unwrap();
        let port = good.local_addr().unwrap().port();
        let fake = TcpListener::bind(("127.0.0.3", port)).unwrap();
        let heard: Arc<Mutex<Vec<(IpAddr, String, String)>>> = Arc::default();
        for tv in [good, fake] {
            let said = Arc::clone(&heard);
            thread::spawn(move || {
                let ip = tv.local_addr().unwrap().ip();
                for mut stream in tv.incoming().flatten() {
                    let Some(request) = http::read_request(&mut stream) else { continue };
                    lock(&said).push((ip, request.bearer().unwrap().into(), String::from_utf8(request.body.clone()).unwrap()));
                    let _ = http::respond(&mut stream, 200, "text/plain", "", b"note=Pronto");
                }
            });
        }
        let [good, fake]: [IpAddr; 2] = ["127.0.0.2".parse().unwrap(), "127.0.0.3".parse().unwrap()];
        let desk = Desk::on_port("Meu PC", port);
        lock(&desk.inner).state.tvs.extend([fake, good].map(|ip| (Tv { ip, name: "Sala".into() }, Door::Closed)));
        desk.look();
        assert!(desk.state().tvs.iter().all(|(_, door)| *door == Door::Ask) && desk.state().board.is_none());
        assert!(!desk.send("iptv", "http://a usuario senha"), "ninguém escolheu uma TV");
        assert!(desk.enter(good));
        desk.look();
        assert!(desk.send("iptv", "http://a usuario senha"));
        let heard = lock(&heard);
        let key = |ip| &heard.iter().find(|(from, ..)| *from == ip).unwrap().1;
        assert_ne!(key(good), key(fake));
        assert!(heard.iter().all(|(ip, _, body)| *ip == good || body.is_empty()), "o outro aparelho recebeu algo");
    }

    /// Uma TV de mentira: pede confirmação na primeira vez e depois aceita a chave.
    #[test]
    fn asks_then_sends() {
        let tv = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let port = tv.local_addr().unwrap().port();
        let heard = Arc::new(Mutex::new(Vec::new()));
        let said = Arc::clone(&heard);
        thread::spawn(move || {
            let mut knocked = 0;
            for mut stream in tv.incoming().flatten() {
                let request = http::read_request(&mut stream).unwrap();
                assert!(request.bearer().is_some_and(|key| key.len() == 32));
                let form = request.form();
                let (status, text) = match (request.method.as_str(), knocked) {
                    ("POST", 0) => {
                        knocked = 1;
                        (200, "")
                    }
                    ("GET", 0) => (401, ""),
                    ("GET", 1) => {
                        knocked = 2;
                        (401, "wait=1")
                    }
                    ("GET", _) => (200, "note=Pronto&on=iptv"),
                    _ => (200, ""),
                };
                lock(&said).push(form);
                http::respond(&mut stream, status, "text/plain", "", text.as_bytes()).unwrap();
            }
        });
        let desk = Desk::on_port("Meu PC", port);
        let ip = IpAddr::from(Ipv4Addr::LOCALHOST);
        lock(&desk.inner).state.tvs.push((Tv { ip, name: "Sala".into() }, Door::Closed));
        let door = || desk.state().tvs[0].1;
        desk.look();
        assert_eq!(door(), Door::Ask);
        assert!(!desk.send("iptv", "http://a/b.m3u"), "sem permissão nada é enviado");
        assert!(desk.enter(ip));
        desk.look();
        assert_eq!(door(), Door::Waiting);
        desk.look();
        assert_eq!(door(), Door::Open);
        assert_eq!(desk.state().board.unwrap().on, ["iptv"]);
        assert!(desk.send("iptv", " http://a/b.m3u?x=1&y=2 "));
        assert!(!desk.send("outro", "x"));
        let last = lock(&heard).last().unwrap().clone();
        assert!(last.contains(&("service".into(), "iptv".into())) && last.contains(&("text".into(), "http://a/b.m3u?x=1&y=2".into())));
    }
}
