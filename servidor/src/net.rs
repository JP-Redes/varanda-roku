//! Lista de participantes a tentar e limite de envio.
use crate::util::{lock, Home};
use std::collections::{HashMap, HashSet, VecDeque};
use std::net::{IpAddr, SocketAddr};
use std::sync::{Condvar, Mutex, PoisonError};
use std::time::{Duration, Instant};

const MAX_KNOWN: usize = 5000;
/// Depois desse tempo, quem não respondia volta a valer se alguém o indicar: a queda pode ter sido da nossa rede.
const FORGIVEN: Duration = Duration::from_secs(300);

#[derive(Default)]
struct Known {
    ready: VecDeque<SocketAddr>,
    later: Vec<(Instant, SocketAddr)>,
    tries: HashMap<SocketAddr, u32>,
    /// Quem saiu da lista por falhar, e quando.
    gone: HashMap<SocketAddr, Instant>,
    banned: HashSet<IpAddr>,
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

    pub fn add(&self, list: impl IntoIterator<Item = SocketAddr>) -> usize {
        self.add_at(list, Instant::now())
    }

    fn add_at(&self, list: impl IntoIterator<Item = SocketAddr>, now: Instant) -> usize {
        let mut known = lock(&self.known);
        let mut added = 0;
        for address in list {
            if known.gone.get(&address).is_some_and(|at| now.saturating_duration_since(*at) > FORGIVEN) {
                known.gone.remove(&address);
                known.tries.remove(&address);
            }
            if address.port() == 0 || known.tries.len() >= MAX_KNOWN || known.banned.contains(&address.ip()) || (!self.allow_local && self.home.has(address.ip())) {
                continue;
            }
            if known.tries.contains_key(&address) {
                continue;
            }
            known.tries.insert(address, 0);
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
        let tries = known.tries.entry(address).or_insert(0);
        *tries = if useful { 0 } else { *tries + 1 };
        if *tries <= 3 {
            let wait = if useful { 10 } else { 45 * u64::from(*tries) };
            known.later.push((Instant::now() + Duration::from_secs(wait), address));
        } else {
            known.gone.insert(address, Instant::now());
        }
    }

    pub fn ban(&self, ip: IpAddr) {
        lock(&self.known).banned.insert(ip);
    }

    pub fn wake(&self) {
        self.arrived.notify_all();
    }
}

impl Known {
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
        assert_eq!(list.add([good, good, "192.168.0.1:80".parse().unwrap(), "9.9.9.9:0".parse().unwrap()]), 1);
        assert_eq!(list.next(Duration::ZERO), Some(good));
        list.ban("1.1.1.1".parse().unwrap());
        assert_eq!(list.add(["1.1.1.1:5".parse().unwrap()]), 0);
        assert_eq!(list.next(Duration::ZERO), None);
    }

    #[test]
    fn whoever_failed_comes_back_after_a_while() {
        let list = Candidates::new(false);
        let peer: SocketAddr = "8.8.8.8:1000".parse().unwrap();
        assert_eq!(list.add([peer]), 1);
        assert_eq!(list.next(Duration::ZERO), Some(peer));
        (0..4).for_each(|_| list.retry(peer, false));
        assert_eq!(list.add([peer]), 0);
        assert_eq!(list.add_at([peer], Instant::now() + FORGIVEN + Duration::from_secs(1)), 1);
        assert_eq!(list.next(Duration::ZERO), Some(peer));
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
