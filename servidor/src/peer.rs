//! Conversa com um participante (BEP 3), extensões (BEP 10), descrição (BEP 9) e troca de endereços (BEP 11).
use crate::bencode::{self, Value};
use crate::picker::{Request, BLOCK};
use crate::sha1::Hash;
use std::io::{self, Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::time::{Duration, Instant};

pub const EXT_PEX: u8 = 1;
pub const EXT_META: u8 = 2;
pub const META_PART: usize = 16 * 1024;
const MAX_META: usize = 8 << 20;
const MAX_MESSAGE: usize = 1 << 20;
const MAX_PIECES: u32 = 8 << 20;
/// O que pode ficar à espera de envio. Quem pede e não lê a resposta perde a conexão, em vez de encher a memória.
const MAX_OUTPUT: usize = 1 << 20;
/// Acima disto, nada novo é pedido a ele.
const BUSY_OUTPUT: usize = 512 * 1024;
/// Depois de falhar com a descrição, quanto esperar para pedir a ela de novo, e quantas falhas bastam.
const META_REST: Duration = Duration::from_secs(60);
const META_FAILURES: u8 = 3;
/// Tempo de uma descrição inteira: com outros à espera da vez, e sem ninguém esperando.
const FETCH_SHORT: Duration = Duration::from_secs(20);
const FETCH_LONG: Duration = Duration::from_secs(90);
/// O protocolo pede no máximo uma troca de endereços por minuto.
const PEX_REST: Duration = Duration::from_secs(30);
const HANDSHAKE: usize = 68;
const NAME: &[u8; 20] = b"\x13BitTorrent protocol";

#[derive(Debug, PartialEq)]
pub enum Message<'a> {
    KeepAlive,
    Choke,
    Unchoke,
    Interested,
    NotInterested,
    Have(u32),
    Bitfield(&'a [u8]),
    Request(Request),
    Piece { piece: u32, begin: u32, data: &'a [u8] },
    Extended(u8, &'a [u8]),
    Other,
}

/// O participante mandou algo fora do protocolo.
#[derive(Debug, PartialEq)]
pub struct Broken;

fn word(bytes: &[u8]) -> Result<u32, Broken> {
    bytes.get(..4).and_then(|b| b.try_into().ok()).map(u32::from_be_bytes).ok_or(Broken)
}

/// Lê uma mensagem inteira do começo de `buffer`; `None` se ainda faltam bytes.
pub fn parse(buffer: &[u8]) -> Result<Option<(Message<'_>, usize)>, Broken> {
    if buffer.len() < 4 {
        return Ok(None);
    }
    let length = word(buffer)? as usize;
    if length > MAX_MESSAGE {
        return Err(Broken);
    }
    let Some(body) = buffer.get(4..4 + length) else { return Ok(None) };
    let Some((kind, rest)) = body.split_first() else { return Ok(Some((Message::KeepAlive, 4))) };
    let message = match kind {
        0 => Message::Choke,
        1 => Message::Unchoke,
        2 => Message::Interested,
        3 => Message::NotInterested,
        4 => Message::Have(word(rest)?),
        5 => Message::Bitfield(rest),
        6 => Message::Request(Request { piece: word(rest)?, begin: word(rest.get(4..).ok_or(Broken)?)?, len: word(rest.get(8..).ok_or(Broken)?)? }),
        7 => Message::Piece { piece: word(rest)?, begin: word(rest.get(4..).ok_or(Broken)?)?, data: rest.get(8..).ok_or(Broken)? },
        20 => {
            let (id, data) = rest.split_first().ok_or(Broken)?;
            Message::Extended(*id, data)
        }
        _ => Message::Other,
    };
    Ok(Some((message, 4 + length)))
}

/// Descrição do torrent sendo baixada de um participante.
pub struct Fetch {
    data: Vec<u8>,
    got: Vec<bool>,
    next: usize,
    moved: Instant,
    began: Instant,
}

pub struct Peer {
    pub id: u32,
    pub address: SocketAddr,
    pub stream: TcpStream,
    pub input: Vec<u8>,
    output: Vec<u8>,
    sent: usize,
    pub shaken: bool,
    pub extended: bool,
    bits: Vec<u8>,
    pub choked: bool,
    pub wants: bool,
    pub serving: bool,
    pub inflight: Vec<Request>,
    pub ext_meta: u8,
    pub meta_size: usize,
    pub fetch: Option<Fetch>,
    meta_failures: u8,
    meta_rest: Option<Instant>,
    exchanged: Option<Instant>,
    pub max_queue: usize,
    pub born: Instant,
    pub heard: Instant,
    pub spoke: Instant,
    pub last_block: Instant,
    pub pause_until: Instant,
    pub total: u64,
    pub recent: u64,
    pub rate: f64,
}

impl Peer {
    pub fn new(id: u32, stream: TcpStream, address: SocketAddr, hash: &Hash, own: &[u8; 20]) -> io::Result<Self> {
        stream.set_nonblocking(true)?;
        let _ = stream.set_nodelay(true);
        let now = Instant::now();
        let mut output = Vec::with_capacity(1024);
        output.extend(NAME);
        output.extend([0, 0, 0, 0, 0, 0x10, 0, 0]);
        output.extend(hash);
        output.extend(own);
        Ok(Self {
            id, address, stream, input: Vec::new(), output, sent: 0, shaken: false, extended: false, bits: Vec::new(), choked: true, wants: false,
            serving: false, inflight: Vec::new(), ext_meta: 0, meta_size: 0, fetch: None, meta_failures: 0, meta_rest: None, exchanged: None, max_queue: 250, born: now, heard: now, spoke: now,
            last_block: now, pause_until: now, total: 0, recent: 0, rate: 0.0,
        })
    }

    /// Lê o que chegou. Erro também quando o outro lado encerrou.
    pub fn fill(&mut self) -> io::Result<()> {
        const STEP: usize = 64 * 1024;
        while self.input.len() < MAX_MESSAGE + STEP {
            let old = self.input.len();
            self.input.resize(old + STEP, 0);
            let result = self.stream.read(&mut self.input[old..]);
            self.input.truncate(old + *result.as_ref().unwrap_or(&0));
            match result {
                Ok(0) => return Err(io::ErrorKind::UnexpectedEof.into()),
                Ok(count) => {
                    self.heard = Instant::now();
                    if count < STEP {
                        return Ok(());
                    }
                }
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => return Ok(()),
                Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
                Err(e) => return Err(e),
            }
        }
        Ok(())
    }

    pub fn flush(&mut self) -> io::Result<()> {
        while self.sent < self.output.len() {
            match self.stream.write(&self.output[self.sent..]) {
                Ok(0) => return Err(io::ErrorKind::WriteZero.into()),
                Ok(count) => {
                    self.sent += count;
                    self.compact();
                    self.spoke = Instant::now();
                }
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                    return if self.queued() > MAX_OUTPUT { Err(io::ErrorKind::OutOfMemory.into()) } else { Ok(()) };
                }
                Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
                Err(e) => return Err(e),
            }
        }
        self.output.clear();
        self.sent = 0;
        Ok(())
    }

    /// Solta o que já foi enviado, mesmo que a fila nunca esvazie.
    fn compact(&mut self) {
        if self.sent > 256 * 1024 {
            self.output.drain(..self.sent);
            self.sent = 0;
        }
    }

    pub fn queued(&self) -> usize {
        self.output.len() - self.sent
    }

    /// Não está lendo o que já foi mandado.
    pub fn is_busy(&self) -> bool {
        self.queued() > BUSY_OUTPUT
    }

    /// Confere a saudação; devolve quantos bytes ela ocupou.
    pub fn handshake(&mut self, buffer: &[u8], hash: &Hash, own: &[u8; 20]) -> Result<Option<usize>, Broken> {
        let known = buffer.len().min(NAME.len());
        if buffer[..known] != NAME[..known] {
            return Err(Broken);
        }
        let Some(all) = buffer.get(..HANDSHAKE) else { return Ok(None) };
        if all[28..48] != hash[..] || all[48..68] == own[..] {
            return Err(Broken);
        }
        self.shaken = true;
        self.extended = all[25] & 0x10 != 0;
        Ok(Some(HANDSHAKE))
    }

    pub fn has(&self, piece: u32) -> bool {
        self.bits.get(piece as usize / 8).is_some_and(|byte| byte & (0x80 >> (piece % 8)) != 0)
    }

    pub fn set_have(&mut self, piece: u32) {
        if piece >= MAX_PIECES {
            return;
        }
        let at = piece as usize / 8;
        if self.bits.len() <= at {
            self.bits.resize(at + 1, 0);
        }
        self.bits[at] |= 0x80 >> (piece % 8);
    }

    pub fn set_bits(&mut self, bits: &[u8]) {
        self.bits = bits.to_vec();
    }

    /// Quantos pedidos manter no ar: o bastante para dois segundos na velocidade medida.
    pub fn depth(&self) -> usize {
        ((self.rate * 2.0 / f64::from(BLOCK)) as usize + 16).min(self.max_queue)
    }

    pub fn send(&mut self, kind: u8, parts: &[&[u8]]) {
        let length: usize = 1 + parts.iter().map(|p| p.len()).sum::<usize>();
        self.output.extend((length as u32).to_be_bytes());
        self.output.push(kind);
        parts.iter().for_each(|part| self.output.extend_from_slice(part));
    }

    pub fn send_keepalive(&mut self) {
        self.output.extend([0; 4]);
    }

    pub fn send_request(&mut self, request: Request, first: u32) {
        self.send(6, &[&(first + request.piece).to_be_bytes(), &request.begin.to_be_bytes(), &request.len.to_be_bytes()]);
        self.inflight.push(request);
    }

    pub fn send_extensions(&mut self, meta_size: Option<usize>) {
        let size = meta_size.map(|s| format!("13:metadata_sizei{s}e")).unwrap_or_default();
        let text = format!("d1:md11:ut_metadatai{EXT_META}e6:ut_pexi{EXT_PEX}ee{size}4:reqqi250ee");
        self.send(20, &[&[0], text.as_bytes()]);
    }

    pub fn read_extensions(&mut self, data: &[u8]) {
        let Some(info) = bencode::parse(data) else { return };
        let id = info.get("m").and_then(|m| m.get_int("ut_metadata")).and_then(|id| u8::try_from(id).ok());
        self.ext_meta = id.unwrap_or(0);
        self.meta_size = info.get_int("metadata_size").and_then(|s| usize::try_from(s).ok()).filter(|s| *s <= MAX_META).unwrap_or(0);
        if let Some(queue) = info.get_int("reqq").and_then(|q| usize::try_from(q).ok()) {
            self.max_queue = queue.clamp(8, 500);
        }
    }

    pub fn can_give_meta(&self) -> bool {
        self.fetch.is_none() && self.ext_meta != 0 && self.meta_size > 0 && !self.is_busy()
            && self.meta_failures < META_FAILURES && self.meta_rest.is_none_or(|until| until <= Instant::now())
    }

    pub fn meta_failures(&self) -> u8 {
        self.meta_failures
    }

    /// Recusou, parou ou demorou demais: dá a vez a outro.
    fn fail_meta(&mut self) {
        self.fetch = None;
        self.meta_failures = self.meta_failures.saturating_add(1);
        self.meta_rest = Some(Instant::now() + META_REST);
    }

    /// Desiste da descrição que parou de andar ou passou do tempo.
    pub fn check_fetch(&mut self, others_wait: bool) {
        let limit = if others_wait { FETCH_SHORT } else { FETCH_LONG };
        if self.fetch.as_ref().is_some_and(|f| f.moved.elapsed() > Duration::from_secs(6) || f.began.elapsed() > limit) {
            self.fail_meta();
        }
    }

    /// Pode trazer endereços agora? Conta a vez.
    pub fn may_exchange(&mut self) -> bool {
        let now = Instant::now();
        let allowed = self.exchanged.is_none_or(|at| now.duration_since(at) > PEX_REST);
        if allowed {
            self.exchanged = Some(now);
        }
        allowed
    }

    pub fn start_fetch(&mut self) {
        let parts = self.meta_size.div_ceil(META_PART);
        self.fetch = Some(Fetch { data: vec![0; self.meta_size], got: vec![false; parts], next: 0, moved: Instant::now(), began: Instant::now() });
        for _ in 0..3 {
            self.ask_part();
        }
    }

    fn ask_part(&mut self) {
        let Some(fetch) = &mut self.fetch else { return };
        if fetch.next >= fetch.got.len() {
            return;
        }
        let text = format!("d8:msg_typei0e5:piecei{}ee", fetch.next);
        fetch.next += 1;
        self.send(20, &[&[self.ext_meta], text.as_bytes()]);
    }

    /// Trata uma mensagem da descrição. Devolve os dados quando estiverem completos.
    pub fn read_meta(&mut self, message: &[u8], own: Option<&[u8]>) -> Option<Vec<u8>> {
        let (info, used) = bencode::parse_prefix(message)?;
        let part = usize::try_from(info.get_int("piece")?).ok()?;
        match info.get_int("msg_type")? {
            0 => {
                let chunk = own.and_then(|raw| raw.chunks(META_PART).nth(part));
                let text = match (own, chunk) {
                    (Some(raw), Some(_)) => format!("d8:msg_typei1e5:piecei{part}e10:total_sizei{}ee", raw.len()),
                    _ => format!("d8:msg_typei2e5:piecei{part}ee"),
                };
                if self.ext_meta != 0 && self.queued() < 256 * 1024 {
                    self.send(20, &[&[self.ext_meta], text.as_bytes(), chunk.unwrap_or_default()]);
                }
                None
            }
            1 => {
                let data = &message[used..];
                let fetch = self.fetch.as_mut()?;
                let target = fetch.data.chunks_mut(META_PART).nth(part)?;
                if fetch.got[part] || target.len() != data.len() {
                    return None;
                }
                target.copy_from_slice(data);
                fetch.got[part] = true;
                fetch.moved = Instant::now();
                if fetch.got.iter().all(|got| *got) {
                    self.ext_meta = 0;
                    return self.fetch.take().map(|f| f.data);
                }
                self.ask_part();
                None
            }
            _ => {
                if self.fetch.is_some() {
                    self.fail_meta();
                }
                None
            }
        }
    }
}

/// Endereços trazidos por uma mensagem de troca (PEX).
pub fn read_pex(data: &[u8]) -> Vec<SocketAddr> {
    let Some(info) = bencode::parse(data) else { return Vec::new() };
    let list = |key: &str, v6| info.get(key).and_then(Value::bytes).map(|b| crate::net::compact_peers(b, v6)).unwrap_or_default();
    let mut out = list("added", false);
    out.extend(list("added6", true));
    out.truncate(200);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_messages() {
        assert_eq!(parse(&[0, 0, 0]), Ok(None));
        assert_eq!(parse(&[0, 0, 0, 0, 9]), Ok(Some((Message::KeepAlive, 4))));
        assert_eq!(parse(&[0, 0, 0, 5, 4, 0, 0, 1, 2]), Ok(Some((Message::Have(258), 9))));
        assert_eq!(parse(&[0, 0, 0, 10, 7, 0, 0, 0, 1, 0, 0, 0, 2, 8]), Ok(Some((Message::Piece { piece: 1, begin: 2, data: &[8] }, 14))));
        assert_eq!(parse(&[0, 0, 0, 10, 7, 0]), Ok(None));
    }

    #[test]
    fn the_sent_part_of_a_long_queue_is_released() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let mut peer = Peer::new(1, TcpStream::connect(address).unwrap(), address, &[0; 20], &[0; 20]).unwrap();
        peer.output = (0..1 << 20).map(|i| i as u8).collect();
        peer.sent = 300_001;
        let next = peer.output[300_001];
        peer.compact();
        assert_eq!((peer.queued(), peer.output.len(), peer.output[0]), ((1 << 20) - 300_001, (1 << 20) - 300_001, next));
    }

    fn pair() -> (Peer, TcpStream) {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let peer = Peer::new(1, TcpStream::connect(address).unwrap(), address, &[0; 20], &[0; 20]).unwrap();
        (peer, listener.accept().unwrap().0)
    }

    #[test]
    fn whoever_does_not_read_loses_the_connection() {
        let (mut peer, _silent) = pair();
        let mut rounds = 0;
        while peer.flush().is_ok() {
            peer.send(4, &[&[0; 64 * 1024]]);
            rounds += 1;
            assert!(rounds < 2000 && peer.queued() < 2 * MAX_OUTPUT, "a fila cresceu sem limite");
        }
        assert!(peer.is_busy());
    }

    #[test]
    fn a_refused_description_is_not_asked_again_at_once() {
        let (mut peer, _other) = pair();
        for failure in 1..=META_FAILURES {
            peer.read_extensions(b"d1:md11:ut_metadatai9ee13:metadata_sizei50000ee");
            assert!(peer.can_give_meta());
            peer.start_fetch();
            assert!(!peer.can_give_meta(), "já está baixando");
            peer.read_meta(b"d8:msg_typei2e5:piecei0ee", None);
            peer.read_extensions(b"d1:md11:ut_metadatai9ee13:metadata_sizei50000ee");
            assert!(peer.fetch.is_none() && !peer.can_give_meta() && peer.meta_failures() == failure);
            peer.meta_rest = None;
        }
        assert!(!peer.can_give_meta(), "falhou vezes demais");
    }

    #[test]
    fn a_slow_description_gives_its_turn() {
        let (mut peer, _other) = pair();
        peer.read_extensions(b"d1:md11:ut_metadatai9ee13:metadata_sizei50000ee");
        peer.start_fetch();
        // Anda sempre um pouco, mas nunca termina.
        let Some(began) = Instant::now().checked_sub(FETCH_SHORT + Duration::from_secs(1)) else { return };
        peer.fetch.as_mut().unwrap().began = began;
        peer.check_fetch(false);
        assert!(peer.fetch.is_some(), "sem ninguém esperando, pode continuar");
        peer.check_fetch(true);
        assert!(peer.fetch.is_none());
    }

    #[test]
    fn addresses_are_exchanged_now_and_then() {
        let (mut peer, _other) = pair();
        assert!(peer.may_exchange() && !peer.may_exchange());
    }

    #[test]
    fn refuses_broken_messages() {
        assert_eq!(parse(&[0xff; 8]), Err(Broken));
        assert_eq!(parse(&[0, 0, 0, 3, 4, 0, 0]), Err(Broken));
        assert_eq!(parse(&[0, 0, 0, 5, 6, 0, 0, 0, 1]), Err(Broken));
        assert_eq!(parse(&[0, 0, 0, 1, 20]), Err(Broken));
    }

    #[test]
    fn reads_exchanged_addresses() {
        assert_eq!(read_pex(b"d5:added6:\x01\x02\x03\x04\x00\x50e"), ["1.2.3.4:80".parse().unwrap()]);
        assert!(read_pex(b"lixo").is_empty());
    }
}
