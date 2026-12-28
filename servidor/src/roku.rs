//! Acha as TVs Roku da casa (SSDP) e oferece o servidor ao app Varanda.
use crate::http;
use crate::util::{home_addresses, is_local};
use std::collections::HashSet;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket};
use std::thread;
use std::time::{Duration, Instant};

const ECP: u16 = 8060;
/// Porta em que o Varanda escuta enquanto a tela Torrents está aberta na TV.
pub const PAIR_PORT: u16 = 11481;

#[derive(Clone, Debug, PartialEq)]
pub struct Tv {
    pub ip: IpAddr,
    pub name: String,
}

pub fn discover() -> Vec<Tv> {
    // Pergunta em cada rede desta máquina: com VPN, a TV não está na da saída para a internet.
    let searches: Vec<_> = home_addresses().into_iter().take(4).map(|ip| thread::spawn(move || search_from(ip))).collect();
    let found: HashSet<IpAddr> = searches.into_iter().filter_map(|t| t.join().ok()).flatten().collect();
    let asks: Vec<_> = found.into_iter().take(16).map(|ip| thread::spawn(move || identify(ip))).collect();
    let mut tvs: Vec<Tv> = asks.into_iter().filter_map(|t| t.join().ok().flatten()).collect();
    tvs.sort_by(|a, b| a.name.cmp(&b.name));
    tvs
}

fn search_from(own: Ipv4Addr) -> HashSet<IpAddr> {
    let mut found = HashSet::new();
    let socket = UdpSocket::bind((own, 0)).ok();
    if let Some(socket) = socket.filter(|s| s.set_read_timeout(Some(Duration::from_millis(300))).is_ok()) {
        let question = b"M-SEARCH * HTTP/1.1\r\nHost: 239.255.255.250:1900\r\nMan: \"ssdp:discover\"\r\nST: roku:ecp\r\nMX: 1\r\n\r\n";
        let mut buffer = [0; 2048];
        let until = Instant::now() + Duration::from_secs(3);
        let mut asked = 0;
        while Instant::now() < until {
            if asked < 3 {
                let _ = socket.send_to(question, "239.255.255.250:1900");
                asked += 1;
            }
            while Instant::now() < until {
                let Ok((count, from)) = socket.recv_from(&mut buffer) else { break };
                let text = String::from_utf8_lossy(&buffer[..count]).to_ascii_lowercase();
                if text.contains("roku:ecp") && is_local(from.ip()) {
                    found.insert(from.ip());
                }
            }
        }
    }
    found
}

pub fn identify(ip: IpAddr) -> Option<Tv> {
    let (status, body) = http::fetch(SocketAddr::new(ip, ECP), "GET", "/query/device-info", "").ok()?;
    if status != 200 || !body.contains("<device-info>") {
        return None;
    }
    let name = tag(&body, "user-device-name").or_else(|| tag(&body, "friendly-device-name")).or_else(|| tag(&body, "model-name"));
    Some(Tv { ip, name: name.unwrap_or_else(|| "Roku".into()) })
}

fn tag(xml: &str, name: &str) -> Option<String> {
    let start = xml.split_once(&format!("<{name}>"))?.1;
    let text = start.split_once("</")?.0.trim();
    let text = text.replace("&quot;", "\"").replace("&apos;", "'").replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&");
    let text: String = text.chars().filter(|c| !c.is_control()).take(60).collect();
    (!text.is_empty()).then_some(text)
}

/// Manda endereço e chave para a TV, que pede confirmação na tela.
pub fn offer(ip: IpAddr, server: &str, token: &str, name: &str) -> bool {
    let body = format!("server={}&token={token}&name={}", http::escape(server), http::escape(name));
    http::fetch(SocketAddr::new(ip, PAIR_PORT), "POST", "/parear", &body).is_ok_and(|(status, _)| status == 200)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_names() {
        let xml = "<device-info><user-device-name>Sala &amp; Quarto</user-device-name><model-name></model-name></device-info>";
        assert_eq!(tag(xml, "user-device-name").as_deref(), Some("Sala & Quarto"));
        assert_eq!(tag(xml, "model-name"), None);
        assert_eq!(tag(xml, "outro"), None);
    }
}
