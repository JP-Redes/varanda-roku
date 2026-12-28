//! O servidor inteiro contra um tracker e participantes simulados nesta máquina.
use std::io::{Read, Write};
use std::net::{SocketAddr, TcpListener, TcpStream};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU32, Ordering::Relaxed};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};
use varanda_servidor::peer::{parse, Message, META_PART};
use varanda_servidor::server::{Options, Server};
use varanda_servidor::session::Config;
use varanda_servidor::sha1::{sha1, Hash};
use varanda_servidor::util::hex;

const PIECE: usize = 256 * 1024;
const TOKEN: &str = "00112233445566778899aabbccddeeff";

struct Torrent {
    content: Vec<u8>,
    info: Vec<u8>,
    hash: Hash,
    /// Onde o vídeo começa: há um arquivo menor antes dele.
    video_at: usize,
}

fn torrent(size: usize) -> Arc<Torrent> {
    let mut seed = 0x9E37_79B9_7F4A_7C15u64;
    let content: Vec<u8> = (0..size)
        .map(|_| {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            seed as u8
        })
        .collect();
    let video_at = 100_001;
    let mut info = format!("d5:filesld6:lengthi{video_at}e4:pathl8:leia.txteed6:lengthi{}e4:pathl9:filme.mkveee4:name5:teste12:piece lengthi{PIECE}e6:pieces{}:", size - video_at, size.div_ceil(PIECE) * 20).into_bytes();
    content.chunks(PIECE).for_each(|piece| info.extend(sha1(piece)));
    info.push(b'e');
    let hash = sha1(&info);
    Arc::new(Torrent { content, info, hash, video_at })
}

#[derive(Clone, Copy)]
struct Habits {
    corrupt: bool,
    /// Só tem as partes de número par.
    half: bool,
    /// Encerra a conexão depois de tantos blocos.
    quits_after: usize,
}

/// Tipos de mensagem que o servidor mandou ao participante de `127.0.0.3`, um bit por tipo.
static HEARD: AtomicU32 = AtomicU32::new(0);

const HONEST: Habits = Habits { corrupt: false, half: false, quits_after: usize::MAX };

fn seeder(torrent: &Arc<Torrent>, ip: &str, habits: Habits) -> SocketAddr {
    let listener = TcpListener::bind((ip, 0)).unwrap();
    let address = listener.local_addr().unwrap();
    let torrent = Arc::clone(torrent);
    thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let torrent = Arc::clone(&torrent);
            thread::spawn(move || share(stream, &torrent, habits));
        }
    });
    address
}

fn share(mut stream: TcpStream, torrent: &Torrent, habits: Habits) -> Option<()> {
    let send = |stream: &mut TcpStream, kind: u8, parts: &[&[u8]]| {
        let body = parts.concat();
        let mut out = (body.len() as u32 + 1).to_be_bytes().to_vec();
        out.push(kind);
        out.extend(body);
        stream.write_all(&out).ok()
    };
    let mut hello = [0; 68];
    stream.read_exact(&mut hello).ok()?;
    assert_eq!(hello[28..48], torrent.hash);
    hello[48..68].copy_from_slice(b"-XX0000-abcdefghijkl");
    stream.write_all(&hello).ok()?;
    let pieces = torrent.content.len().div_ceil(PIECE);
    let mut bits = vec![0u8; pieces.div_ceil(8)];
    (0..pieces).filter(|p| !habits.half || p % 2 == 0).for_each(|p| bits[p / 8] |= 0x80 >> (p % 8));
    send(&mut stream, 5, &[&bits])?;
    let text = format!("d1:md11:ut_metadatai9ee13:metadata_sizei{}ee", torrent.info.len());
    send(&mut stream, 20, &[&[0], text.as_bytes()])?;
    let curious = stream.local_addr().ok()?.ip().to_string() == "127.0.0.3";
    send(&mut stream, 2, &[])?;
    let mut data = Vec::new();
    let mut chunk = vec![0; 65536];
    let mut sent = 0;
    loop {
        let count = stream.read(&mut chunk).ok().filter(|c| *c > 0)?;
        data.extend_from_slice(&chunk[..count]);
        let mut at = 0;
        while let Some((message, used)) = parse(&data[at..]).unwrap() {
            at += used;
            if curious {
                let kind = match message {
                    Message::Unchoke => 1,
                    Message::Have(piece) => {
                        send(&mut stream, 6, &[&piece.to_be_bytes(), &[0; 4], &16384u32.to_be_bytes()])?;
                        4
                    }
                    Message::Bitfield(_) => 5,
                    Message::Piece { .. } => 7,
                    _ => 0,
                };
                HEARD.fetch_or(1 << kind, Relaxed);
            }
            match message {
                Message::Interested => send(&mut stream, 1, &[])?,
                Message::Extended(9, ask) => {
                    let ask = String::from_utf8_lossy(ask);
                    let part: usize = ask.split("piecei").nth(1).unwrap().trim_end_matches('e').parse().unwrap();
                    let head = format!("d8:msg_typei1e5:piecei{part}e10:total_sizei{}ee", torrent.info.len());
                    send(&mut stream, 20, &[&[2], head.as_bytes(), torrent.info.chunks(META_PART).nth(part).unwrap()])?;
                }
                Message::Request(ask) => {
                    let start = ask.piece as usize * PIECE + ask.begin as usize;
                    let mut block = torrent.content[start..start + ask.len as usize].to_vec();
                    if habits.corrupt {
                        block[0] ^= 1;
                    }
                    send(&mut stream, 7, &[&ask.piece.to_be_bytes(), &ask.begin.to_be_bytes(), &block])?;
                    sent += 1;
                    if sent >= habits.quits_after {
                        return None;
                    }
                }
                _ => {}
            }
        }
        data.drain(..at);
    }
}

fn tracker(peers: Vec<SocketAddr>) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/announce", listener.local_addr().unwrap());
    thread::spawn(move || {
        for mut stream in listener.incoming().flatten() {
            let _ = stream.read(&mut [0; 2048]);
            let list: String = peers.iter().map(|p| format!("d2:ip{}:{}4:porti{}ee", p.ip().to_string().len(), p.ip(), p.port())).collect();
            let body = format!("d8:intervali60e5:peersl{list}ee");
            let _ = stream.write_all(format!("HTTP/1.0 200 OK\r\n\r\n{body}").as_bytes());
        }
    });
    url
}

struct House {
    server: Arc<Server>,
    dir: PathBuf,
}

impl House {
    fn new(name: &str, cache: u64) -> Self {
        let dir = std::env::temp_dir().join(format!("varanda-teste-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("pareados.txt"), format!("{TOKEN} 192.168.0.9 Sala\n")).unwrap();
        let session = Config { cache_dir: dir.join("cache"), cache_bytes: cache, upload_rate: 1 << 20, public_network: false, sharing: Default::default(), allow_local: true };
        let server = Server::start(Options { port: 0, data_dir: dir.clone(), name: "Teste".into(), session }).unwrap();
        Self { server, dir }
    }

    fn ask(&self, method: &str, path: &str, headers: &str, body: &str) -> (u16, String, Vec<u8>) {
        let mut stream = TcpStream::connect(("127.0.0.1", self.server.port)).unwrap();
        stream.set_read_timeout(Some(Duration::from_secs(20))).unwrap();
        write!(stream, "{method} {path} HTTP/1.1\r\nHost: 127.0.0.1:{}\r\n{headers}Content-Length: {}\r\n\r\n{body}", self.server.port, body.len()).unwrap();
        let mut reply = Vec::new();
        stream.read_to_end(&mut reply).unwrap();
        let cut = reply.windows(4).position(|w| w == b"\r\n\r\n").unwrap();
        let head = String::from_utf8(reply[..cut].to_vec()).unwrap();
        (head[9..12].parse().unwrap(), head, reply[cut + 4..].to_vec())
    }

    fn api(&self, method: &str, path: &str, body: &str) -> (u16, String) {
        let (status, _, body) = self.ask(method, path, &format!("Authorization: Bearer {TOKEN}\r\n"), body);
        (status, String::from_utf8(body).unwrap())
    }

    /// Abre o torrent e espera ficar pronto. Devolve o número da sessão e o caminho do vídeo.
    fn open(&self, torrent: &Torrent, tracker: &str) -> (String, String) {
        let (status, text) = self.api("POST", "/v1/sessions", &format!("hash={}&file=1&tr={tracker}&tr=udp://127.0.0.1:9/mudo", hex(&torrent.hash)));
        assert_eq!(status, 201, "{text}");
        let id = field(&text, "id");
        let start = Instant::now();
        loop {
            let (_, text) = self.api("GET", &format!("/v1/sessions/{id}"), "");
            if field(&text, "state") == "ready" {
                return (id, field(&text, "stream"));
            }
            assert!(start.elapsed() < Duration::from_secs(20), "{text}");
            thread::sleep(Duration::from_millis(20));
        }
    }
}

impl Drop for House {
    fn drop(&mut self) {
        self.server.stop();
        thread::sleep(Duration::from_millis(300));
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn field(json: &str, name: &str) -> String {
    json.split(&format!("\"{name}\":\"")).nth(1).unwrap_or_else(|| panic!("{name} em {json}")).split('"').next().unwrap().into()
}

#[test]
fn plays_from_start_to_end_and_in_pieces() {
    let torrent = torrent(40 << 20);
    let house = House::new("tudo", 1 << 30);
    let peers = vec![seeder(&torrent, "127.0.0.1", HONEST), seeder(&torrent, "127.0.0.1", Habits { half: true, ..HONEST }), seeder(&torrent, "127.0.0.1", Habits { quits_after: 40, ..HONEST })];
    let (id, path) = house.open(&torrent, &tracker(peers));
    let video = &torrent.content[torrent.video_at..];
    assert!(path.ends_with(".mkv"));

    let (status, head, body) = house.ask("GET", &path, "", "");
    assert_eq!((status, body.len()), (200, video.len()));
    assert!(body == video && head.contains("video/x-matroska"));

    let (status, head, body) = house.ask("GET", &path, "Range: bytes=262000-900000\r\n", "");
    assert!(status == 206 && body == video[262_000..=900_000]);
    assert!(head.contains(&format!("Content-Range: bytes 262000-900000/{}", video.len())));
    let (_, _, body) = house.ask("GET", &path, "Range: bytes=-1000\r\n", "");
    assert!(body == video[video.len() - 1000..]);
    let (status, head, body) = house.ask("HEAD", &path, "", "");
    assert!(status == 200 && body.is_empty() && head.contains(&format!("Content-Length: {}", video.len())));
    assert_eq!(house.ask("GET", &path, "Range: bytes=999999999-\r\n", "").0, 416);

    let cached = || std::fs::read_dir(house.dir.join("cache")).unwrap().count();
    assert_eq!(cached(), 1);
    assert_eq!(house.api("DELETE", &format!("/v1/sessions/{id}"), "").0, 204);
    assert_eq!(house.ask("GET", &path, "", "").0, 404);
    let start = Instant::now();
    while cached() > 0 {
        assert!(start.elapsed() < Duration::from_secs(1), "o vídeo devia ter sido apagado");
        thread::sleep(Duration::from_millis(50));
    }
}

#[test]
fn sends_nothing_unless_sharing_is_on() {
    let torrent = torrent(3 << 20);
    let house = House::new("envio", 1 << 30);
    let key = format!("X-Varanda-Painel: {}\r\n", house.server.control);
    let url = tracker(vec![seeder(&torrent, "127.0.0.3", HONEST)]);
    let (id, _) = house.open(&torrent, &url);
    thread::sleep(Duration::from_millis(1500));
    assert_eq!(HEARD.load(Relaxed) & !1, 0, "não devia liberar, anunciar nem enviar nada");
    house.api("DELETE", &format!("/v1/sessions/{id}"), "");
    assert_eq!(house.ask("POST", "/painel/compartilhar", &key, "ligado=1").0, 200);
    assert_eq!(std::fs::read_to_string(house.dir.join("compartilhar.txt")).unwrap(), "sim");
    house.open(&torrent, &url);
    let start = Instant::now();
    while HEARD.load(Relaxed) & 0b10010 != 0b10010 {
        assert!(start.elapsed() < Duration::from_secs(5), "com a opção ligada, devia liberar e anunciar");
        thread::sleep(Duration::from_millis(20));
    }
}

#[test]
fn survives_corrupt_data() {
    let torrent = torrent(12 << 20);
    let house = House::new("corrompido", 1 << 30);
    let peers = vec![seeder(&torrent, "127.0.0.2", Habits { corrupt: true, ..HONEST }), seeder(&torrent, "127.0.0.1", HONEST)];
    let (_, path) = house.open(&torrent, &tracker(peers));
    assert!(house.ask("GET", &path, "", "").2 == torrent.content[torrent.video_at..]);
}

#[test]
fn small_disk_still_plays_everything_even_jumping_around() {
    let torrent = torrent(120 << 20);
    let house = House::new("pequeno", 1 << 20);
    let (_, path) = house.open(&torrent, &tracker(vec![seeder(&torrent, "127.0.0.1", HONEST)]));
    let video = &torrent.content[torrent.video_at..];
    for start in [90 << 20, 10 << 20, 60 << 20, 0] {
        let end = start + (3 << 20);
        let (_, _, body) = house.ask("GET", &path, &format!("Range: bytes={start}-{}\r\n", end - 1), "");
        assert!(body == video[start..end], "início {start}");
    }
    assert!(house.ask("GET", &path, "", "").2 == video);
    let size: u64 = std::fs::read_dir(house.dir.join("cache")).unwrap().map(|f| f.unwrap().metadata().unwrap().len()).sum();
    assert!(size <= 72 << 20, "usou {size} bytes");
}

#[test]
fn only_the_paired_tv_may_open() {
    let house = House::new("acesso", 1 << 30);
    let body = format!("hash={}", "ab".repeat(20));
    assert_eq!(house.ask("POST", "/v1/sessions", "", &body).0, 401);
    assert_eq!(house.ask("POST", "/v1/sessions", "Authorization: Bearer errada\r\n", &body).0, 401);
    assert_eq!(house.api("POST", "/v1/sessions", "hash=curta").0, 400);
    assert_eq!(house.api("POST", "/v1/sessions", &format!("{body}&resume=7")).0, 400);
    assert_eq!(house.ask("GET", "/painel/estado", "", "").0, 404);
    assert_eq!(house.ask("GET", "/painel/estado", "X-Varanda-Painel: chute\r\n", "").0, 404);
    let key = format!("X-Varanda-Painel: {}\r\n", house.server.control);
    let (status, _, state) = house.ask("GET", "/painel/estado", &key, "");
    assert!(status == 200 && String::from_utf8(state).unwrap().contains(r#""nome":"Sala","estado":"conectada""#));
    assert_eq!(house.ask("POST", "/painel/conectar", &key, "ip=8.8.8.8").0, 400);
    // Sem a chave, o servidor diz o que é, mas não o nome do aparelho.
    let stranger = String::from_utf8(house.ask("GET", "/v1/ola", "", "").2).unwrap();
    assert!(stranger.contains(r#""name":"","paired":false"#), "{stranger}");
    assert!(house.api("GET", "/v1/ola", "").1.contains(r#""paired":true"#));
    assert_eq!(house.ask("POST", "/painel/esquecer", &key, "ip=192.168.0.9").0, 200);
    assert_eq!(house.api("POST", "/v1/sessions", &body).0, 401);
}
