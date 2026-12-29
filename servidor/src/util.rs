//! Utilidades: números aleatórios do sistema, hexadecimal, JSON de saída e endereços.
use std::fmt::Write;
use std::io::{self, Write as _};
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, ToSocketAddrs, UdpSocket};
use std::path::Path;
use std::sync::{Mutex, MutexGuard, PoisonError};

/// Uma thread que falhou não pode derrubar as outras: segue com os dados como estavam.
pub fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

pub fn random_bytes<const N: usize>() -> [u8; N] {
    let mut out = [0; N];
    fill_random(&mut out).expect("o sistema não forneceu números aleatórios");
    out
}

/// Pede a função pela pasta do sistema. Ligada ao executável, a de costume (`RtlGenRandom`) traria a cryptbase.dll, que o
/// Windows procura primeiro na pasta do programa.
#[cfg(windows)]
fn fill_random(out: &mut [u8]) -> std::io::Result<()> {
    #[link(name = "kernel32")]
    extern "system" {
        fn LoadLibraryExW(name: *const u16, file: *mut u8, flags: u32) -> *mut u8;
        fn GetProcAddress(library: *mut u8, name: *const u8) -> *mut u8;
    }
    static FOUND: std::sync::OnceLock<usize> = std::sync::OnceLock::new();
    let at = *FOUND.get_or_init(|| {
        let name: Vec<u16> = "bcryptprimitives.dll\0".encode_utf16().collect();
        // SAFETY: textos terminados em zero; 0x800 procura só na pasta do sistema.
        unsafe {
            let library = LoadLibraryExW(name.as_ptr(), std::ptr::null_mut(), 0x800);
            if library.is_null() { 0 } else { GetProcAddress(library, c"ProcessPrng".as_ptr().cast()) as usize }
        }
    });
    if at == 0 {
        return Err(std::io::ErrorKind::Unsupported.into());
    }
    // SAFETY: a assinatura é a documentada; o ponteiro e o tamanho descrevem exatamente `out`.
    let done = unsafe { std::mem::transmute::<usize, unsafe extern "system" fn(*mut u8, usize) -> i32>(at)(out.as_mut_ptr(), out.len()) };
    if done == 0 { Err(std::io::Error::last_os_error()) } else { Ok(()) }
}

#[cfg(not(windows))]
fn fill_random(out: &mut [u8]) -> std::io::Result<()> {
    use std::io::Read;
    std::fs::File::open("/dev/urandom")?.read_exact(out)
}

pub fn hex(bytes: &[u8]) -> String {
    bytes.iter().fold(String::with_capacity(bytes.len() * 2), |mut out, byte| {
        let _ = write!(out, "{byte:02x}");
        out
    })
}

pub fn unhex<const N: usize>(text: &str) -> Option<[u8; N]> {
    if text.len() != N * 2 || !text.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    let mut out = [0; N];
    for (i, byte) in out.iter_mut().enumerate() {
        *byte = u8::from_str_radix(&text[i * 2..i * 2 + 2], 16).ok()?;
    }
    Some(out)
}

/// Texto entre aspas, pronto para JSON.
pub fn json(text: &str) -> String {
    let mut out = String::with_capacity(text.len() + 2);
    out.push('"');
    for c in text.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if (c as u32) < 0x20 || c == '<' || c == '\u{2028}' || c == '\u{2029}' => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// Compara sem revelar, pelo tempo, quantos caracteres estavam certos.
pub fn same_secret(a: &str, b: &str) -> bool {
    a.len() == b.len() && a.bytes().zip(b.bytes()).fold(0, |acc, (x, y)| acc | (x ^ y)) == 0
}

/// Endereço de casa, desta máquina ou reservado: a internet não pode mandar o servidor chamá-lo.
pub fn is_local(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            let [a, b, ..] = ip.octets();
            // 198.18 e 198.19 são de redes de teste internas.
            ip.is_private() || (a == 198 && (b == 18 || b == 19)) || ip.is_loopback() || ip.is_link_local() || ip.is_multicast() || a == 0 || a >= 240 || (a == 100 && (64..128).contains(&b))
        }
        IpAddr::V6(ip) => match ip.to_ipv4_mapped() {
            Some(v4) => is_local(IpAddr::V4(v4)),
            None => carried(ip).is_some_and(|v4| is_local(IpAddr::V4(v4))) || (ip.segments()[0] & 0xffc0) == 0xfec0 || ip.is_loopback() || ip.is_unspecified() || ip.is_multicast() || (ip.segments()[0] & 0xfe00) == 0xfc00 || (ip.segments()[0] & 0xffc0) == 0xfe80,
        },
    }
}

/// O IPv4 dentro de um IPv6 de passagem (6to4 e NAT64).
fn carried(ip: Ipv6Addr) -> Option<Ipv4Addr> {
    let [a, b, c, d, e, f, g, h] = ip.segments();
    let join = |high: u16, low: u16| Ipv4Addr::from(u32::from(high) << 16 | u32::from(low));
    match (a, b, c, d, e, f) {
        (0x2002, ..) => Some(join(b, c)),
        (0x64, 0xff9b, 0, 0, 0, 0) => Some(join(g, h)),
        _ => None,
    }
}

/// A rede IPv6 da casa, que usa endereços públicos: os aparelhos dela também não podem ser chamados pela internet.
#[derive(Clone, Copy, Default)]
pub struct Home(Option<[u16; 4]>);

impl Home {
    pub fn find() -> Self {
        Self(local_toward("2001:db8::1".parse().unwrap()).and_then(|ip| if let IpAddr::V6(ip) = ip { prefix(ip) } else { None }))
    }

    pub fn has(self, ip: IpAddr) -> bool {
        is_local(ip) || matches!(ip, IpAddr::V6(v6) if self.0.is_some() && prefix(v6) == self.0)
    }
}

fn prefix(ip: Ipv6Addr) -> Option<[u16; 4]> {
    ip.segments()[..4].try_into().ok()
}

/// Endereço desta máquina no caminho até `to`. Conectar um socket UDP só escolhe a rota: nada é enviado.
pub fn local_toward(to: IpAddr) -> Option<IpAddr> {
    let socket = UdpSocket::bind(if to.is_ipv4() { "0.0.0.0:0" } else { "[::]:0" }).ok()?;
    socket.connect((to, 9)).ok()?;
    socket.local_addr().ok().map(|a| a.ip()).filter(|ip| !ip.is_unspecified())
}

/// Endereços desta máquina onde pode haver uma TV, com o da saída para a internet na frente.
/// Com VPN, essa saída não leva à rede de casa; os outros vêm do nome da máquina, que no Windows traz todos.
pub fn home_addresses() -> Vec<Ipv4Addr> {
    let first = local_toward(Ipv4Addr::new(192, 0, 2, 1).into());
    let name = std::env::var("COMPUTERNAME").or_else(|_| std::env::var("HOSTNAME")).unwrap_or_default();
    let named = if name.is_empty() { None } else { (name.as_str(), 0).to_socket_addrs().ok() };
    choose_home(first.into_iter().chain(named.into_iter().flatten().map(|a| a.ip())))
}

fn choose_home(all: impl IntoIterator<Item = IpAddr>) -> Vec<Ipv4Addr> {
    let mut out = Vec::new();
    for ip in all {
        if let IpAddr::V4(ip) = ip {
            if !out.contains(&ip) && !ip.is_loopback() && !ip.is_link_local() {
                out.push(ip);
            }
        }
    }
    // Sem mexer na ordem entre iguais.
    out.sort_by_key(|ip| !ip.is_private());
    out
}

pub fn home_address() -> Option<IpAddr> {
    home_addresses().first().copied().map(IpAddr::V4)
}

/// Grava sem nunca deixar o arquivo pela metade, legível só pelo dono.
pub fn save_private(path: &Path, text: &str) -> io::Result<()> {
    let draft = path.with_extension("novo");
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create(true).truncate(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    let done = options.open(&draft).and_then(|mut file| {
        file.write_all(text.as_bytes())?;
        file.sync_all()
    });
    done.and_then(|()| std::fs::rename(&draft, path)).inspect_err(|_| {
        let _ = std::fs::remove_file(&draft);
    })
}

/// Espaço livre onde fica `dir`, quando o sistema conta.
#[cfg(windows)]
pub fn free_space(dir: &Path) -> Option<u64> {
    use std::os::windows::ffi::OsStrExt;
    #[link(name = "kernel32")]
    extern "system" {
        fn GetDiskFreeSpaceExW(dir: *const u16, free: *mut u64, total: *mut u64, all_free: *mut u64) -> i32;
    }
    let dir: Vec<u16> = dir.as_os_str().encode_wide().chain([0]).collect();
    let mut free = 0;
    // SAFETY: texto terminado em zero; os dois últimos ponteiros podem ser nulos.
    let done = unsafe { GetDiskFreeSpaceExW(dir.as_ptr(), &mut free, std::ptr::null_mut(), std::ptr::null_mut()) };
    (done != 0).then_some(free)
}

#[cfg(not(windows))]
pub fn free_space(_dir: &Path) -> Option<u64> {
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hex_roundtrip() {
        assert_eq!(unhex::<3>("00ffA1"), Some([0, 255, 0xa1]));
        assert_eq!(unhex::<3>("00ff"), None);
        assert_eq!(unhex::<2>("zz11"), None);
        assert_eq!(unhex::<1>("+1"), None);
    }

    #[test]
    fn json_escapes() {
        assert_eq!(json("a\"\\\n<é"), "\"a\\\"\\\\\\u000a\\u003cé\"");
    }

    #[test]
    fn local_addresses() {
        for text in ["192.168.0.1", "10.1.1.1", "127.0.0.1", "169.254.1.1", "0.0.0.0", "100.64.0.1", "::1", "fe80::1", "fd00::1", "::ffff:10.0.0.1", "224.0.0.1", "198.18.0.1", "fec0::1", "2002:c0a8:1::1", "64:ff9b::a00:1"] {
            assert!(is_local(text.parse().unwrap()), "{text}");
        }
        for text in ["8.8.8.8", "172.32.0.1", "2001:4860::1", "2002:808:808::1", "64:ff9b::808:808"] {
            assert!(!is_local(text.parse().unwrap()), "{text}");
        }
    }

    #[test]
    fn the_house_keeps_its_public_ipv6() {
        let home = Home(prefix("2804:14c:1:2::5".parse().unwrap()));
        assert!(home.has("2804:14c:1:2:aaaa::9".parse().unwrap()) && home.has("10.0.0.1".parse().unwrap()));
        assert!(!home.has("2804:14c:1:3::9".parse().unwrap()) && !Home::default().has("2804:14c:1:2::9".parse().unwrap()));
    }

    #[test]
    fn finds_the_way_to_each_device() {
        assert_eq!(local_toward(Ipv4Addr::LOCALHOST.into()), Some(Ipv4Addr::LOCALHOST.into()));
        let ip = |text: &str| text.parse::<IpAddr>().unwrap();
        let list = choose_home([ip("100.80.1.1"), ip("127.0.0.1"), ip("169.254.3.3"), ip("192.168.0.4"), ip("fe80::1"), ip("192.168.0.4")]);
        assert_eq!(list, [Ipv4Addr::new(192, 168, 0, 4), Ipv4Addr::new(100, 80, 1, 1)]);
    }

    #[test]
    fn a_failed_save_keeps_the_old_file() {
        let dir = std::env::temp_dir().join(format!("varanda-guardar-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("pareados.txt");
        save_private(&path, "um").unwrap();
        save_private(&path, "dois").unwrap();
        assert_eq!(std::fs::read_to_string(&path).unwrap(), "dois");
        // Uma pasta no lugar do rascunho impede a gravação.
        std::fs::create_dir(dir.join("pareados.novo")).unwrap();
        assert!(save_private(&path, "tres").is_err());
        assert_eq!(std::fs::read_to_string(&path).unwrap(), "dois");
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[cfg(windows)]
    #[test]
    fn knows_the_free_space() {
        assert!(free_space(&std::env::temp_dir()).is_some_and(|free| free > 0));
        assert_eq!(free_space(Path::new("Q:/nada/aqui")), None);
    }

    #[test]
    fn random_is_not_constant() {
        assert_ne!(random_bytes::<16>(), random_bytes::<16>());
    }
}
