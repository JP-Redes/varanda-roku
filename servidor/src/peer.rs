//! Conversa com um participante (BEP 3), extensões (BEP 10), descrição (BEP 9) e troca de endereços (BEP 11).
use crate::bencode::{self, Value};
use crate::picker::{Request, BLOCK};
use crate::sha1::Hash;
use std::io::{self, Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::time::Instant;

pub const EXT_PEX: u8 = 1;
pub const EXT_META: u8 = 2;
pub const META_PART: usize = 16 * 1024;
const MAX_META: usize = 8 << 20;
const MAX_MESSAGE: usize = 1 << 20;
const MAX_PIECES: u32 = 8 << 20;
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
    pub moved: Instant,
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
            serving: false, inflight: Vec::new(), ext_meta: 0, meta_size: 0, fetch: None, max_queue: 250, born: now, heard: now, spoke: now,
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
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => return Ok(()),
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
        self.ext_meta != 0 && self.meta_size > 0
    }

    pub fn start_fetch(&mut self) {
        let parts = self.meta_size.div_ceil(META_PART);
        self.fetch = Some(Fetch { data: vec![0; self.meta_size], got: vec![false; parts], next: 0, moved: Instant::now() });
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
                self.fetch = None;
                self.meta_size = 0;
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
