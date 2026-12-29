//! Um vídeo aberto: acha participantes, baixa as partes na ordem certa e entrega os bytes a quem lê.
use crate::meta::{FileEntry, Meta};
use crate::net::{Candidates, Limiter, Source};
use crate::peer::{self, Message, Peer, EXT_META, EXT_PEX};
use crate::picker::{Picker, Received, Request, BLOCK};
use crate::sha1::{sha1, Hash};
use crate::store::Disk;
use crate::tracker::{self, Announce, Event};
use crate::util::{free_space, hex, lock, random_bytes};
use crate::{dht, poll};
use std::collections::{HashMap, HashSet};
use std::net::{IpAddr, SocketAddr, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering::Relaxed};
use std::sync::mpsc::{channel, sync_channel, Receiver, Sender, SyncSender};
use std::sync::{Arc, Condvar, Mutex, PoisonError};
use std::thread;
use std::time::{Duration, Instant};

const MAX_PEERS: usize = 60;
const DIALERS: usize = 24;
const CHECKERS: usize = 2;
const MAX_FETCHES: usize = 6;
const MAX_SERVED: usize = 4;
const MAX_TRACKERS: usize = 24;
const TICK: Duration = Duration::from_millis(50);
pub const CACHE_SUFFIX: &str = ".varanda-video";

#[derive(Clone, Debug)]
pub struct Config {
    pub cache_dir: PathBuf,
    pub cache_bytes: u64,
    /// Limite de envio aos outros participantes, em bytes por segundo.
    pub upload_rate: u64,
    /// Envia partes a outras pessoas. Pode mudar com o vídeo aberto.
    pub sharing: Arc<AtomicBool>,
    /// Usa a DHT e os trackers públicos, além dos que vierem no link.
    pub public_network: bool,
    /// Aceita endereços da rede de casa como participantes. Só para testes.
    pub allow_local: bool,
}

/// O que a TV pediu para abrir.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Wanted {
    pub hash: Hash,
    pub file: i64,
    pub name: String,
    pub trackers: Vec<String>,
    pub resume: f64,
    /// Título e imagem do que a pessoa escolheu na TV, só para mostrar.
    pub title: String,
    pub art: String,
}

struct Ready {
    meta: Arc<Meta>,
    file: FileEntry,
    picker: Picker,
    disk: Arc<Disk>,
    first: u32,
}

#[derive(Default)]
struct Inner {
    ready: Option<Ready>,
    error: Option<&'static str>,
}

pub struct Session {
    pub id: String,
    pub wanted: Wanted,
    config: Config,
    own: [u8; 20],
    inner: Mutex<Inner>,
    changed: Condvar,
    candidates: Candidates,
    stopped: AtomicBool,
    failed: AtomicBool,
    private: AtomicBool,
    /// Conexões abertas ou sendo abertas.
    links: AtomicUsize,
    peers: AtomicUsize,
    downloaded: AtomicU64,
    uploaded: AtomicU64,
    speed: AtomicU64,
    readers: AtomicU64,
    touched: Mutex<Instant>,
    /// Partes que vieram erradas de vários: quem mandou cada bloco e o resumo dele.
    suspects: Mutex<HashMap<u32, Vec<Suspect>>>,
}

struct Suspect {
    block: usize,
    peer: u32,
    hash: Hash,
}

/// Um torrent feito para falhar sempre não pode encher a memória com suspeitas.
const MAX_SUSPECTS: usize = 20_000;

#[derive(Debug, PartialEq)]
pub enum ReadError {
    Stopped,
    TimedOut,
    Disk,
}

#[derive(Debug, Clone, Default)]
pub struct Stats {
    pub state: &'static str,
    pub error: Option<&'static str>,
    pub name: String,
    pub extension: String,
    pub size: u64,
    pub peers: usize,
    pub speed: u64,
    pub percent: u32,
    pub downloaded: u64,
    pub uploaded: u64,
    pub title: String,
    pub art: String,
}

struct Check {
    piece: u32,
    data: Vec<u8>,
    from: Vec<u32>,
}

struct Checked {
    piece: u32,
    /// Conferida e guardada.
    good: bool,
    /// Quem comprovadamente mandou dados errados.
    guilty: HashSet<u32>,
}

impl Session {
    pub fn open(wanted: Wanted, config: Config) -> Arc<Self> {
        let mut own = *b"-VR0100-000000000000";
        for (byte, random) in own[8..].iter_mut().zip(random_bytes::<12>()) {
            *byte = b"0123456789abcdefghijklmnopqrstuv"[random as usize % 32];
        }
        let session = Arc::new(Self {
            id: hex(&random_bytes::<16>()),
            wanted,
            own,
            inner: Mutex::default(),
            changed: Condvar::new(),
            candidates: Candidates::new(config.allow_local),
            stopped: AtomicBool::new(false),
            failed: AtomicBool::new(false),
            private: AtomicBool::new(false),
            links: AtomicUsize::new(0),
            peers: AtomicUsize::new(0),
            downloaded: AtomicU64::new(0),
            uploaded: AtomicU64::new(0),
            speed: AtomicU64::new(0),
            readers: AtomicU64::new(0),
            touched: Mutex::new(Instant::now()),
            suspects: Mutex::default(),
            config,
        });
        session.start();
        session
    }

    fn start(self: &Arc<Self>) {
        let (links, incoming) = channel();
        for _ in 0..DIALERS {
            let (session, links) = (Arc::clone(self), links.clone());
            thread::spawn(move || session.dial(&links));
        }
        let mut trackers: Vec<String> = self.wanted.trackers.iter().filter(|url| tracker::supported(url)).cloned().collect();
        if self.config.public_network {
            trackers.extend(tracker::PUBLIC.map(String::from));
            let session = Arc::clone(self);
            thread::spawn(move || session.search_dht());
        }
        let own: HashSet<String> = self.wanted.trackers.iter().cloned().collect();
        let mut seen = HashSet::new();
        trackers.retain(|url| seen.insert(url.clone()));
        for url in trackers.into_iter().take(MAX_TRACKERS) {
            let session = Arc::clone(self);
            let source = if own.contains(&url) { Source::Tracker } else { Source::Public };
            thread::spawn(move || session.follow_tracker(&url, source));
        }
        let (checks, waiting) = sync_channel::<Check>(32);
        let waiting = Arc::new(Mutex::new(waiting));
        let (results, checked) = channel();
        for _ in 0..CHECKERS {
            let (session, waiting, results) = (Arc::clone(self), Arc::clone(&waiting), results.clone());
            thread::spawn(move || session.check(&waiting, &results));
        }
        let session = Arc::clone(self);
        thread::spawn(move || Engine::new(session, incoming, checks, checked).run());
    }

    /// Encerra tudo e apaga o vídeo na hora, sem esperar consultas de rede que ainda estejam no meio.
    pub fn stop(&self) {
        self.stopped.store(true, Relaxed);
        self.discard();
        self.candidates.wake();
        self.changed.notify_all();
    }

    pub fn is_stopped(&self) -> bool {
        self.stopped.load(Relaxed)
    }

    /// Encerrada ou com um erro que não passa: não há mais o que baixar.
    fn is_over(&self) -> bool {
        self.is_stopped() || self.failed.load(Relaxed)
    }

    /// Avisa que alguém ainda está usando este vídeo.
    pub fn touch(&self) {
        *lock(&self.touched) = Instant::now();
    }

    pub fn idle(&self) -> Duration {
        lock(&self.touched).elapsed()
    }

    fn shares(&self) -> bool {
        self.config.sharing.load(Relaxed)
    }

    fn fail(&self, problem: &'static str) {
        lock(&self.inner).error = Some(problem);
        self.failed.store(true, Relaxed);
        self.candidates.wake();
        self.changed.notify_all();
    }

    pub fn stats(&self) -> Stats {
        let inner = lock(&self.inner);
        let mut stats = Stats {
            state: "searching",
            error: inner.error,
            peers: self.peers.load(Relaxed),
            speed: self.speed.load(Relaxed),
            downloaded: self.downloaded.load(Relaxed),
            uploaded: self.uploaded.load(Relaxed),
            title: self.wanted.title.clone(),
            art: self.wanted.art.clone(),
            ..Stats::default()
        };
        if let Some(ready) = &inner.ready {
            stats.name.clone_from(&ready.file.name);
            stats.extension = ready.file.extension();
            stats.size = ready.file.size;
            stats.percent = ready.picker.warm_percent();
            stats.state = if stats.percent == 100 { "ready" } else { "buffering" };
        }
        if inner.error.is_some() {
            stats.state = "error";
        }
        stats
    }

    /// Espera a descrição do torrent e devolve o arquivo escolhido.
    pub fn file(&self, wait: Duration) -> Option<FileEntry> {
        let until = Instant::now() + wait;
        let mut inner = lock(&self.inner);
        loop {
            if let Some(ready) = &inner.ready {
                return Some(ready.file.clone());
            }
            let left = until.saturating_duration_since(Instant::now());
            if left.is_zero() || self.is_stopped() || inner.error.is_some() {
                return None;
            }
            inner = self.changed.wait_timeout(inner, left.min(Duration::from_millis(500))).unwrap_or_else(PoisonError::into_inner).0;
        }
    }

    pub fn reader(self: &Arc<Self>) -> Reader {
        Reader { id: self.readers.fetch_add(1, Relaxed), session: Arc::clone(self) }
    }

    // ---- descoberta ----

    /// Um torrent privado só pode usar os trackers dele.
    fn is_closed_to(&self, source: Source) -> bool {
        self.is_over() || (source != Source::Tracker && self.private.load(Relaxed))
    }

    fn sleep(&self, time: Duration, source: Source) -> bool {
        let until = Instant::now() + time;
        while Instant::now() < until && !self.is_closed_to(source) {
            thread::sleep(Duration::from_millis(250).min(until.saturating_duration_since(Instant::now())));
        }
        !self.is_closed_to(source)
    }

    fn follow_tracker(&self, url: &str, source: Source) {
        let ask = |event| tracker::announce(url, &Announce { hash: &self.wanted.hash, own: &self.own, event, allow_local: self.config.allow_local });
        let mut answered = false;
        let mut failures = 0;
        while !self.is_closed_to(source) {
            let wait = match ask(if answered { Event::Renew } else { Event::Start }) {
                Some(answer) => {
                    answered = true;
                    failures = 0;
                    self.candidates.add(source, answer.peers);
                    answer.interval
                }
                None => {
                    failures += 1;
                    Duration::from_secs(30 * failures.min(20))
                }
            };
            if !self.sleep(wait, source) {
                break;
            }
        }
        if answered {
            ask(Event::Stop);
        }
    }

    fn search_dht(&self) {
        for round in 0.. {
            if self.is_closed_to(Source::Public) {
                return;
            }
            dht::lookup(&self.wanted.hash, || self.is_closed_to(Source::Public), |peers| {
                self.candidates.add(Source::Public, peers);
            });
            if !self.sleep(Duration::from_secs(if round < 3 { 20 } else { 240 }), Source::Public) {
                return;
            }
        }
    }

    fn dial(&self, links: &Sender<(TcpStream, SocketAddr)>) {
        while !self.is_over() {
            if self.links.fetch_add(1, Relaxed) >= MAX_PEERS {
                self.links.fetch_sub(1, Relaxed);
                thread::sleep(Duration::from_millis(300));
                continue;
            }
            let link = self.candidates.next(Duration::from_millis(500)).and_then(|address| match TcpStream::connect_timeout(&address, Duration::from_secs(4)) {
                Ok(stream) => Some((stream, address)),
                Err(_) => {
                    self.candidates.retry(address, false);
                    None
                }
            });
            if link.is_none_or(|link| links.send(link).is_err()) {
                self.links.fetch_sub(1, Relaxed);
            }
        }
    }

    // ---- partes ----

    fn check(&self, waiting: &Mutex<Receiver<Check>>, results: &Sender<Checked>) {
        loop {
            let Ok(Check { piece, data, from }) = lock(waiting).recv() else { return };
            let Some((meta, disk, first)) = lock(&self.inner).ready.as_ref().map(|r| (Arc::clone(&r.meta), Arc::clone(&r.disk), r.first)) else { return };
            let good = meta.hashes.get((first + piece) as usize).is_some_and(|hash| sha1(&data) == *hash);
            let guilty = if good { self.blame(piece, &data) } else { self.suspect(piece, &data, &from) };
            let stored = if good { self.keep(&disk, &data) } else { None };
            if let Some(ready) = &mut lock(&self.inner).ready {
                if !good && guilty.is_empty() {
                    ready.picker.doubt(piece);
                }
                ready.picker.checked(piece, stored);
            }
            self.changed.notify_all();
            if results.send(Checked { piece, good: stored.is_some(), guilty }).is_err() {
                return;
            }
        }
    }

    /// Grava em uma vaga. Se o disco enche no meio do vídeo, segue reaproveitando as que já existem.
    fn keep(&self, disk: &Disk, data: &[u8]) -> Option<u32> {
        loop {
            let slot = lock(&self.inner).ready.as_mut()?.picker.reserve()?;
            if disk.write(slot, data).is_ok() {
                return Some(slot);
            }
            if !lock(&self.inner).ready.as_mut()?.picker.disk_full(slot) {
                self.fail("disk");
                return None;
            }
        }
    }

    /// A parte não confere. De um só remetente, não há dúvida de quem foi; de vários, guarda o que cada um mandou.
    fn suspect(&self, piece: u32, data: &[u8], from: &[u32]) -> HashSet<u32> {
        if from.iter().all(|peer| *peer == from[0]) {
            return from.iter().copied().collect();
        }
        let mut suspects = lock(&self.suspects);
        if suspects.values().map(Vec::len).sum::<usize>() + from.len() > MAX_SUSPECTS {
            suspects.clear();
        }
        let list = data.chunks(BLOCK as usize).zip(from).enumerate().map(|(block, (data, peer))| Suspect { block, peer: *peer, hash: sha1(data) });
        suspects.entry(piece).or_default().extend(list);
        HashSet::new()
    }

    /// Com a parte certa em mãos, acha quem tinha mandado blocos diferentes.
    fn blame(&self, piece: u32, data: &[u8]) -> HashSet<u32> {
        let Some(list) = lock(&self.suspects).remove(&piece) else { return HashSet::new() };
        let right: Vec<Hash> = data.chunks(BLOCK as usize).map(sha1).collect();
        list.into_iter().filter(|s| right.get(s.block) != Some(&s.hash)).map(|s| s.peer).collect()
    }

    /// Descrição conferida: escolhe o arquivo e prepara o espaço em disco.
    fn prepare(&self, meta: Meta) {
        let Some(file) = meta.choose(self.wanted.file, &self.wanted.name).cloned() else { return self.fail("empty") };
        if meta.private {
            self.private.store(true, Relaxed);
            self.candidates.only_trackers();
        }
        let piece_len = u64::from(meta.piece_len);
        let first = (file.offset / piece_len) as u32;
        let last = ((file.offset + file.size - 1) / piece_len) as u32;
        // Metade do espaço livre fica para o resto do computador.
        let room = free_space(&self.config.cache_dir).map_or(u64::MAX, |free| free / 2);
        let capacity = u32::try_from(self.config.cache_bytes.min(room) / piece_len).unwrap_or(u32::MAX);
        let picker = Picker::new(meta.piece_len, meta.piece_size(last), last - first + 1, file.offset % piece_len, file.size, capacity, self.wanted.resume);
        match Disk::create(&self.cache_path(), meta.piece_len) {
            Ok(disk) => {
                lock(&self.inner).ready = Some(Ready { meta: Arc::new(meta), file, picker, disk: Arc::new(disk), first });
                self.changed.notify_all();
                if self.is_stopped() {
                    self.discard();
                }
            }
            Err(_) => self.fail("disk"),
        }
    }

    fn discard(&self) {
        // Fecha o arquivo antes de apagar.
        lock(&self.inner).ready = None;
        let _ = std::fs::remove_file(self.cache_path());
    }

    fn cache_path(&self) -> PathBuf {
        self.config.cache_dir.join(format!("{}{CACHE_SUFFIX}", self.id))
    }
}

impl Drop for Session {
    fn drop(&mut self) {
        self.discard();
    }
}

/// Uma leitura do vídeo. A posição dela diz o que baixar primeiro.
pub struct Reader {
    id: u64,
    session: Arc<Session>,
}

impl Reader {
    /// Lê a partir de `position`, esperando a parte chegar se preciso. Pode devolver menos que o pedido.
    pub fn read(&self, position: u64, out: &mut [u8], wait: Duration) -> Result<usize, ReadError> {
        let session = &self.session;
        let until = Instant::now() + wait;
        let mut inner = lock(&session.inner);
        let mut placed = false;
        loop {
            if session.is_stopped() {
                return Err(ReadError::Stopped);
            }
            if inner.error == Some("disk") {
                return Err(ReadError::Disk);
            }
            if let Some(ready) = &mut inner.ready {
                let (piece, offset) = ready.picker.locate(position);
                if !placed {
                    ready.picker.set_reader(self.id, piece);
                    placed = true;
                }
                if let Some(slot) = ready.picker.slots.get(piece) {
                    let left = u64::from(ready.picker.piece_size(piece) - offset).min(ready.file.size.saturating_sub(position));
                    let count = out.len().min(left as usize);
                    // A trava fica até o fim da leitura para a vaga não ser reaproveitada no meio.
                    return ready.disk.read(slot, offset, &mut out[..count]).map(|()| count).map_err(|_| ReadError::Disk);
                }
            }
            let left = until.saturating_duration_since(Instant::now());
            if left.is_zero() {
                return Err(ReadError::TimedOut);
            }
            inner = session.changed.wait_timeout(inner, left.min(Duration::from_millis(500))).unwrap_or_else(PoisonError::into_inner).0;
        }
    }
}

impl Drop for Reader {
    fn drop(&mut self) {
        if let Some(ready) = &mut lock(&self.session.inner).ready {
            ready.picker.drop_reader(self.id);
        }
    }
}

/// Cuida de todas as conexões em uma única thread.
struct Engine {
    session: Arc<Session>,
    incoming: Receiver<(TcpStream, SocketAddr)>,
    checks: SyncSender<Check>,
    checked: Receiver<Checked>,
    peers: Vec<Peer>,
    last_id: u32,
    meta: Option<Arc<Meta>>,
    first: u32,
    count: u32,
    limiter: Limiter,
    second: Instant,
    ticks: u64,
    seen_bytes: u64,
    speed: f64,
    /// De onde veio cada participante, mesmo depois de sair.
    origins: HashMap<u32, IpAddr>,
    /// Mandaram uma descrição falsa nesta volta.
    liars: Vec<IpAddr>,
}

impl Engine {
    fn new(session: Arc<Session>, incoming: Receiver<(TcpStream, SocketAddr)>, checks: SyncSender<Check>, checked: Receiver<Checked>) -> Self {
        let limiter = Limiter::new(session.config.upload_rate);
        Self {
            session, incoming, checks, checked, peers: Vec::new(), last_id: 0, meta: None, first: 0, count: 0, limiter, second: Instant::now(), ticks: 0,
            seen_bytes: 0, speed: 0.0, origins: HashMap::new(), liars: Vec::new(),
        }
    }

    fn run(mut self) {
        let mut items = Vec::new();
        while !self.session.is_over() {
            self.welcome();
            self.announce_checked();
            items.clear();
            items.extend(self.peers.iter().map(|p| poll::Item::new(&p.stream, p.queued() > 0)));
            poll::wait(&mut items, TICK);
            let mut dead = Vec::new();
            for (i, item) in items.iter().enumerate() {
                if item.readable() && !self.read_peer(i) {
                    dead.push(i);
                }
            }
            for i in dead.into_iter().rev() {
                self.remove(i);
            }
            for ip in std::mem::take(&mut self.liars) {
                self.ban(ip);
            }
            self.refill();
            for i in (0..self.peers.len()).rev() {
                if self.peers[i].flush().is_err() {
                    self.remove(i);
                }
            }
            if self.second.elapsed() >= Duration::from_secs(1) {
                self.every_second();
            }
        }
        self.session.peers.store(0, Relaxed);
        self.session.speed.store(0, Relaxed);
    }

    fn welcome(&mut self) {
        while let Ok((stream, address)) = self.incoming.try_recv() {
            // Pode ter sido bloqueado enquanto a conexão se abria.
            if self.session.candidates.is_banned(address.ip()) {
                self.session.links.fetch_sub(1, Relaxed);
                continue;
            }
            self.last_id += 1;
            match Peer::new(self.last_id, stream, address, &self.session.wanted.hash, &self.session.own) {
                Ok(peer) => {
                    self.origins.insert(peer.id, address.ip());
                    self.peers.push(peer);
                }
                Err(_) => {
                    self.session.links.fetch_sub(1, Relaxed);
                }
            }
        }
    }

    fn remove(&mut self, i: usize) {
        let peer = self.peers.swap_remove(i);
        if let Some(ready) = &mut lock(&self.session.inner).ready {
            ready.picker.release(peer.id, peer.inflight);
        }
        self.session.links.fetch_sub(1, Relaxed);
        self.session.candidates.retry(peer.address, peer.total > 0);
    }

    /// Conta aos outros o que já temos e corta quem mandou dados errados.
    fn announce_checked(&mut self) {
        while let Ok(done) = self.checked.try_recv() {
            if done.good && self.session.shares() {
                let piece = (self.first + done.piece).to_be_bytes();
                self.peers.iter_mut().filter(|p| p.shaken).for_each(|p| p.send(4, &[&piece]));
            }
            for id in done.guilty {
                if let Some(ip) = self.origins.get(&id).copied() {
                    self.ban(ip);
                }
            }
        }
    }

    /// Bloqueia o endereço e fecha todas as conexões dele.
    fn ban(&mut self, ip: IpAddr) {
        self.session.candidates.ban(ip);
        for i in (0..self.peers.len()).rev() {
            if self.peers[i].address.ip() == ip {
                self.remove(i);
            }
        }
    }

    fn read_peer(&mut self, i: usize) -> bool {
        let open = self.peers[i].fill().is_ok();
        let buffer = std::mem::take(&mut self.peers[i].input);
        let mut at = 0;
        let mut good = true;
        if !self.peers[i].shaken {
            match self.peers[i].handshake(&buffer, &self.session.wanted.hash, &self.session.own) {
                Ok(Some(used)) => {
                    at = used;
                    self.greet(i);
                }
                Ok(None) => {}
                Err(_) => good = false,
            }
        }
        while good && self.peers[i].shaken {
            match peer::parse(&buffer[at..]) {
                Ok(Some((message, used))) => {
                    at += used;
                    good = self.handle(i, message);
                }
                Ok(None) => break,
                Err(_) => good = false,
            }
        }
        let mut buffer = buffer;
        buffer.drain(..at);
        self.peers[i].input = buffer;
        good && open
    }

    fn greet(&mut self, i: usize) {
        let peer = &mut self.peers[i];
        // Sem compartilhar, os outros nem ficam sabendo o que já baixamos.
        let offered = self.meta.as_ref().filter(|_| self.session.shares());
        if let (Some(meta), Some(ready)) = (offered, &lock(&self.session.inner).ready) {
            let mut bits = vec![0u8; meta.hashes.len().div_ceil(8)];
            for piece in (0..self.count).filter(|p| ready.picker.slots.get(*p).is_some()) {
                let piece = self.first + piece;
                bits[piece as usize / 8] |= 0x80 >> (piece % 8);
            }
            peer.send(5, &[&bits]);
        }
        if peer.extended {
            peer.send_extensions(offered.map(|m| m.raw.len()));
        }
        peer.send(2, &[]);
    }

    fn handle(&mut self, i: usize, message: Message) -> bool {
        let peer = &mut self.peers[i];
        match message {
            Message::KeepAlive | Message::Other => {}
            Message::Choke => {
                peer.choked = true;
                let lost = std::mem::take(&mut peer.inflight);
                if let Some(ready) = &mut lock(&self.session.inner).ready {
                    ready.picker.release(peer.id, lost);
                }
            }
            Message::Unchoke => peer.choked = false,
            Message::Interested => peer.wants = true,
            Message::NotInterested => peer.wants = false,
            Message::Have(piece) => {
                peer.set_have(piece);
                peer.pause_until = Instant::now();
            }
            Message::Bitfield(bits) => peer.set_bits(bits),
            Message::Request(request) => return self.serve(i, request),
            Message::Piece { piece, begin, data } => return self.take_block(i, piece, begin, data),
            Message::Extended(0, data) => peer.read_extensions(data),
            Message::Extended(EXT_PEX, data) => {
                if !self.session.private.load(Relaxed) && peer.may_exchange() {
                    self.session.candidates.add(Source::Peer(peer.address.ip()), peer::read_pex(data));
                }
            }
            Message::Extended(EXT_META, data) => {
                if let Some(raw) = peer.read_meta(data, self.meta.as_ref().filter(|_| self.session.shares()).map(|m| m.raw.as_slice())) {
                    let ip = peer.address.ip();
                    let good = self.adopt(raw);
                    if !good {
                        self.liars.push(ip);
                    }
                    return good;
                }
            }
            Message::Extended(..) => {}
        }
        true
    }

    fn adopt(&mut self, raw: Vec<u8>) -> bool {
        if self.meta.is_some() {
            return true;
        }
        if sha1(&raw) != self.session.wanted.hash {
            return false;
        }
        match Meta::verified(raw, &self.session.wanted.hash) {
            Some(meta) => self.session.prepare(meta),
            None => self.session.fail("unsupported"),
        }
        if let Some(ready) = &lock(&self.session.inner).ready {
            self.meta = Some(Arc::clone(&ready.meta));
            self.first = ready.first;
            self.count = ready.picker.count();
        }
        self.peers.iter_mut().for_each(|p| p.fetch = None);
        true
    }

    fn take_block(&mut self, i: usize, piece: u32, begin: u32, data: &[u8]) -> bool {
        let peer = &mut self.peers[i];
        if data.is_empty() {
            return false;
        }
        // Antes da descrição nada foi pedido.
        let Some(piece) = piece.checked_sub(self.first).filter(|_| self.meta.is_some()) else { return true };
        let mut asked = true;
        if let Some(at) = peer.inflight.iter().position(|r| (r.piece, r.begin, r.len as usize) == (piece, begin, data.len())) {
            peer.inflight.swap_remove(at);
        } else if data.len() > BLOCK as usize || !begin.is_multiple_of(BLOCK) {
            return false;
        } else {
            asked = false;
        }
        let result = match &mut lock(&self.session.inner).ready {
            Some(ready) => ready.picker.received(peer.id, piece, begin, data),
            None => return true,
        };
        // Mandar o que ninguém pediu não faz de ninguém um bom participante.
        if asked || !matches!(result, Received::Ignored) {
            peer.total += data.len() as u64;
            peer.recent += data.len() as u64;
            peer.last_block = Instant::now();
            self.session.downloaded.fetch_add(data.len() as u64, Relaxed);
        }
        if let Received::Complete { data, from } = result {
            return self.checks.send(Check { piece, data, from }).is_ok();
        }
        true
    }

    fn serve(&mut self, i: usize, request: Request) -> bool {
        let peer = &mut self.peers[i];
        if request.len > 128 * 1024 {
            return false;
        }
        let Some(piece) = request.piece.checked_sub(self.first) else { return true };
        if !self.session.shares() || !peer.serving || peer.queued() > 256 * 1024 || !self.limiter.take(request.len) {
            return true;
        }
        let mut data = vec![0; request.len as usize];
        {
            let inner = lock(&self.session.inner);
            let Some(ready) = &inner.ready else { return true };
            let Some(slot) = ready.picker.slots.get(piece) else { return true };
            if request.begin.checked_add(request.len).is_none_or(|end| end > ready.picker.piece_size(piece)) {
                return false;
            }
            if ready.disk.read(slot, request.begin, &mut data).is_err() {
                return true;
            }
        }
        self.session.uploaded.fetch_add(u64::from(request.len), Relaxed);
        peer.send(7, &[&request.piece.to_be_bytes(), &request.begin.to_be_bytes(), &data]);
        true
    }

    fn refill(&mut self) {
        if self.meta.is_none() {
            let room = MAX_FETCHES.saturating_sub(self.peers.iter().filter(|p| p.fetch.is_some()).count());
            let mut ready: Vec<&mut Peer> = self.peers.iter_mut().filter(|p| p.can_give_meta()).collect();
            ready.sort_by_key(|p| p.meta_failures());
            ready.into_iter().take(room).for_each(Peer::start_fetch);
            return;
        }
        let now = Instant::now();
        let mut inner = lock(&self.session.inner);
        let Some(ready) = &mut inner.ready else { return };
        // Quem é mais rápido escolhe antes e fica com o mais urgente.
        self.peers.sort_by(|a, b| b.rate.total_cmp(&a.rate));
        for peer in self.peers.iter_mut().filter(|p| p.shaken && !p.choked && !p.is_busy() && p.pause_until <= now) {
            let depth = peer.depth();
            if peer.inflight.len() * 4 > depth * 3 {
                continue;
            }
            let requests = ready.picker.pick(peer.id, depth - peer.inflight.len(), |piece| peer.has(self.first + piece));
            if requests.is_empty() {
                peer.pause_until = now + Duration::from_millis(250);
            } else if peer.inflight.is_empty() {
                peer.last_block = now;
            }
            requests.into_iter().for_each(|request| peer.send_request(request, self.first));
        }
    }

    fn every_second(&mut self) {
        let elapsed = self.second.elapsed().as_secs_f64();
        self.second = Instant::now();
        self.ticks += 1;
        let total = self.session.downloaded.load(Relaxed);
        self.speed = self.speed * 0.6 + (total - self.seen_bytes) as f64 / elapsed * 0.4;
        self.seen_bytes = total;
        self.session.speed.store(self.speed as u64, Relaxed);
        self.session.peers.store(self.peers.iter().filter(|p| p.shaken).count(), Relaxed);
        let crowded = self.peers.len() + 4 >= MAX_PEERS && self.session.candidates.waiting();
        let mut spare = 2;
        let others_wait = self.peers.iter().any(Peer::can_give_meta);
        for i in (0..self.peers.len()).rev() {
            let peer = &mut self.peers[i];
            peer.rate = peer.rate * 0.6 + peer.recent as f64 / elapsed * 0.4;
            peer.recent = 0;
            peer.check_fetch(others_wait);
            let waited = if peer.inflight.is_empty() { Duration::ZERO } else { peer.last_block.elapsed() };
            if waited > Duration::from_secs(8) {
                let lost = std::mem::take(&mut peer.inflight);
                if let Some(ready) = &mut lock(&self.session.inner).ready {
                    ready.picker.release(peer.id, lost);
                }
                peer.rate = 0.0;
                peer.max_queue = 8;
                peer.pause_until = Instant::now() + Duration::from_secs(10);
            }
            if peer.spoke.elapsed() > Duration::from_secs(90) {
                peer.send_keepalive();
            }
            let silent = (!peer.shaken && peer.born.elapsed() > Duration::from_secs(8)) || peer.heard.elapsed() > Duration::from_secs(150);
            let useless = crowded && spare > 0 && peer.last_block.elapsed() > Duration::from_secs(30);
            if useless {
                spare -= 1;
            }
            if silent || useless {
                self.remove(i);
            }
        }
        if self.ticks % 10 == 1 {
            self.choose_served();
        }
    }

    /// Envia para quem mais nos ajuda; assim eles continuam enviando para cá.
    fn choose_served(&mut self) {
        self.peers.sort_by(|a, b| b.rate.total_cmp(&a.rate));
        let mut left = if self.session.shares() { MAX_SERVED } else { 0 };
        for peer in &mut self.peers {
            let serve = peer.wants && left > 0;
            left -= usize::from(serve);
            if serve != peer.serving {
                peer.serving = serve;
                peer.send(u8::from(serve), &[]);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn session() -> Arc<Session> {
        let config = Config { cache_dir: std::env::temp_dir(), cache_bytes: 1 << 30, upload_rate: 0, sharing: Arc::default(), public_network: false, allow_local: true };
        Session::open(Wanted::default(), config)
    }

    #[test]
    fn finds_who_sent_the_wrong_block() {
        let session = session();
        let good = vec![7; 3 * BLOCK as usize - 100];
        let mut bad = good.clone();
        bad[BLOCK as usize + 5] = 0;
        assert!(session.suspect(4, &bad, &[1, 2, 1]).is_empty(), "ainda não dá para saber quem foi");
        assert!(session.blame(9, &good).is_empty());
        assert_eq!(session.blame(4, &good), HashSet::from([2]));
        assert!(session.blame(4, &good).is_empty());
        assert_eq!(session.suspect(4, &bad, &[3, 3, 3]), HashSet::from([3]));
        session.stop();
    }

    #[test]
    fn everything_ends_after_an_error() {
        let session = session();
        session.fail("empty");
        let start = Instant::now();
        while Arc::strong_count(&session) > 1 {
            assert!(start.elapsed() < Duration::from_secs(8), "ainda há conexões vivas");
            thread::sleep(Duration::from_millis(20));
        }
        assert_eq!(session.stats().error, Some("empty"));
    }
}
