//! SHA-1 (FIPS 180-4). O BitTorrent v1 o usa para identificar torrents e conferir cada parte.

pub type Hash = [u8; 20];

pub struct Sha1 {
    state: [u32; 5],
    block: [u8; 64],
    used: usize,
    total: u64,
}

impl Default for Sha1 {
    fn default() -> Self {
        Self::new()
    }
}

impl Sha1 {
    pub fn new() -> Self {
        Self { state: [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0], block: [0; 64], used: 0, total: 0 }
    }

    pub fn update(&mut self, mut data: &[u8]) {
        self.total += data.len() as u64;
        if self.used > 0 {
            let take = data.len().min(64 - self.used);
            self.block[self.used..self.used + take].copy_from_slice(&data[..take]);
            self.used += take;
            data = &data[take..];
            if self.used < 64 {
                return;
            }
            let block = self.block;
            compress(&mut self.state, &block);
            self.used = 0;
        }
        let whole = data.len() / 64 * 64;
        compress(&mut self.state, &data[..whole]);
        let rest = &data[whole..];
        self.block[..rest.len()].copy_from_slice(rest);
        self.used = rest.len();
    }

    pub fn finish(mut self) -> Hash {
        let bits = self.total * 8;
        self.update(&[0x80]);
        while self.used != 56 {
            self.update(&[0]);
        }
        self.update(&bits.to_be_bytes());
        let mut out = [0; 20];
        for (chunk, word) in out.chunks_exact_mut(4).zip(self.state) {
            chunk.copy_from_slice(&word.to_be_bytes());
        }
        out
    }
}

pub fn sha1(data: &[u8]) -> Hash {
    let mut hasher = Sha1::new();
    hasher.update(data);
    hasher.finish()
}

/// `blocks` tem sempre um múltiplo de 64 bytes.
fn compress(state: &mut [u32; 5], blocks: &[u8]) {
    #[cfg(target_arch = "x86_64")]
    if std::is_x86_feature_detected!("sha") && std::is_x86_feature_detected!("sse4.1") && std::is_x86_feature_detected!("ssse3") {
        // SAFETY: as instruções usadas foram detectadas neste processador.
        unsafe { x86::compress(state, blocks) };
        return;
    }
    #[cfg(target_arch = "aarch64")]
    if arm::works() {
        // SAFETY: `works` confirmou a extensão criptográfica neste processador.
        unsafe { arm::compress(state, blocks) };
        return;
    }
    portable(state, blocks);
}

fn portable(state: &mut [u32; 5], blocks: &[u8]) {
    for block in blocks.chunks_exact(64) {
        let mut w = [0u32; 80];
        for (word, bytes) in w.iter_mut().zip(block.chunks_exact(4)) {
            *word = u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
        }
        for i in 16..80 {
            w[i] = (w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]).rotate_left(1);
        }
        let [mut a, mut b, mut c, mut d, mut e] = *state;
        for (i, word) in w.iter().enumerate() {
            let (f, k) = match i {
                0..=19 => ((b & c) | (!b & d), 0x5A827999),
                20..=39 => (b ^ c ^ d, 0x6ED9EBA1),
                40..=59 => ((b & c) | (b & d) | (c & d), 0x8F1BBCDC),
                _ => (b ^ c ^ d, 0xCA62C1D6u32),
            };
            let next = a.rotate_left(5).wrapping_add(f).wrapping_add(e).wrapping_add(k).wrapping_add(*word);
            e = d;
            d = c;
            c = b.rotate_left(30);
            b = a;
            a = next;
        }
        for (old, new) in state.iter_mut().zip([a, b, c, d, e]) {
            *old = old.wrapping_add(new);
        }
    }
}

#[cfg(target_arch = "x86_64")]
mod x86 {
    use std::arch::x86_64::*;

    /// # Safety
    /// O processador precisa ter SHA-NI, SSSE3 e SSE4.1; `blocks` deve ser múltiplo de 64 bytes.
    #[target_feature(enable = "sha,sse2,ssse3,sse4.1")]
    pub unsafe fn compress(state: &mut [u32; 5], blocks: &[u8]) {
        // SAFETY: todas as leituras e escritas ficam dentro de `state` e de cada bloco de 64 bytes.
        unsafe {
            let mask = _mm_set_epi64x(0x0001020304050607, 0x08090a0b0c0d0e0f);
            let mut abcd = _mm_shuffle_epi32(_mm_loadu_si128(state.as_ptr().cast()), 0x1B);
            let mut e = _mm_set_epi32(state[4] as i32, 0, 0, 0);
            for block in blocks.chunks_exact(64) {
                let (abcd_start, e_start) = (abcd, e);
                let mut w = [_mm_setzero_si128(); 4];
                for (i, word) in w.iter_mut().enumerate() {
                    *word = _mm_shuffle_epi8(_mm_loadu_si128(block.as_ptr().add(i * 16).cast()), mask);
                }
                let mut previous = abcd;
                let mut mixed = _mm_add_epi32(e, w[0]);
                abcd = _mm_sha1rnds4_epu32(abcd, mixed, 0);
                for i in 1..20 {
                    if i >= 4 {
                        let next = _mm_sha1msg2_epu32(
                            _mm_xor_si128(_mm_sha1msg1_epu32(w[i % 4], w[(i + 1) % 4]), w[(i + 2) % 4]),
                            w[(i + 3) % 4],
                        );
                        w[i % 4] = next;
                    }
                    mixed = _mm_sha1nexte_epu32(previous, w[i % 4]);
                    previous = abcd;
                    abcd = match i / 5 {
                        0 => _mm_sha1rnds4_epu32(abcd, mixed, 0),
                        1 => _mm_sha1rnds4_epu32(abcd, mixed, 1),
                        2 => _mm_sha1rnds4_epu32(abcd, mixed, 2),
                        _ => _mm_sha1rnds4_epu32(abcd, mixed, 3),
                    };
                }
                e = _mm_sha1nexte_epu32(previous, e_start);
                abcd = _mm_add_epi32(abcd, abcd_start);
            }
            _mm_storeu_si128(state.as_mut_ptr().cast(), _mm_shuffle_epi32(abcd, 0x1B));
            state[4] = _mm_extract_epi32(e, 3) as u32;
        }
    }
}

#[cfg(target_arch = "aarch64")]
mod arm {
    use std::arch::aarch64::*;
    use std::sync::OnceLock;

    /// O processador tem a extensão e dá o mesmo resultado da versão comum. Conferido uma vez por execução.
    pub fn works() -> bool {
        static WORKS: OnceLock<bool> = OnceLock::new();
        *WORKS.get_or_init(|| {
            let data: [u8; 256] = std::array::from_fn(|i| (i * 31 % 251) as u8);
            let (mut fast, mut plain) = ([1, 2, 3, 4, 5], [1, 2, 3, 4, 5]);
            super::portable(&mut plain, &data);
            // SAFETY: a extensão foi detectada antes da chamada, e `data` tem 4 blocos inteiros.
            std::arch::is_aarch64_feature_detected!("sha2") && unsafe { compress(&mut fast, &data); fast == plain }
        })
    }

    /// # Safety
    /// O processador precisa da extensão SHA; `blocks` deve ser múltiplo de 64 bytes.
    #[target_feature(enable = "neon,sha2")]
    pub unsafe fn compress(state: &mut [u32; 5], blocks: &[u8]) {
        // SAFETY: todas as leituras e escritas ficam dentro de `state` e de cada bloco de 64 bytes.
        unsafe {
            let mut abcd = vld1q_u32(state.as_ptr());
            let mut e = state[4];
            for block in blocks.chunks_exact(64) {
                let (abcd_start, e_start) = (abcd, e);
                let mut w = [vdupq_n_u32(0); 4];
                for (i, word) in w.iter_mut().enumerate() {
                    *word = vreinterpretq_u32_u8(vrev32q_u8(vld1q_u8(block.as_ptr().add(i * 16))));
                }
                for i in 0..20 {
                    if i >= 4 {
                        w[i % 4] = vsha1su1q_u32(vsha1su0q_u32(w[i % 4], w[(i + 1) % 4], w[(i + 2) % 4]), w[(i + 3) % 4]);
                    }
                    let k = [0x5A827999u32, 0x6ED9EBA1, 0x8F1BBCDC, 0xCA62C1D6][i / 5];
                    let mixed = vaddq_u32(w[i % 4], vdupq_n_u32(k));
                    let next = vsha1h_u32(vgetq_lane_u32(abcd, 0));
                    abcd = match i / 5 {
                        0 => vsha1cq_u32(abcd, e, mixed),
                        2 => vsha1mq_u32(abcd, e, mixed),
                        _ => vsha1pq_u32(abcd, e, mixed),
                    };
                    e = next;
                }
                abcd = vaddq_u32(abcd, abcd_start);
                e = e.wrapping_add(e_start);
            }
            vst1q_u32(state.as_mut_ptr(), abcd);
            state[4] = e;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::util::hex;

    #[test]
    fn known_vectors() {
        assert_eq!(hex(&sha1(b"")), "da39a3ee5e6b4b0d3255bfef95601890afd80709");
        assert_eq!(hex(&sha1(b"abc")), "a9993e364706816aba3e25717850c26c9cd0d89d");
        assert_eq!(hex(&sha1(&vec![b'a'; 1_000_000])), "34aa973cd4c4daa4f61eeb2bdbad27316534016f");
    }

    #[test]
    fn hardware_and_portable_agree() {
        let data: Vec<u8> = (0..64 * 37).map(|i| (i * 31 % 251) as u8).collect();
        let mut fast = [1, 2, 3, 4, 5];
        let mut plain = fast;
        compress(&mut fast, &data);
        portable(&mut plain, &data);
        assert_eq!(fast, plain);
    }

    #[test]
    fn pieces_of_any_size_give_the_same_result() {
        let data: Vec<u8> = (0..1000).map(|i| i as u8).collect();
        for step in [1, 3, 63, 64, 65, 200] {
            let mut hasher = Sha1::new();
            data.chunks(step).for_each(|part| hasher.update(part));
            assert_eq!(hasher.finish(), sha1(&data));
        }
    }
}
