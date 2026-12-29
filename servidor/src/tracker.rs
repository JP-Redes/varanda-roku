//! Trackers: servidores que dizem quem tem o torrent. UDP (BEP 15) e HTTP (BEP 3 e 23).
//! Trackers https ficam de fora, porque exigiriam TLS; quase todos também atendem por UDP.
use crate::bencode::{self, Value};
use crate::net::compact_peers;
use crate::sha1::Hash;
use crate::http::read_until;
use crate::util::{random_bytes, Home};
use std::io::Write;
use std::net::{SocketAddr, TcpStream, ToSocketAddrs, UdpSocket};
use std::time::{Duration, Instant};

/// Quanto esperar em cada uma das duas tentativas por UDP.
const WAITS: [Duration; 2] = [Duration::from_secs(3), Duration::from_secs(6)];
/// Um tracker não precisa mandar mais que isto por vez.
const MAX_ANSWER: usize = 500;
const MAGIC: u64 = 0x0417_2710_1980;

/// Usados junto com os do link.
pub const PUBLIC: [&str; 6] = [
    "udp://tracker.opentrackr.org:1337/announce",
    "udp://open.demonii.com:1337/announce",
    "udp://open.stealth.si:80/announce",
    "udp://exodus.desync.com:6969/announce",
    "udp://tracker.torrent.eu.org:451/announce",
    "udp://explodie.org:6969/announce",
];

pub struct Announce<'a> {
    pub hash: &'a Hash,
    pub own: &'a [u8; 20],
    /// Primeiro contato, despedida ou renovação.
    pub event: Event,
    pub allow_local: bool,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Event {
    Renew,
    Start,
    Stop,
}

pub struct Answer {
    pub peers: Vec<SocketAddr>,
    pub interval: Duration,
}

struct Address<'a> {
    udp: bool,
    host: &'a str,
    port: u16,
    path: &'a str,
}

fn split(url: &str) -> Option<Address<'_>> {
    let (scheme, rest) = url.split_once("://")?;
    let udp = match scheme {
        "udp" => true,
        "http" => false,
        _ => return None,
    };
    let cut = rest.find('/').unwrap_or(rest.len());
    let (host, path) = rest.split_at(cut);
    if url.len() > 500 || host.contains('@') || !url.bytes().all(|b| b.is_ascii_graphic()) {
        return None;
    }
    let (host, port) = match host.rsplit_once(':') {
        Some((host, port)) if !port.contains(']') => (host, port.parse().ok()?),
        _ => (host, 80),
    };
    Some(Address { udp, host, port, path: if path.is_empty() { "/announce" } else { path } })
}

pub fn supported(url: &str) -> bool {
    split(url).is_some()
}

pub fn announce(url: &str, ask: &Announce) -> Option<Answer> {
    let address = split(url)?;
    let host = address.host.trim_matches(['[', ']']);
    let home = Home::find();
    let mut targets = (host, address.port).to_socket_addrs().ok()?.filter(|a| ask.allow_local || !home.has(a.ip()));
    let target = targets.next()?;
    let mut answer = if address.udp { udp(target, ask) } else { http(target, &address, ask) }?;
    answer.peers.truncate(MAX_ANSWER);
    answer.interval = answer.interval.clamp(Duration::from_secs(60), Duration::from_secs(1800));
    Some(answer)
}

fn udp(target: SocketAddr, ask: &Announce) -> Option<Answer> {
    let socket = UdpSocket::bind(if target.is_ipv4() { "0.0.0.0:0" } else { "[::]:0" }).ok()?;
    socket.connect(target).ok()?;
    let mut hello = MAGIC.to_be_bytes().to_vec();
    hello.extend([0; 4]);
    let reply = exchange(&socket, hello, 0, 16, WAITS)?;
    let mut request = reply[8..16].to_vec();
    request.extend(1u32.to_be_bytes());
    request.extend([0; 4]);
    request.extend(ask.hash);
    request.extend(ask.own);
    request.extend([0; 8]);
    request.extend((1u64 << 30).to_be_bytes());
    request.extend([0; 8]);
    request.extend(match ask.event {
        Event::Renew => 0u32,
        Event::Start => 2,
        Event::Stop => 3,
    }.to_be_bytes());
    request.extend([0; 4]);
    request.extend(random_bytes::<4>());
    request.extend(200u32.to_be_bytes());
    request.extend(6881u16.to_be_bytes());
    let reply = exchange(&socket, request, 1, 20, WAITS)?;
    let interval = u32::from_be_bytes(reply[8..12].try_into().ok()?);
    Some(Answer { peers: compact_peers(&reply[20..], target.is_ipv6()), interval: Duration::from_secs(u64::from(interval)) })
}

/// Envia e espera a resposta com o mesmo número de transação (bytes 12 a 16 do pedido), com duas tentativas.
fn exchange(socket: &UdpSocket, mut request: Vec<u8>, action: u32, min: usize, waits: [Duration; 2]) -> Option<Vec<u8>> {
    let id = random_bytes::<4>();
    if request.len() == 12 {
        request.extend(id);
    } else {
        request[12..16].copy_from_slice(&id);
    }
    let mut buffer = vec![0; 4096];
    for wait in waits {
        socket.send(&request).ok()?;
        // O prazo é da tentativa inteira: respostas sem sentido não o renovam.
        let until = Instant::now() + wait;
        loop {
            let left = until.saturating_duration_since(Instant::now());
            if left.is_zero() || socket.set_read_timeout(Some(left)).is_err() {
                break;
            }
            let Ok(count) = socket.recv(&mut buffer) else { break };
            let reply = &buffer[..count];
            if count >= min && reply[..4] == action.to_be_bytes() && reply[4..8] == id {
                return Some(reply.to_vec());
            }
            if count >= 8 && reply[..4] == 3u32.to_be_bytes() && reply[4..8] == id {
                return None;
            }
        }
    }
    None
}

fn http(target: SocketAddr, address: &Address, ask: &Announce) -> Option<Answer> {
    let escape = |bytes: &[u8]| bytes.iter().map(|b| format!("%{b:02X}")).collect::<String>();
    let event = match ask.event {
        Event::Renew => "",
        Event::Start => "&event=started",
        Event::Stop => "&event=stopped",
    };
    let join = if address.path.contains('?') { '&' } else { '?' };
    let request = format!(
        "GET {}{join}info_hash={}&peer_id={}&port=6881&uploaded=0&downloaded=0&left={}&compact=1&numwant=200{event} HTTP/1.0\r\nHost: {}:{}\r\nConnection: close\r\n\r\n",
        address.path, escape(ask.hash), escape(ask.own), 1u64 << 30, address.host, address.port
    );
    let mut stream = TcpStream::connect_timeout(&target, Duration::from_secs(5)).ok()?;
    stream.set_write_timeout(Some(Duration::from_secs(5))).ok()?;
    stream.write_all(request.as_bytes()).ok()?;
    let reply = read_until(&mut stream, 1 << 20, Duration::from_secs(15));
    let body = reply.windows(4).position(|w| w == b"\r\n\r\n")? + 4;
    read_http(&reply[body..])
}

fn read_http(body: &[u8]) -> Option<Answer> {
    let info = bencode::parse(body)?;
    let mut peers = match info.get("peers") {
        Some(Value::Bytes(bytes)) => compact_peers(bytes, false),
        Some(Value::List(list)) => list
            .iter()
            .filter_map(|peer| {
                let ip = std::str::from_utf8(peer.get_bytes("ip")?).ok()?.parse().ok()?;
                Some(SocketAddr::new(ip, u16::try_from(peer.get_int("port")?).ok()?))
            })
            .collect(),
        _ => Vec::new(),
    };
    peers.extend(info.get_bytes("peers6").map(|b| compact_peers(b, true)).unwrap_or_default());
    let interval = info.get_int("interval").and_then(|i| u64::try_from(i).ok()).unwrap_or(900);
    Some(Answer { peers, interval: Duration::from_secs(interval) })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn splits_addresses() {
        let a = split("udp://t.exemplo.org:1337/announce").unwrap();
        assert_eq!((a.udp, a.host, a.port, a.path), (true, "t.exemplo.org", 1337, "/announce"));
        let a = split("http://t.org").unwrap();
        assert_eq!((a.udp, a.port, a.path), (false, 80, "/announce"));
        for bad in ["https://t.org/a", "file:///x", "udp://t.org:99999", "http://a@b/", "http://t.org/a b", "http://t.org/\r\nX: y", "nada"] {
            assert!(!supported(bad), "{bad}");
        }
    }

    #[test]
    fn meaningless_replies_do_not_extend_the_wait() {
        let tracker = UdpSocket::bind("127.0.0.1:0").unwrap();
        let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
        socket.connect(tracker.local_addr().unwrap()).unwrap();
        let target = socket.local_addr().unwrap();
        let (stop, stopped) = std::sync::mpsc::channel::<()>();
        let noise = std::thread::spawn(move || {
            while stopped.recv_timeout(Duration::from_millis(10)) == Err(std::sync::mpsc::RecvTimeoutError::Timeout) {
                let _ = tracker.send_to(&[9; 30], target);
            }
        });
        let start = Instant::now();
        assert!(exchange(&socket, vec![0; 12], 0, 16, [Duration::from_millis(100); 2]).is_none());
        assert!(start.elapsed() < Duration::from_secs(3), "{:?}", start.elapsed());
        drop(stop);
        noise.join().unwrap();
    }

    #[test]
    fn refuses_trackers_inside_the_house() {
        let ask = Announce { hash: &[1; 20], own: &[2; 20], event: Event::Start, allow_local: false };
        assert!(announce("http://127.0.0.1:1/announce", &ask).is_none());
    }

    #[test]
    fn reads_both_peer_formats() {
        assert_eq!(read_http(b"d8:intervali60e5:peers6:\x01\x02\x03\x04\x00\x50e").unwrap().peers.len(), 1);
        assert_eq!(read_http(b"d5:peersld2:ip7:1.2.3.44:porti80eeee").unwrap().peers, ["1.2.3.4:80".parse().unwrap()]);
        assert!(read_http(b"<html>").is_none());
    }

    #[test]
    fn talks_udp() {
        let server = UdpSocket::bind("127.0.0.1:0").unwrap();
        let url = format!("udp://{}/announce", server.local_addr().unwrap());
        let thread = std::thread::spawn(move || {
            let mut buffer = [0; 200];
            let (count, from) = server.recv_from(&mut buffer).unwrap();
            assert_eq!((count, &buffer[..8]), (16, &MAGIC.to_be_bytes()[..]));
            let mut reply = vec![0; 4];
            reply.extend(&buffer[12..16]);
            reply.extend([7; 8]);
            server.send_to(&reply, from).unwrap();
            let (count, from) = server.recv_from(&mut buffer).unwrap();
            assert_eq!((count, &buffer[..8], &buffer[16..36]), (98, &[7; 8][..], &[1; 20][..]));
            let mut reply = vec![0, 0, 0, 1];
            reply.extend(&buffer[12..16]);
            reply.extend([0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 1, 9, 9, 9, 9, 0, 80]);
            server.send_to(&reply, from).unwrap();
        });
        let answer = announce(&url, &Announce { hash: &[1; 20], own: &[2; 20], event: Event::Start, allow_local: true }).unwrap();
        thread.join().unwrap();
        assert_eq!((answer.peers, answer.interval.as_secs()), (vec!["9.9.9.9:80".parse().unwrap()], 256));
    }
}
