//! Escolha do que baixar, pensada para assistir: primeiro o que o vídeo está esperando, depois o começo
//! e o fim do arquivo (onde ficam os índices) e, por último, o que vem à frente.
use crate::store::Slots;
use std::collections::{HashMap, HashSet};
use std::ops::Range;
use std::time::{Duration, Instant};

pub const BLOCK: u32 = 16 * 1024;
const HEAD: u64 = 5 << 20;
const TAIL: u64 = 2 << 20;
const RESUME: u64 = 6 << 20;
const URGENT: u64 = 8 << 20;
const BEHIND: u64 = 32 << 20;
const ACTIVE_MEMORY: u64 = 96 << 20;
/// Quantas partes à frente são olhadas em cada escolha. Com partes pequenas, o arquivo teria milhões.
const MAX_LOOK: u32 = 4096;
/// Uma parte começada que ninguém manda por esse tempo pode dar lugar a outra.
const STUCK: Duration = Duration::from_secs(10);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Request {
    pub piece: u32,
    pub begin: u32,
    pub len: u32,
}

#[derive(Clone, Copy)]
struct Block {
    have: bool,
    /// Quem está com o pedido (0 = ninguém).
    holders: [u32; 3],
    /// Pedidos retirados de quem demorava, mas que ainda podem chegar.
    late: [u32; 2],
    asked: Instant,
}

struct Active {
    data: Vec<u8>,
    blocks: Vec<Block>,
    left: u32,
    /// Quem mandou cada bloco.
    from: Vec<u32>,
    /// Parte que já veio errada de vários: agora vem inteira de um só, para saber quem mente.
    only: Option<(u32, Instant)>,
}

/// Quanto tempo uma parte duvidosa espera por esse participante.
const TRUST: Duration = Duration::from_secs(20);

pub enum Received {
    Ignored,
    Stored,
    Complete { data: Vec<u8>, from: Vec<u32> },
}

/// Os números de parte aqui são relativos à primeira parte do arquivo escolhido.
pub struct Picker {
    piece_len: u64,
    /// Tamanho de cada parte; só a última do torrent é menor.
    last_len: u32,
    count: u32,
    lead: u64,
    pub slots: Slots,
    active: HashMap<u32, Active>,
    checking: HashSet<u32>,
    readers: HashMap<u64, (u32, Instant)>,
    warm: Vec<u32>,
    start: u32,
    doubtful: HashSet<u32>,
    /// Com menos vagas que isto não dá para assistir.
    least: u32,
}

impl Picker {
    /// `lead`: bytes da primeira parte que pertencem ao arquivo anterior. `resume`: de onde a pessoa vai assistir (0 a 1).
    pub fn new(piece_len: u32, last_len: u32, count: u32, lead: u64, size: u64, capacity: u32, resume: f64) -> Self {
        let piece_len = u64::from(piece_len);
        let at = |position: u64| ((lead + position.min(size - 1)) / piece_len) as u32;
        let start = at((size as f64 * resume.clamp(0.0, 0.99)) as u64);
        let mut warm: Vec<u32> = (0..=at(HEAD.min(size) - 1)).collect();
        warm.extend(at(size.saturating_sub(TAIL))..count);
        if start > 0 {
            warm.extend(start..=at((start as u64 * piece_len).saturating_sub(lead) + RESUME));
        }
        warm.sort_unstable();
        warm.dedup();
        // Menos que isso não guarda o começo, o fim e uma folga em volta de onde a pessoa está.
        let least = warm.len() as u64 + BEHIND.div_ceil(piece_len).max(2) + 3 * URGENT.div_ceil(piece_len).max(2);
        let capacity = capacity.max(least as u32);
        Self {
            piece_len, last_len, count, lead, slots: Slots::new(count, capacity), active: HashMap::new(), checking: HashSet::new(),
            readers: HashMap::new(), warm, start, doubtful: HashSet::new(), least: least as u32,
        }
    }

    pub fn count(&self) -> u32 {
        self.count
    }

    pub fn piece_size(&self, piece: u32) -> u32 {
        if piece + 1 == self.count { self.last_len } else { self.piece_len as u32 }
    }

    /// Parte e posição dentro dela para um ponto do arquivo.
    pub fn locate(&self, position: u64) -> (u32, u32) {
        let absolute = self.lead + position;
        ((absolute / self.piece_len) as u32, (absolute % self.piece_len) as u32)
    }

    pub fn warm_percent(&self) -> u32 {
        let have = self.warm.iter().filter(|p| self.slots.get(**p).is_some()).count();
        (have * 100 / self.warm.len()) as u32
    }

    pub fn set_reader(&mut self, id: u64, piece: u32) {
        self.readers.insert(id, (piece, Instant::now()));
    }

    pub fn drop_reader(&mut self, id: u64) {
        if let Some((piece, _)) = self.readers.remove(&id) {
            if self.readers.is_empty() {
                self.start = piece;
            }
        }
    }

    fn pieces(&self, bytes: u64) -> u32 {
        bytes.div_ceil(self.piece_len).max(2) as u32
    }

    /// Onde a pessoa está: a leitura mais recente.
    fn playhead(&self) -> u32 {
        self.readers.values().max_by_key(|(_, at)| *at).map_or(self.start, |(piece, _)| *piece)
    }

    /// Posição das três leituras mais recentes. A TV abre algumas ao mesmo tempo, mas só estas importam.
    fn recent_readers(&self) -> Vec<u32> {
        let mut readers: Vec<_> = self.readers.values().collect();
        readers.sort_by_key(|(_, at)| std::cmp::Reverse(*at));
        readers.into_iter().take(3).map(|(piece, _)| *piece).collect()
    }

    fn window(&self) -> Range<u32> {
        let head = self.playhead();
        let reserved = self.warm.len() as u32 + self.pieces(BEHIND);
        let ahead = if self.slots.capacity() >= self.count {
            self.count
        } else {
            self.slots.capacity().saturating_sub(reserved).max(self.pieces(URGENT))
        };
        head..head.saturating_add(ahead).min(self.count)
    }

    /// O que a pessoa está vendo e, depois, o começo e o fim do arquivo.
    fn urgent(&self) -> Vec<u32> {
        let ahead = self.pieces(URGENT);
        let mut out: Vec<u32> = self.recent_readers().into_iter().flat_map(|piece| piece..(piece + ahead).min(self.count)).collect();
        out.extend(&self.warm);
        out
    }

    /// O que vem à frente. O fim da lista são as partes já começadas mais adiante, para não ficarem pela metade.
    fn ahead(&self) -> Vec<u32> {
        let window = self.window();
        let near = window.start..window.end.min(window.start.saturating_add(MAX_LOOK));
        let mut far: Vec<u32> = self.active.keys().copied().filter(|p| (near.end..window.end).contains(p)).collect();
        far.sort_unstable();
        near.chain(far).collect()
    }

    fn missing(&self, piece: u32) -> bool {
        self.slots.get(piece).is_none() && !self.checking.contains(&piece)
    }

    /// Partes que podem dar lugar a uma urgente, da última escolha à primeira: as que ninguém está mandando e,
    /// antes delas, as que não são urgentes, começando pela mais distante.
    fn spare(&self, now: Instant) -> Vec<u32> {
        let readers = self.recent_readers();
        let ahead = self.pieces(URGENT);
        let needed = |piece: u32| self.warm.binary_search(&piece).is_ok() || readers.iter().any(|r| (*r..r.saturating_add(ahead)).contains(&piece));
        let (mut stuck, mut free) = (Vec::new(), Vec::new());
        for (piece, active) in &self.active {
            if !needed(*piece) {
                free.push(*piece);
            } else if active.is_stuck(now) {
                stuck.push(*piece);
            }
        }
        stuck.sort_unstable();
        free.sort_unstable();
        stuck.extend(free);
        stuck
    }

    /// Separa até `limit` blocos para `peer`, entre as partes que ele tem.
    pub fn pick(&mut self, peer: u32, limit: usize, has: impl Fn(u32) -> bool) -> Vec<Request> {
        let mut out = Vec::new();
        let now = Instant::now();
        // As partes em conferência também estão na memória.
        let max_active = ((ACTIVE_MEMORY / self.piece_len).clamp(1, 512) as usize).saturating_sub(self.checking.len());
        self.forget_slow(now);
        // Calculada uma vez por escolha: refazer a conta a cada parte travaria tudo com partes pequenas.
        let mut spare: Option<Vec<u32>> = None;
        // O urgente vem inteiro antes do resto, mesmo que seja preciso repetir um pedido lento com outro participante.
        for urgent in [true, false] {
            let patience = Duration::from_millis(if urgent { 1500 } else { 15000 });
            let pieces = if urgent { self.urgent() } else { self.ahead() };
            for wait in [None, Some(patience)] {
                for piece in pieces.iter().copied() {
                    if out.len() >= limit {
                        return out;
                    }
                    let started = self.active.contains_key(&piece);
                    if (!started && (wait.is_some() || !self.missing(piece))) || !has(piece) {
                        continue;
                    }
                    if !started {
                        while urgent && self.active.len() >= max_active {
                            if spare.is_none() {
                                spare = Some(self.spare(now));
                            }
                            let Some(victim) = spare.as_mut().and_then(Vec::pop) else { break };
                            self.active.remove(&victim);
                        }
                        if self.active.len() >= max_active {
                            continue;
                        }
                        let only = self.doubtful.contains(&piece).then_some((peer, now));
                        self.active.insert(piece, Active::new(self.piece_size(piece), now, only));
                    }
                    let size = self.piece_size(piece);
                    if let Some(active) = self.active.get_mut(&piece).filter(|a| a.only.is_none_or(|(id, _)| id == peer)) {
                        active.take(peer, piece, size, limit, wait, now, &mut out);
                    }
                }
            }
        }
        out
    }

    pub fn received(&mut self, peer: u32, piece: u32, begin: u32, data: &[u8]) -> Received {
        let Some(active) = self.active.get_mut(&piece) else { return Received::Ignored };
        let start = begin as usize;
        // Um bloco menor que o pedido deixaria um buraco na parte.
        let whole = begin.is_multiple_of(BLOCK) && data.len() == active.data.len().saturating_sub(start).min(BLOCK as usize);
        if !whole || data.is_empty() || active.only.is_some_and(|(id, _)| id != peer) {
            return Received::Ignored;
        }
        let Some(target) = active.data.get_mut(start..start + data.len()) else { return Received::Ignored };
        let Some(block) = active.blocks.get_mut((begin / BLOCK) as usize) else { return Received::Ignored };
        // Só vale o que foi pedido a ele: outro qualquer poderia estragar a parte.
        if block.have || !(block.holders.contains(&peer) || block.late.contains(&peer)) {
            return Received::Ignored;
        }
        target.copy_from_slice(data);
        block.have = true;
        active.left -= 1;
        active.from[(begin / BLOCK) as usize] = peer;
        if active.left > 0 {
            return Received::Stored;
        }
        self.checking.insert(piece);
        match self.active.remove(&piece) {
            Some(done) => Received::Complete { data: done.data, from: done.from },
            None => Received::Ignored,
        }
    }

    pub fn release(&mut self, peer: u32, requests: impl IntoIterator<Item = Request>) {
        for request in requests {
            if let Some(block) = self.active.get_mut(&request.piece).and_then(|a| a.blocks.get_mut((request.begin / BLOCK) as usize)) {
                if block.holders.contains(&peer) {
                    block.holders.iter_mut().filter(|h| **h == peer).for_each(|h| *h = 0);
                    block.late = [peer, block.late[0]];
                }
            }
        }
        self.drop_only(|id, _| id == peer);
    }

    /// A parte veio errada, com blocos de mais de um participante.
    pub fn doubt(&mut self, piece: u32) {
        self.doubtful.insert(piece);
    }

    fn forget_slow(&mut self, now: Instant) {
        self.drop_only(|_, since| now.duration_since(since) > TRUST);
    }

    /// Desiste de esperar uma parte duvidosa por um só: ela volta a vir de todos.
    fn drop_only(&mut self, gone: impl Fn(u32, Instant) -> bool) {
        let doubtful = &mut self.doubtful;
        self.active.retain(|piece, active| {
            let leaves = active.only.is_some_and(|(id, since)| gone(id, since));
            if leaves {
                doubtful.remove(piece);
            }
            !leaves
        });
    }

    /// O disco encheu ao gravar em `slot`. Falso se o que sobrou não basta para assistir.
    pub fn disk_full(&mut self, slot: u32) -> bool {
        self.slots.shrink(slot);
        self.slots.capacity() >= self.least
    }

    /// Vaga para uma parte conferida. Sem vaga, a parte é descartada.
    pub fn reserve(&mut self) -> Option<u32> {
        let window = self.window();
        let keep = window.start.saturating_sub(self.pieces(BEHIND) / 2)..window.end;
        let readers = self.recent_readers();
        let urgent = self.pieces(URGENT);
        let warm = &self.warm;
        self.slots.reserve(keep, |p| warm.binary_search(&p).is_ok() || readers.iter().any(|r| (*r..r + urgent).contains(&p)))
    }

    /// Fim da conferência: `slot` é a vaga gravada, ou `None` se a parte não serviu.
    pub fn checked(&mut self, piece: u32, slot: Option<u32>) {
        self.checking.remove(&piece);
        if let Some(slot) = slot {
            self.doubtful.remove(&piece);
            self.slots.fill(slot, piece);
        }
    }
}

impl Active {
    fn new(size: u32, now: Instant, only: Option<(u32, Instant)>) -> Self {
        let count = size.div_ceil(BLOCK);
        Self { data: vec![0; size as usize], blocks: vec![Block { have: false, holders: [0; 3], late: [0; 2], asked: now }; count as usize], left: count, from: vec![0; count as usize], only }
    }

    /// Faltam blocos, e ninguém está para mandar nenhum.
    fn is_stuck(&self, now: Instant) -> bool {
        self.blocks.iter().filter(|b| !b.have).all(|b| b.holders == [0; 3] && now.duration_since(b.asked) > STUCK)
    }

    /// Sem `patience`, só blocos que ninguém pediu; com ela, os pedidos há mais tempo que isso.
    #[allow(clippy::too_many_arguments)]
    fn take(&mut self, peer: u32, piece: u32, size: u32, limit: usize, patience: Option<Duration>, now: Instant, out: &mut Vec<Request>) {
        for (i, block) in self.blocks.iter_mut().enumerate() {
            if out.len() >= limit {
                return;
            }
            let asked = block.holders.iter().any(|h| *h != 0);
            let allowed = match patience {
                None => !asked,
                Some(wait) => asked && !block.holders.contains(&peer) && now.duration_since(block.asked) > wait,
            };
            if block.have || !allowed {
                continue;
            }
            let Some(free) = block.holders.iter_mut().find(|h| **h == 0) else { continue };
            *free = peer;
            block.asked = now;
            let begin = i as u32 * BLOCK;
            out.push(Request { piece, begin, len: BLOCK.min(size - begin) });
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const MB: u64 = 1 << 20;

    fn picker(capacity: u32) -> Picker {
        Picker::new(MB as u32, 100, 1000, 0, 999 * MB + 100, capacity, 0.0)
    }

    fn pieces(requests: &[Request]) -> Vec<u32> {
        let mut out: Vec<u32> = requests.iter().map(|r| r.piece).collect();
        out.dedup();
        out
    }

    #[test]
    fn starts_with_head_and_tail_then_goes_forward() {
        let mut picker = picker(1000);
        let all = picker.pick(1, 64 * 7 + 2, |_| true);
        assert_eq!(pieces(&all), [0, 1, 2, 3, 4, 997, 998, 999, 5]);
        assert_eq!(all.iter().find(|r| r.piece == 999).unwrap().len, 100);
    }

    #[test]
    fn abandoned_pieces_make_room_after_many_seeks() {
        let mut picker = picker(1000);
        for i in 0..100 {
            let at = 900 - i * 8;
            picker.set_reader(1, at);
            assert_eq!(picker.pick(1, 64 * 8, |_| true)[0].piece, at);
            assert!(picker.active.len() <= 192);
        }
    }

    #[test]
    fn reader_comes_first() {
        let mut picker = picker(1000);
        picker.set_reader(1, 500);
        assert_eq!(pieces(&picker.pick(1, 128, |_| true)), [500, 501]);
    }

    #[test]
    fn respects_what_the_peer_has() {
        let mut picker = picker(1000);
        assert_eq!(pieces(&picker.pick(1, 64, |p| p == 3)), [3]);
        assert!(picker.pick(1, 64, |p| p == 3).is_empty());
    }

    #[test]
    fn released_blocks_go_to_another_peer() {
        let mut picker = picker(1000);
        let first = picker.pick(1, 4, |p| p == 0);
        picker.release(1, first.clone());
        assert_eq!(picker.pick(2, 4, |p| p == 0), first);
    }

    #[test]
    fn slow_urgent_blocks_are_repeated_before_less_important_ones() {
        let mut picker = picker(1000);
        let slow = picker.pick(1, 4, |p| p == 0);
        picker.active.get_mut(&0).unwrap().blocks.iter_mut().for_each(|b| b.asked -= Duration::from_secs(2));
        let next = picker.pick(2, 64 * 7 + 1 + 8, |_| true);
        let repeated = next.iter().position(|r| *r == slow[0]).unwrap();
        assert!(next[..repeated].iter().all(|r| r.piece < 5 || r.piece >= 997) && next.iter().any(|r| r.piece == 5));
    }

    #[test]
    fn completes_a_piece_and_ignores_strange_blocks() {
        let mut picker = picker(1000);
        let requests = picker.pick(7, 1, |p| p == 999);
        assert_eq!(requests, [Request { piece: 999, begin: 0, len: 100 }]);
        assert!(matches!(picker.received(7, 999, 90, &[1; 50]), Received::Ignored));
        assert!(matches!(picker.received(7, 3, 0, &[1; 50]), Received::Ignored));
        let Received::Complete { data, from } = picker.received(7, 999, 0, &[5; 100]) else { panic!("devia completar") };
        assert_eq!((data.len(), from), (100, vec![7]));
        assert!(picker.pick(7, 1, |p| p == 999).is_empty());
        picker.checked(999, None);
        assert_eq!(picker.pick(7, 1, |p| p == 999).len(), 1);
    }

    #[test]
    fn short_or_empty_blocks_do_not_count() {
        let mut picker = picker(1000);
        let all = picker.pick(1, 64, |p| p == 0);
        for request in &all[..63] {
            assert!(matches!(picker.received(1, 0, request.begin, &[1; BLOCK as usize]), Received::Stored));
        }
        for bad in [0, 1, BLOCK as usize - 1] {
            assert!(matches!(picker.received(2, 0, all[63].begin, &vec![0; bad]), Received::Ignored), "{bad}");
        }
        assert!(matches!(picker.received(2, 0, all[63].begin + 1, &[0; BLOCK as usize - 1]), Received::Ignored));
        assert!(matches!(picker.received(1, 0, all[63].begin, &[1; BLOCK as usize]), Received::Complete { .. }));
    }

    #[test]
    fn only_counts_what_was_asked() {
        let mut picker = picker(1000);
        let asked = picker.pick(1, 64, |p| p == 0);
        assert!(matches!(picker.received(2, 0, 0, &[9; BLOCK as usize]), Received::Ignored), "ninguém pediu a ele");
        // Um pedido retirado por demora ainda serve se chegar.
        picker.release(1, [asked[0]]);
        assert!(matches!(picker.received(1, 0, 0, &[1; BLOCK as usize]), Received::Stored));
    }

    #[test]
    fn memory_stays_within_the_limit_with_big_pieces() {
        for size in [16, 32, 64] {
            let mut picker = Picker::new((size * MB) as u32, 100, 100, 0, 99 * size * MB + 100, 100, 0.0);
            for peer in 1..40 {
                picker.pick(peer, 5000, |_| true);
            }
            let used: usize = picker.active.values().map(|a| a.data.len()).sum();
            assert!(used > 0 && used as u64 <= ACTIVE_MEMORY, "{size} MB por parte: {used}");
        }
    }

    #[test]
    fn a_piece_nobody_sends_makes_room() {
        let mut picker = Picker::new(64 * MB as u32, 100, 100, 0, 99 * 64 * MB + 100, 100, 0.0);
        let asked = picker.pick(1, 4, |p| p == 0);
        assert!(picker.pick(2, 4, |p| p == 99).is_empty());
        picker.release(1, asked);
        picker.active.get_mut(&0).unwrap().blocks.iter_mut().for_each(|b| b.asked -= STUCK + Duration::from_secs(1));
        assert_eq!(pieces(&picker.pick(2, 4, |p| p == 99)), [99]);
    }

    #[test]
    fn many_tiny_pieces_do_not_stall_the_choice() {
        let count = 3_000_000;
        let mut picker = Picker::new(BLOCK, 100, count, 0, u64::from(count - 1) * u64::from(BLOCK) + 100, count, 0.0);
        for (reader, at) in [1_000_000, 1_500_000, 2_000_000].into_iter().enumerate() {
            picker.set_reader(reader as u64, at);
        }
        let start = Instant::now();
        for peer in 1..=100 {
            picker.pick(peer, 500, |p| p % 7 != peer % 7);
        }
        assert!(start.elapsed() < Duration::from_secs(5), "{:?}", start.elapsed());
    }

    #[test]
    fn a_doubtful_piece_comes_from_a_single_peer() {
        let mut picker = picker(1000);
        picker.doubt(0);
        assert_eq!(picker.pick(1, 4, |p| p == 0).len(), 4);
        assert!(picker.pick(2, 4, |p| p == 0).is_empty());
        assert!(matches!(picker.received(2, 0, 0, &[1; BLOCK as usize]), Received::Ignored));
        // Se ele sai, os outros assumem.
        picker.release(1, []);
        assert_eq!(picker.pick(2, 4, |p| p == 0)[0].begin, 0);
        assert_eq!(picker.pick(3, 4, |p| p == 0).len(), 4);
        // Se ele demora, também.
        picker.doubt(3);
        picker.pick(1, 4, |p| p == 3);
        picker.forget_slow(Instant::now() + TRUST + Duration::from_secs(1));
        assert_eq!(picker.pick(2, 4, |p| p == 3).len(), 4);
    }

    #[test]
    fn pieces_being_checked_count_as_memory() {
        let mut picker = Picker::new(64 * MB as u32, 100, 100, 0, 99 * 64 * MB + 100, 100, 0.0);
        for piece in 0..4 {
            picker.checking.insert(piece);
        }
        assert!(picker.pick(1, 100, |_| true).is_empty());
    }

    #[test]
    fn a_full_disk_only_stops_the_video_when_too_little_is_left() {
        let mut picker = picker(1000);
        let failed = picker.reserve().unwrap();
        assert!(!picker.disk_full(failed));
        let mut picker = super::tests::picker(1000);
        for piece in 0..picker.least {
            let slot = picker.reserve().unwrap();
            picker.checked(piece, Some(slot));
        }
        let failed = picker.reserve().unwrap();
        assert!(picker.disk_full(failed) && picker.slots.capacity() == picker.least);
        picker.set_reader(1, picker.least);
        assert!(picker.reserve().is_some(), "reaproveita a vaga do que já foi visto");
    }

    #[test]
    fn small_cache_limits_the_window() {
        let mut picker = picker(100);
        picker.set_reader(1, 300);
        let ahead = picker.window();
        assert!(ahead.start == 300 && ahead.end <= 365, "{ahead:?}");
    }

    #[test]
    fn resume_point_is_warm() {
        let picker = Picker::new(MB as u32, 100, 1000, 0, 999 * MB + 100, 1000, 0.5);
        assert!(picker.warm.contains(&500) && picker.warm.contains(&505));
    }
}
