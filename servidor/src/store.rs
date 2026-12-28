//! Cache em disco. O arquivo é dividido em vagas do tamanho de uma parte; cada parte baixada ocupa uma vaga.
//! As vagas são usadas em ordem, então o arquivo cresce sem buracos, mesmo começando pelo fim do vídeo.
use std::fs::File;
use std::io;
use std::path::Path;

pub struct Disk {
    file: File,
    piece_len: u64,
}

impl Disk {
    pub fn create(path: &Path, piece_len: u32) -> io::Result<Self> {
        let file = File::options().read(true).write(true).create(true).truncate(true).open(path)?;
        Ok(Self { file, piece_len: u64::from(piece_len) })
    }

    pub fn write(&self, slot: u32, data: &[u8]) -> io::Result<()> {
        let mut at = u64::from(slot) * self.piece_len;
        let mut rest = data;
        while !rest.is_empty() {
            let count = write_at(&self.file, rest, at)?;
            if count == 0 {
                return Err(io::ErrorKind::WriteZero.into());
            }
            rest = &rest[count..];
            at += count as u64;
        }
        Ok(())
    }

    pub fn read(&self, slot: u32, offset: u32, out: &mut [u8]) -> io::Result<()> {
        let mut at = u64::from(slot) * self.piece_len + u64::from(offset);
        let mut done = 0;
        while done < out.len() {
            let count = read_at(&self.file, &mut out[done..], at)?;
            if count == 0 {
                return Err(io::ErrorKind::UnexpectedEof.into());
            }
            done += count;
            at += count as u64;
        }
        Ok(())
    }
}

#[cfg(windows)]
fn read_at(file: &File, out: &mut [u8], at: u64) -> io::Result<usize> {
    std::os::windows::fs::FileExt::seek_read(file, out, at)
}

#[cfg(windows)]
fn write_at(file: &File, data: &[u8], at: u64) -> io::Result<usize> {
    std::os::windows::fs::FileExt::seek_write(file, data, at)
}

#[cfg(unix)]
fn read_at(file: &File, out: &mut [u8], at: u64) -> io::Result<usize> {
    std::os::unix::fs::FileExt::read_at(file, out, at)
}

#[cfg(unix)]
fn write_at(file: &File, data: &[u8], at: u64) -> io::Result<usize> {
    std::os::unix::fs::FileExt::write_at(file, data, at)
}

/// Qual parte está em qual vaga.
pub struct Slots {
    slot_of: Vec<Option<u32>>,
    owner: Vec<Option<u32>>,
    free: Vec<u32>,
    /// Vagas que o disco não comporta.
    lost: u32,
}

impl Slots {
    pub fn new(pieces: u32, capacity: u32) -> Self {
        let capacity = capacity.min(pieces);
        Self { slot_of: vec![None; pieces as usize], owner: vec![None; capacity as usize], free: (0..capacity).rev().collect(), lost: 0 }
    }

    pub fn capacity(&self) -> u32 {
        self.owner.len() as u32 - self.lost
    }

    pub fn get(&self, piece: u32) -> Option<u32> {
        *self.slot_of.get(piece as usize)?
    }

    /// Reserva uma vaga. Sem vaga livre, tira a parte já assistida mais antiga ou, se não houver, a mais distante à frente.
    /// `keep` é o intervalo que não pode sair; `pinned` são partes sempre guardadas.
    pub fn reserve(&mut self, keep: std::ops::Range<u32>, pinned: impl Fn(u32) -> bool) -> Option<u32> {
        if let Some(slot) = self.free.pop() {
            return Some(slot);
        }
        let old = || self.owner.iter().flatten().copied().filter(|p| !pinned(*p));
        let victim = old().filter(|p| *p < keep.start).min().or_else(|| old().filter(|p| *p >= keep.end).max())?;
        let slot = self.slot_of[victim as usize].take()?;
        self.owner[slot as usize] = None;
        Some(slot)
    }

    pub fn fill(&mut self, slot: u32, piece: u32) {
        self.owner[slot as usize] = Some(piece);
        self.slot_of[piece as usize] = Some(slot);
    }

    /// O disco encheu ao gravar em `slot`: fica só com as vagas que já existem no arquivo.
    pub fn shrink(&mut self, _slot: u32) {
        self.lost += self.free.len() as u32 + 1;
        self.free.clear();
    }

    pub fn give_back(&mut self, slot: u32) {
        self.free.push(slot);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn evicts_watched_pieces_first_then_the_farthest() {
        let mut slots = Slots::new(100, 4);
        for piece in [0, 1, 5, 50] {
            let slot = slots.reserve(0..10, |_| false).unwrap();
            slots.fill(slot, piece);
        }
        let slot = slots.reserve(5..15, |p| p == 0).unwrap();
        assert_eq!((slots.get(1), slots.get(0).is_some()), (None, true));
        slots.fill(slot, 6);
        let slot = slots.reserve(5..15, |p| p == 0).unwrap();
        assert_eq!(slots.get(50), None);
        slots.fill(slot, 7);
        assert_eq!(slots.reserve(5..15, |p| p == 0), None);
    }

    #[test]
    fn a_full_disk_reuses_what_it_has() {
        let mut slots = Slots::new(100, 10);
        for piece in 0..3 {
            let slot = slots.reserve(0..10, |_| false).unwrap();
            slots.fill(slot, piece);
        }
        let failed = slots.reserve(0..10, |_| false).unwrap();
        slots.shrink(failed);
        assert_eq!((slots.capacity(), slots.reserve(0..10, |_| false)), (3, None));
        let slot = slots.reserve(2..12, |_| false).unwrap();
        assert!(slot != failed && slots.get(0).is_none());
    }

    #[test]
    fn reads_back_what_was_written() {
        let path = std::env::temp_dir().join(format!("varanda-disco-{}", std::process::id()));
        let disk = Disk::create(&path, 1000).unwrap();
        disk.write(0, &[1; 1000]).unwrap();
        disk.write(1, &[2; 700]).unwrap();
        let mut out = [0; 3];
        disk.read(1, 697, &mut out).unwrap();
        assert_eq!(out, [2; 3]);
        assert!(disk.read(1, 698, &mut out).is_err());
        drop(disk);
        std::fs::remove_file(path).unwrap();
    }
}
