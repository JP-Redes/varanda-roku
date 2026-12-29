//! Lista de participantes a tentar e limite de envio.
use crate::util::{lock, Home};
use std::collections::{HashMap, HashSet, VecDeque};
use std::net::{IpAddr, SocketAddr};
use std::sync::{Condvar, Mutex, PoisonError};
use std::time::{Duration, Instant};

const MAX_KNOWN: usize = 5000;
/// Quantos endereços cabem a cada participante que indica outros, e a todos eles juntos: a lista não pode ser de um só.
const MAX_FROM_PEER: u32 = 200;
const MAX_EXCHANGED: usize = MAX_KNOWN / 2;
/// Depois desse tempo, quem não respondia volta a valer se alguém o indicar: a queda pode ter sido da nossa rede.
const FORGIVEN: Duration = Duration::from_secs(300);

/// De onde veio um endereço.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Source {
    /// Tracker que veio no link.
    Tracker,
    /// DHT e trackers públicos. Um torrent privado não pode usar.
    Public,
    /// Indicado por outro participante (PEX), que está neste endereço.
    Peer(IpAddr),
}

struct Entry {
    tries: u32,
    source: Source,
}

#[derive(Default)]
struct Known {
    ready: VecDeque<SocketAddr>,
    later: Vec<(Instant, SocketAddr)>,
    all: HashMap<SocketAddr, Entry>,
    /// Quem saiu da lista por falhar, e quando.
    gone: HashMap<SocketAddr, Instant>,
    banned: HashSet<IpAddr>,
    /// Quantos endereços cada participante já indicou.
    given: HashMap<IpAddr, u32>,
    /// O torrent é privado: só valem os trackers dele.
    private: bool,
}

pub struct Candidates {
    known: Mutex<Known>,
    arrived: Condvar,
    allow_local: bool,
    home: Home,
}

impl Candidates {
    pub fn new(allow_local: bool) -> Self {
        Self { known: Mutex::default(), arrived: Condvar::new(), allow_local, home: Home::find() }
    }

    pub fn add(&self, source: Source, list: impl IntoIterator<Item = SocketAddr>) -> usize {
        self.add_at(source, list, Instant::now())
    }

    fn add_at(&self, source: Source, list: impl IntoIterator<Item = SocketAddr>, now: Instant) -> usize {
        let mut known = lock(&self.known);
        if known.private && source != Source::Tracker {
            return 0;
        }
        let mut room = match source {
            Source::Peer(_) => MAX_EXCHANGED.saturating_sub(known.all.values().filter(|e| matches!(e.source, Source::Peer(_))).count()),
            _ => MAX_KNOWN,
        };
        let mut added = 0;
        for address in list {
            if known.gone.get(&address).is_some_and(|at| now.saturating_duration_since(*at) > FORGIVEN) {
                known.gone.remove(&address);
                known.all.remove(&address);
            }
            if address.port() == 0 || known.banned.contains(&address.ip()) || (!self.allow_local && self.home.has(address.ip())) {
                continue;
            }
            if known.all.contains_key(&address) {
                continue;
            }
            if let Source::Peer(ip) = source {
                let given = known.given.entry(ip).or_insert(0);
                if room == 0 || *given >= MAX_FROM_PEER {
                    break;
                }
                *given += 1;
                room -= 1;
            }
            if known.all.len() >= MAX_KNOWN && !known.make_room(source) {
                break;
            }
            known.all.insert(address, Entry { tries: 0, source });
            known.ready.push_back(address);
            added += 1;
        }
        drop(known);
        self.arrived.notify_all();
        added
    }

    pub fn next(&self, wait: Duration) -> Option<SocketAddr> {
        let mut known = lock(&self.known);
        if known.ready.is_empty() {
            known.promote();
        }
        if known.ready.is_empty() {
            known = self.arrived.wait_timeout(known, wait).unwrap_or_else(PoisonError::into_inner).0;
        }
        known.ready.pop_front()
    }

    pub fn waiting(&self) -> bool {
        !lock(&self.known).ready.is_empty()
    }

    /// Volta à lista depois de um tempo; quem falha várias vezes sai dela.
    pub fn retry(&self, address: SocketAddr, useful: bool) {
        let mut known = lock(&self.known);
        if known.banned.contains(&address.ip()) {
            return;
        }
        let entry = known.all.entry(address).or_insert(Entry { tries: 0, source: Source::Tracker });
        entry.tries = if useful { 0 } else { entry.tries + 1 };
        if entry.tries <= 3 {
            let wait = if useful { 10 } else { 45 * u64::from(entry.tries) };
            known.later.push((Instant::now() + Duration::from_secs(wait), address));
        } else {
            known.gone.insert(address, Instant::now());
        }
    }

    /// Nunca mais fala com esse endereço, em porta nenhuma.
    pub fn ban(&self, ip: IpAddr) {
        let mut known = lock(&self.known);
        known.banned.insert(ip);
        known.ready.retain(|a| a.ip() != ip);
        known.later.retain(|(_, a)| a.ip() != ip);
    }

    pub fn is_banned(&self, ip: IpAddr) -> bool {
        lock(&self.known).banned.contains(&ip)
    }

    /// O torrent é privado: esquece quem ainda não foi chamado e não veio dos trackers dele.
    pub fn only_trackers(&self) {
        let mut known = lock(&self.known);
        known.private = true;
        known.drop_waiting(|source| source != Source::Tracker);
    }

    pub fn wake(&self) {
        self.arrived.notify_all();
    }
}

impl Known {
    /// Tira da fila quem veio de uma dessas origens.
    fn drop_waiting(&mut self, unwanted: impl Fn(Source) -> bool) {
        let Self { ready, later, all, .. } = self;
        let mut stays = |address: &SocketAddr| {
            let leaves = all.get(address).is_some_and(|e| unwanted(e.source));
            if leaves {
                all.remove(address);
            }
            !leaves
        };
        ready.retain(&mut stays);
        later.retain(|(_, address)| stays(address));
    }

    /// Lista cheia: saem os que falharam e, para dar lugar a um tracker ou à DHT, os que outros participantes indicaram.
    fn make_room(&mut self, source: Source) -> bool {
        for (address, _) in self.gone.drain() {
            self.all.remove(&address);
        }
        if self.all.len() >= MAX_KNOWN && !matches!(source, Source::Peer(_)) {
            self.drop_waiting(|source| matches!(source, Source::Peer(_)));
        }
        self.all.len() < MAX_KNOWN
    }

    fn promote(&mut self) {
        let now = Instant::now();
        let (due, later) = std::mem::take(&mut self.later).into_iter().partition(|(at, _)| *at <= now);
        self.later = later;
        let due: Vec<(Instant, SocketAddr)> = due;
        self.ready.extend(due.into_iter().map(|(_, address)| address));
    }
}

/// Balde de fichas: limita a média de envio, com folga de um segundo.
pub struct Limiter {
    state: Mutex<(f64, Instant)>,
    rate: f64,
}

impl Limiter {
    pub fn new(bytes_per_second: u64) -> Self {
        Self { state: Mutex::new((0.0, Instant::now())), rate: bytes_per_second as f64 }
    }

    pub fn take(&self, bytes: u32) -> bool {
        let mut state = lock(&self.state);
        let now = Instant::now();
        state.0 = (state.0 + now.duration_since(state.1).as_secs_f64() * self.rate).min(self.rate.max(f64::from(bytes)));
        state.1 = now;
        if self.rate <= 0.0 || state.0 < f64::from(bytes) {
            return false;
        }
        state.0 -= f64::from(bytes);
        true
    }
}

/// Endereços no formato compacto: 6 bytes (IPv4) ou 18 bytes (IPv6) cada.
pub fn compact_peers(bytes: &[u8], v6: bool) -> Vec<SocketAddr> {
    let size = if v6 { 18 } else { 6 };
    bytes
        .chunks_exact(size)
        .filter_map(|part| {
            let (ip, port) = part.split_at(size - 2);
            let ip = if v6 { IpAddr::from(<[u8; 16]>::try_from(ip).ok()?) } else { IpAddr::from(<[u8; 4]>::try_from(ip).ok()?) };
            Some(SocketAddr::new(ip, u16::from_be_bytes([port[0], port[1]])))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refuses_local_repeated_and_banned() {
        let list = Candidates::new(false);
        let good: SocketAddr = "8.8.8.8:1000".parse().unwrap();
        assert_eq!(list.add(Source::Tracker, [good, good, "192.168.0.1:80".parse().unwrap(), "9.9.9.9:0".parse().unwrap()]), 1);
        assert_eq!(list.next(Duration::ZERO), Some(good));
        list.ban("1.1.1.1".parse().unwrap());
        assert_eq!(list.add(Source::Tracker, ["1.1.1.1:5".parse().unwrap()]), 0);
        assert_eq!(list.next(Duration::ZERO), None);
    }

    #[test]
    fn whoever_failed_comes_back_after_a_while() {
        let list = Candidates::new(false);
        let peer: SocketAddr = "8.8.8.8:1000".parse().unwrap();
        assert_eq!(list.add(Source::Tracker, [peer]), 1);
        assert_eq!(list.next(Duration::ZERO), Some(peer));
        (0..4).for_each(|_| list.retry(peer, false));
        assert_eq!(list.add(Source::Tracker, [peer]), 0);
        assert_eq!(list.add_at(Source::Tracker, [peer], Instant::now() + FORGIVEN + Duration::from_secs(1)), 1);
        assert_eq!(list.next(Duration::ZERO), Some(peer));
    }

    fn many(net: u8, count: u32) -> Vec<SocketAddr> {
        (0..count).map(|i| SocketAddr::from(([net, (i >> 16) as u8, (i >> 8) as u8, i as u8], 1000))).collect()
    }

    #[test]
    fn one_peer_cannot_fill_the_list() {
        let list = Candidates::new(false);
        let liar = Source::Peer("8.8.8.8".parse().unwrap());
        for round in 0..50 {
            list.add(liar, many(20 + round, 200));
        }
        assert_eq!(lock(&list.known).all.len(), MAX_FROM_PEER as usize);
        // Nem vários juntos: sempre sobra lugar para os trackers.
        for peer in 0..100 {
            list.add(Source::Peer(IpAddr::from([9, 9, 9, peer])), many(100 + peer, 200));
        }
        assert_eq!(lock(&list.known).all.len(), MAX_EXCHANGED);
        assert_eq!(list.add(Source::Tracker, many(70, MAX_KNOWN as u32)), MAX_KNOWN);
        assert_eq!(lock(&list.known).all.len(), MAX_KNOWN, "os indicados deram lugar");
    }

    #[test]
    fn those_who_failed_make_room_in_a_full_list() {
        let list = Candidates::new(false);
        list.add(Source::Tracker, many(70, MAX_KNOWN as u32));
        let new: SocketAddr = "8.8.8.8:1000".parse().unwrap();
        assert_eq!(list.add(Source::Tracker, [new]), 0);
        let failed = list.next(Duration::ZERO).unwrap();
        (0..4).for_each(|_| list.retry(failed, false));
        assert_eq!(list.add(Source::Tracker, [new]), 1);
    }

    #[test]
    fn a_banned_address_leaves_the_queue() {
        let list = Candidates::new(false);
        let bad: Vec<SocketAddr> = (1..5).map(|port| SocketAddr::from(([1, 1, 1, 1], port))).collect();
        let good: SocketAddr = "8.8.8.8:1000".parse().unwrap();
        list.add(Source::Tracker, bad.iter().copied().chain([good]));
        list.retry(bad[0], true);
        list.ban(bad[0].ip());
        assert!(list.is_banned(bad[0].ip()) && lock(&list.known).later.is_empty());
        assert_eq!((list.next(Duration::ZERO), list.next(Duration::ZERO)), (Some(good), None));
    }

    #[test]
    fn a_private_torrent_forgets_who_came_from_elsewhere() {
        let list = Candidates::new(false);
        let own: SocketAddr = "8.8.8.8:1000".parse().unwrap();
        list.add(Source::Public, many(70, 3));
        list.add(Source::Peer(own.ip()), many(71, 3));
        list.add(Source::Tracker, [own]);
        list.only_trackers();
        assert_eq!((list.next(Duration::ZERO), list.next(Duration::ZERO)), (Some(own), None));
        assert_eq!(list.add(Source::Public, many(72, 3)) + list.add(Source::Peer(own.ip()), many(73, 3)), 0);
    }

    #[test]
    fn reads_compact_addresses() {
        assert_eq!(compact_peers(&[1, 2, 3, 4, 0x1a, 0xe1, 9], false), ["1.2.3.4:6881".parse().unwrap()]);
        assert_eq!(compact_peers(&[0; 18], true).len(), 1);
    }

    #[test]
    fn limiter_blocks_bursts() {
        assert!(!Limiter::new(0).take(1));
        let limiter = Limiter::new(1000);
        assert!(!limiter.take(900));
    }
}
