//! DHT (BEP 5) em modo só de consulta (BEP 43): acha participantes perguntando a outros, sem servidor central.
use crate::bencode;
use crate::net::compact_peers;
use crate::sha1::Hash;
use crate::util::{is_local, lock, random_bytes};
use std::collections::{HashMap, HashSet};
use std::net::{SocketAddr, ToSocketAddrs, UdpSocket};
use std::sync::Mutex;
use std::time::{Duration, Instant};

const ENTRANCES: [&str; 4] = ["router.bittorrent.com:6881", "dht.transmissionbt.com:6881", "dht.libtorrent.org:25401", "router.utorrent.com:6881"];
const PARALLEL: usize = 24;
const CLOSE: usize = 16;
const MAX_NODES: usize = 1500;

/// Nós que responderam, para a próxima busca começar mais rápido.
static KNOWN: Mutex<Vec<SocketAddr>> = Mutex::new(Vec::new());

#[derive(Clone, Copy, PartialEq)]
enum State {
    New,
    Asked,
    Done,
}

struct Node {
    distance: Hash,
    address: SocketAddr,
    state: State,
}

struct Lookup {
    hash: Hash,
    nodes: Vec<Node>,
    seen: HashSet<SocketAddr>,
}

impl Lookup {
    fn add(&mut self, distance: Hash, address: SocketAddr) {
        if self.nodes.len() < MAX_NODES && address.port() != 0 && !is_local(address.ip()) && self.seen.insert(address) {
            let at = self.nodes.partition_point(|n| n.distance < distance);
            self.nodes.insert(at, Node { distance, address, state: State::New });
        }
    }

    /// O próximo a perguntar. Termina quando os mais próximos já responderam.
    fn next(&mut self) -> Option<&mut Node> {
        let mut done = 0;
        for node in &mut self.nodes {
            match node.state {
                State::New => return Some(node),
                State::Done => done += 1,
                State::Asked => {}
            }
            if done >= CLOSE {
                return None;
            }
        }
        None
    }

    fn learn(&mut self, from: SocketAddr, reply: &[u8]) -> Vec<SocketAddr> {
        if let Some(node) = self.nodes.iter_mut().find(|n| n.address == from) {
            node.state = State::Done;
        }
        let Some(message) = bencode::parse(reply) else { return Vec::new() };
        let Some(answer) = message.get("r") else { return Vec::new() };
        for part in answer.get_bytes("nodes").unwrap_or_default().chunks_exact(26) {
            let mut distance = self.hash;
            distance.iter_mut().zip(part).for_each(|(d, b)| *d ^= b);
            compact_peers(&part[20..], false).into_iter().for_each(|address| self.add(distance, address));
        }
        let values = answer.get("values").and_then(|v| v.list()).unwrap_or_default();
        values.iter().filter_map(|v| v.bytes()).flat_map(|b| compact_peers(b, b.len() == 18)).collect()
    }
}

fn query(own: &Hash, hash: &Hash, id: [u8; 2]) -> Vec<u8> {
    let mut out = b"d1:ad2:id20:".to_vec();
    out.extend(own);
    out.extend(b"9:info_hash20:");
    out.extend(hash);
    out.extend(b"e1:q9:get_peers2:roi1e1:t2:");
    out.extend(id);
    out.extend(b"1:y1:qe");
    out
}

/// Procura por até 25 segundos, entregando os endereços à medida que chegam.
pub fn lookup(hash: &Hash, stopped: impl Fn() -> bool, mut found: impl FnMut(Vec<SocketAddr>)) {
    let Ok(socket) = UdpSocket::bind("0.0.0.0:0") else { return };
    if socket.set_read_timeout(Some(Duration::from_millis(100))).is_err() {
        return;
    }
    let own: Hash = random_bytes();
    let mut search = Lookup { hash: *hash, nodes: Vec::new(), seen: HashSet::new() };
    let known = lock(&KNOWN).clone();
    let few = known.len() < 20;
    known.into_iter().for_each(|address| search.add([0xff; 20], address));
    if few {
        ENTRANCES.iter().filter_map(|name| name.to_socket_addrs().ok()).flatten().filter(SocketAddr::is_ipv4).for_each(|address| search.add([0xff; 20], address));
    }
    let start = Instant::now();
    let mut waiting: HashMap<[u8; 2], (SocketAddr, Instant)> = HashMap::new();
    let mut counter = u16::from_be_bytes(random_bytes());
    let mut good = Vec::new();
    let mut buffer = [0; 4096];
    while start.elapsed() < Duration::from_secs(25) && !stopped() {
        waiting.retain(|_, (_, at)| at.elapsed() < Duration::from_secs(2));
        while waiting.len() < PARALLEL {
            let Some(node) = search.next() else { break };
            node.state = State::Asked;
            counter = counter.wrapping_add(1);
            let id = counter.to_be_bytes();
            let _ = socket.send_to(&query(&own, hash, id), node.address);
            waiting.insert(id, (node.address, Instant::now()));
        }
        if waiting.is_empty() {
            break;
        }
        let Ok((count, from)) = socket.recv_from(&mut buffer) else { continue };
        let Some(id) = bencode::parse(&buffer[..count]).and_then(|m| <[u8; 2]>::try_from(m.get_bytes("t")?).ok()) else { continue };
        if waiting.get(&id).is_none_or(|(address, _)| *address != from) {
            continue;
        }
        waiting.remove(&id);
        good.push(from);
        let peers = search.learn(from, &buffer[..count]);
        if !peers.is_empty() {
            found(peers);
        }
    }
    if !stopped() {
        good.truncate(100);
        remember(&mut lock(&KNOWN), good);
    }
}

/// Com poucas respostas, os nós guardados já saíram do ar: a próxima busca recomeça pelas entradas.
fn remember(known: &mut Vec<SocketAddr>, good: Vec<SocketAddr>) {
    *known = if good.len() >= 20 { good } else { Vec::new() };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn learns_closest_first() {
        let mut search = Lookup { hash: [0; 20], nodes: Vec::new(), seen: HashSet::new() };
        let mut reply = b"d1:rd5:nodes52:".to_vec();
        for (id, ip) in [(9, 1), (3, 2)] {
            reply.extend([id; 20]);
            reply.extend([8, 8, 8, ip, 0, 80]);
        }
        reply.extend(b"6:valuesl6:\x01\x02\x03\x04\x00\x50ee1:t2:aa1:y1:re");
        assert_eq!(search.learn("9.9.9.9:1".parse().unwrap(), &reply), ["1.2.3.4:80".parse().unwrap()]);
        assert_eq!(search.next().unwrap().address, "8.8.8.2:80".parse().unwrap());
    }

    #[test]
    fn old_nodes_are_forgotten_when_few_answer() {
        let nodes = |count: u16| (0..count).map(|port| SocketAddr::from(([8, 8, 8, 8], port + 1))).collect::<Vec<_>>();
        let mut known = nodes(100);
        remember(&mut known, nodes(3));
        assert!(known.is_empty());
        remember(&mut known, nodes(40));
        assert_eq!(known.len(), 40);
    }

    #[test]
    fn query_is_valid_bencode() {
        let bytes = query(&[1; 20], &[2; 20], *b"xy");
        let (message, used) = bencode::parse_prefix(&bytes).unwrap();
        assert_eq!(used, bytes.len());
        assert_eq!(message.get("a").unwrap().get_bytes("info_hash"), Some(&[2; 20][..]));
    }
}
