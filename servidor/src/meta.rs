//! Descrição do torrent ("info"): arquivos, tamanho das partes e o SHA-1 de cada uma.
use crate::bencode;
use crate::picker::BLOCK;
use crate::sha1::{sha1, Hash};

const VIDEO: [&str; 11] = ["mkv", "mp4", "m4v", "mov", "avi", "webm", "ts", "m2ts", "wmv", "mpg", "mpeg"];

#[derive(Debug, Clone)]
pub struct FileEntry {
    pub name: String,
    pub offset: u64,
    pub size: u64,
}

impl FileEntry {
    pub fn extension(&self) -> String {
        self.name.rsplit_once('.').map(|(_, end)| end.to_ascii_lowercase()).unwrap_or_default()
    }

    pub fn is_video(&self) -> bool {
        VIDEO.contains(&self.extension().as_str())
    }

    pub fn mime(&self) -> &'static str {
        match self.extension().as_str() {
            "mkv" => "video/x-matroska",
            "mp4" | "m4v" => "video/mp4",
            "mov" => "video/quicktime",
            "avi" => "video/x-msvideo",
            "webm" => "video/webm",
            "ts" | "m2ts" => "video/mp2t",
            _ => "application/octet-stream",
        }
    }
}

#[derive(Debug)]
pub struct Meta {
    pub piece_len: u32,
    pub hashes: Vec<Hash>,
    pub total: u64,
    pub files: Vec<FileEntry>,
    pub private: bool,
    /// O "info" original, para repassar a quem pedir.
    pub raw: Vec<u8>,
}

impl Meta {
    /// Só aceita os dados se o SHA-1 for o do torrent pedido.
    pub fn verified(raw: Vec<u8>, hash: &Hash) -> Option<Self> {
        if sha1(&raw) != *hash {
            return None;
        }
        Self::parse(raw)
    }

    fn parse(raw: Vec<u8>) -> Option<Self> {
        let info = bencode::parse(&raw)?;
        let piece_len = u32::try_from(info.get_int("piece length")?).ok()?;
        // Menos que um bloco por parte só serviria para encher as listas de partes.
        if !(BLOCK..=64 << 20).contains(&piece_len) {
            return None;
        }
        let name = text(info.get("name.utf-8").or_else(|| info.get("name"))?.bytes()?);
        let mut files = Vec::new();
        let mut total = 0u64;
        if let Some(list) = info.get("files").and_then(|v| v.list()) {
            for entry in list {
                let size = u64::try_from(entry.get_int("length")?).ok()?;
                let path = entry.get("path.utf-8").or_else(|| entry.get("path"))?.list()?;
                let name = path.last().and_then(|part| part.bytes()).map(text).unwrap_or_default();
                files.push(FileEntry { name, offset: total, size });
                total = total.checked_add(size)?;
            }
        } else {
            total = u64::try_from(info.get_int("length")?).ok()?;
            files.push(FileEntry { name, offset: 0, size: total });
        }
        let pieces = info.get_bytes("pieces")?;
        let hashes: Vec<Hash> = pieces.chunks_exact(20).filter_map(|part| part.try_into().ok()).collect();
        if total == 0 || pieces.len() % 20 != 0 || hashes.len() as u64 != total.div_ceil(u64::from(piece_len)) {
            return None;
        }
        let private = info.get_int("private") == Some(1);
        Some(Self { piece_len, hashes, total, files, private, raw })
    }

    pub fn piece_size(&self, piece: u32) -> u32 {
        let start = u64::from(piece) * u64::from(self.piece_len);
        (self.total - start).min(u64::from(self.piece_len)) as u32
    }

    /// O arquivo pedido; sem número válido, o de mesmo nome; por fim, o maior vídeo.
    pub fn choose(&self, index: i64, wanted: &str) -> Option<&FileEntry> {
        let filled = |file: &&FileEntry| file.size > 0;
        let largest = |videos: bool| self.files.iter().filter(filled).filter(|f| !videos || f.is_video()).max_by_key(|f| f.size);
        usize::try_from(index).ok().and_then(|i| self.files.get(i)).filter(filled)
            .or_else(|| self.files.iter().filter(filled).find(|f| !wanted.is_empty() && f.name.eq_ignore_ascii_case(wanted)))
            .or_else(|| largest(true))
            .or_else(|| largest(false))
    }
}

/// Nomes servem só para mostrar e achar a extensão; nunca viram caminho no disco.
fn text(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).chars().filter(|c| !c.is_control()).take(300).collect()
}

#[cfg(test)]
pub mod tests {
    use super::*;

    /// "info" de um torrent com os arquivos dados, todos preenchidos com `content`.
    pub fn build(content: &[u8], piece_len: usize, files: &[(&str, usize)]) -> (Vec<u8>, Hash) {
        let mut raw = b"d5:filesl".to_vec();
        for (name, size) in files {
            raw.extend(format!("d6:lengthi{size}e4:pathl{}:{name}ee", name.len()).bytes());
        }
        raw.extend(format!("e4:name5:teste12:piece lengthi{piece_len}e6:pieces{}:", content.len().div_ceil(piece_len) * 20).bytes());
        content.chunks(piece_len).for_each(|piece| raw.extend(sha1(piece)));
        raw.push(b'e');
        let hash = sha1(&raw);
        (raw, hash)
    }

    #[test]
    fn reads_files_and_chooses_the_video() {
        let content = vec![7; 80_000];
        let (raw, hash) = build(&content, 16384, &[("leia.txt", 16_000), ("a.mp4", 24_000), ("b.mkv", 40_000)]);
        let meta = Meta::verified(raw.clone(), &hash).unwrap();
        assert_eq!((meta.hashes.len(), meta.piece_size(4), meta.files[2].offset), (5, 14_464, 40_000));
        assert_eq!(meta.choose(1, "").unwrap().name, "a.mp4");
        assert_eq!(meta.choose(-1, "A.MP4").unwrap().name, "a.mp4");
        assert_eq!(meta.choose(-1, "").unwrap().name, "b.mkv");
        assert_eq!(meta.choose(99, "").unwrap().mime(), "video/x-matroska");
        assert!(Meta::verified(raw, &[0; 20]).is_none());
    }

    #[test]
    fn refuses_inconsistent_sizes() {
        let (raw, _) = build(&[1; 48_000], 16384, &[("a.mp4", 90_000)]);
        assert!(Meta::parse(raw).is_none());
        let (raw, _) = build(&[1; 3000], 1024, &[("a.mp4", 3000)]);
        assert!(Meta::parse(raw).is_none(), "partes pequenas demais");
        assert!(Meta::parse(b"d12:piece lengthi0e4:name1:a6:lengthi5e6:pieces0:e".to_vec()).is_none());
        assert!(Meta::parse(b"d4:name1:a6:lengthi-5e12:piece lengthi16384e6:pieces0:e".to_vec()).is_none());
    }
}
