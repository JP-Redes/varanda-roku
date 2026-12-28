//! HTTP/1.1 mínimo: ler pedidos, responder e fazer pedidos simples dentro da rede de casa.
use std::io::{self, Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::time::{Duration, Instant};

const MAX_HEAD: usize = 32 * 1024;
const MAX_BODY: usize = 64 * 1024;

#[derive(Debug, Default)]
pub struct Request {
    pub method: String,
    pub path: String,
    pub query: String,
    headers: Vec<(String, String)>,
    pub body: Vec<u8>,
}

impl Request {
    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers.iter().find(|(key, _)| key.eq_ignore_ascii_case(name)).map(|(_, value)| value.as_str())
    }

    pub fn bearer(&self) -> Option<&str> {
        self.header("authorization")?.strip_prefix("Bearer ")
    }

    pub fn form(&self) -> Vec<(String, String)> {
        parse_form(std::str::from_utf8(&self.body).unwrap_or_default())
    }
}

pub fn parse_form(text: &str) -> Vec<(String, String)> {
    text.split('&').filter(|part| !part.is_empty()).map(|part| part.split_once('=').unwrap_or((part, ""))).map(|(k, v)| (unescape(k), unescape(v))).collect()
}

pub fn unescape(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        let code = (bytes[i] == b'%').then(|| text.get(i + 1..i + 3)).flatten().filter(|c| c.bytes().all(|b| b.is_ascii_hexdigit()));
        match code.and_then(|c| u8::from_str_radix(c, 16).ok()) {
            Some(byte) => {
                out.push(byte);
                i += 3;
            }
            None => {
                out.push(if bytes[i] == b'+' { b' ' } else { bytes[i] });
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

pub fn escape(text: &str) -> String {
    text.bytes().map(|b| if b.is_ascii_alphanumeric() || b"-_.~".contains(&b) { char::from(b).to_string() } else { format!("%{b:02X}") }).collect()
}

fn parse_head(head: &str) -> Option<Request> {
    let mut lines = head.split("\r\n");
    let mut first = lines.next()?.split(' ');
    let (method, target, version) = (first.next()?, first.next()?, first.next()?);
    if !version.starts_with("HTTP/1.") || !target.starts_with('/') || first.next().is_some() {
        return None;
    }
    let (path, query) = target.split_once('?').unwrap_or((target, ""));
    let headers = lines.filter(|l| !l.is_empty()).map(|l| l.split_once(':').map(|(k, v)| (k.to_string(), v.trim().to_string()))).collect::<Option<_>>()?;
    Some(Request { method: method.into(), path: path.into(), query: query.into(), headers, body: Vec::new() })
}

/// Lê um pedido inteiro em até 10 segundos.
pub fn read_request(stream: &mut TcpStream) -> Option<Request> {
    let until = Instant::now() + Duration::from_secs(10);
    let mut data = Vec::new();
    let mut chunk = [0; 4096];
    let mut more = |data: &mut Vec<u8>| -> Option<()> {
        let left = until.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return None;
        }
        stream.set_read_timeout(Some(left)).ok()?;
        let count = stream.read(&mut chunk).ok().filter(|c| *c > 0)?;
        data.extend_from_slice(&chunk[..count]);
        Some(())
    };
    let end = loop {
        if let Some(at) = data.windows(4).position(|w| w == b"\r\n\r\n") {
            break at;
        }
        if data.len() > MAX_HEAD {
            return None;
        }
        more(&mut data)?;
    };
    let mut request = parse_head(std::str::from_utf8(&data[..end]).ok()?)?;
    let length: usize = request.header("content-length").map_or(Some(0), |l| l.parse().ok())?;
    if length > MAX_BODY || request.header("transfer-encoding").is_some() {
        return None;
    }
    while data.len() < end + 4 + length {
        more(&mut data)?;
    }
    request.body = data[end + 4..end + 4 + length].to_vec();
    Some(request)
}

fn reason(status: u16) -> &'static str {
    match status {
        200 => "OK",
        201 => "Created",
        204 => "No Content",
        206 => "Partial Content",
        400 => "Bad Request",
        401 => "Unauthorized",
        403 => "Forbidden",
        404 => "Not Found",
        405 => "Method Not Allowed",
        409 => "Conflict",
        416 => "Range Not Satisfiable",
        503 => "Service Unavailable",
        _ => "Error",
    }
}

pub fn head(status: u16, kind: &str, length: u64, extra: &str) -> String {
    format!(
        "HTTP/1.1 {status} {}\r\nContent-Type: {kind}\r\nContent-Length: {length}\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n{extra}\r\n",
        reason(status)
    )
}

pub fn respond(stream: &mut TcpStream, status: u16, kind: &str, extra: &str, body: &[u8]) -> io::Result<()> {
    stream.set_write_timeout(Some(Duration::from_secs(10)))?;
    let mut out = head(status, kind, body.len() as u64, extra).into_bytes();
    out.extend_from_slice(body);
    stream.write_all(&out)
}

/// Envia tudo por uma conexão sem bloqueio, esperando enquanto `keep` permitir (a TV pode estar em pausa).
pub fn send_all(stream: &mut TcpStream, mut data: &[u8], keep: impl Fn() -> bool) -> io::Result<()> {
    let mut nap = Duration::from_millis(1);
    while !data.is_empty() {
        match stream.write(data) {
            Ok(0) => return Err(io::ErrorKind::WriteZero.into()),
            Ok(count) => {
                data = &data[count..];
                nap = Duration::from_millis(1);
            }
            Err(e) if e.kind() == io::ErrorKind::WouldBlock => {
                if !keep() {
                    return Err(io::ErrorKind::ConnectionAborted.into());
                }
                std::thread::sleep(nap);
                nap = (nap * 2).min(Duration::from_millis(40));
            }
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
            Err(e) => return Err(e),
        }
    }
    Ok(())
}

/// O intervalo pedido não existe no arquivo.
#[derive(Debug, PartialEq)]
pub struct OutOfRange;

/// Intervalo pedido em `Range`, já dentro do arquivo: início e fim (inclusive).
pub fn parse_range(header: Option<&str>, size: u64) -> Result<Option<(u64, u64)>, OutOfRange> {
    let Some(spec) = header.and_then(|h| h.strip_prefix("bytes=")).filter(|s| !s.contains(',')) else { return Ok(None) };
    let Some((start, end)) = spec.split_once('-') else { return Ok(None) };
    let number = |text: &str| text.trim().parse::<u64>().map_err(|_| OutOfRange);
    let (start, end) = match (start.trim(), end.trim()) {
        ("", tail) => (size.saturating_sub(number(tail)?), size.saturating_sub(1)),
        (start, "") => (number(start)?, size.saturating_sub(1)),
        (start, end) => (number(start)?, number(end)?.min(size.saturating_sub(1))),
    };
    if start > end || start >= size {
        return Err(OutOfRange);
    }
    Ok(Some((start, end)))
}

/// Lê até o fim, até `most` bytes ou até acabar o prazo, que vale para a resposta inteira: quem responde aos poucos não o renova.
pub fn read_until(stream: &mut TcpStream, most: usize, limit: Duration) -> Vec<u8> {
    let until = Instant::now() + limit;
    let mut data = Vec::new();
    let mut chunk = [0; 8192];
    while data.len() < most {
        let left = until.saturating_duration_since(Instant::now());
        if left.is_zero() || stream.set_read_timeout(Some(left)).is_err() {
            break;
        }
        match stream.read(&mut chunk) {
            Ok(count) if count > 0 => data.extend_from_slice(&chunk[..count.min(most - data.len())]),
            Err(e) if e.kind() == io::ErrorKind::Interrupted => {}
            _ => break,
        }
    }
    data
}

/// Pedido simples a um aparelho da rede. Devolve o código e o corpo.
pub fn fetch(address: SocketAddr, method: &str, path: &str, body: &str) -> io::Result<(u16, String)> {
    fetch_with(address, method, path, "", body)
}

/// Como `fetch`, com cabeçalhos a mais, cada um terminado em `\r\n`.
pub fn fetch_with(address: SocketAddr, method: &str, path: &str, headers: &str, body: &str) -> io::Result<(u16, String)> {
    let limit = Duration::from_secs(4);
    let mut stream = TcpStream::connect_timeout(&address, Duration::from_secs(2))?;
    stream.set_write_timeout(Some(limit))?;
    let request = format!(
        "{method} {path} HTTP/1.1\r\nHost: {address}\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: {}\r\nConnection: close\r\n{headers}\r\n{body}",
        body.len()
    );
    stream.write_all(request.as_bytes())?;
    // Alguns aparelhos demoram a encerrar a conexão: o que já chegou basta.
    let reply = read_until(&mut stream, 256 * 1024, limit);
    let text = String::from_utf8_lossy(&reply);
    let status = text.split(' ').nth(1).and_then(|code| code.parse().ok()).ok_or(io::ErrorKind::InvalidData)?;
    Ok((status, text.split_once("\r\n\r\n").map(|(_, body)| body.to_string()).unwrap_or_default()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ranges() {
        assert_eq!(parse_range(None, 100), Ok(None));
        assert_eq!(parse_range(Some("bytes=0-"), 100), Ok(Some((0, 99))));
        assert_eq!(parse_range(Some("bytes=10-19"), 100), Ok(Some((10, 19))));
        assert_eq!(parse_range(Some("bytes=90-500"), 100), Ok(Some((90, 99))));
        assert_eq!(parse_range(Some("bytes=-5"), 100), Ok(Some((95, 99))));
        for bad in ["bytes=100-", "bytes=20-10", "bytes=x-", "bytes=-0"] {
            assert_eq!(parse_range(Some(bad), 100), Err(OutOfRange), "{bad}");
        }
    }

    #[test]
    fn forms() {
        assert_eq!(parse_form("a=1%202+3&b&tr=udp%3A%2F%2Fx"), [("a".into(), "1 2 3".into()), ("b".into(), String::new()), ("tr".into(), "udp://x".into())]);
        assert_eq!(unescape("%zz%4"), "%zz%4");
        assert_eq!(unescape(&escape("São Paulo/&=%")), "São Paulo/&=%");
    }

    #[test]
    fn a_dripping_answer_does_not_hold_us() {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let mut stream = TcpStream::connect(listener.local_addr().unwrap()).unwrap();
        std::thread::spawn(move || {
            let (mut slow, _) = listener.accept().unwrap();
            while slow.write_all(b"x").is_ok() {
                std::thread::sleep(Duration::from_millis(50));
            }
        });
        let start = Instant::now();
        let got = read_until(&mut stream, 1000, Duration::from_millis(400));
        assert!(!got.is_empty() && start.elapsed() < Duration::from_secs(3));
        assert_eq!(read_until(&mut stream, 3, Duration::from_secs(5)).len(), 3);
    }

    #[test]
    fn heads() {
        let request = parse_head("GET /a/b?c=d HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer abc").unwrap();
        assert_eq!((request.path.as_str(), request.query.as_str(), request.bearer()), ("/a/b", "c=d", Some("abc")));
        for bad in ["GET", "GET / HTTP/2", "GET http://x/ HTTP/1.1", "GET / x HTTP/1.1", "GET / HTTP/1.1\r\nsem dois pontos"] {
            assert!(parse_head(bad).is_none(), "{bad}");
        }
    }
}
