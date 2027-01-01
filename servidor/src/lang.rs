//! Os textos dos apps em português, inglês e espanhol. O português é a chave; as traduções ficam em `textos.txt`.
//! Os registros continuam em português: servem para quem dá suporte.
use std::collections::HashMap;
use std::sync::atomic::{AtomicU8, Ordering::Relaxed};
use std::sync::OnceLock;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Lang {
    Portuguese,
    English,
    Spanish,
}

static CURRENT: AtomicU8 = AtomicU8::new(0);

type Table = HashMap<String, [String; 2]>;

/// Uma linha por texto: português¦inglês¦espanhol, com `\n` nas quebras de linha.
fn table() -> &'static Table {
    static TABLE: OnceLock<Table> = OnceLock::new();
    TABLE.get_or_init(|| {
        let line = |line: &str| {
            let mut parts = line.split('¦').map(|part| part.replace("\\n", "\n"));
            Some((parts.next()?, [parts.next()?, parts.next()?]))
        };
        include_str!("textos.txt").lines().filter_map(line).collect()
    })
}

impl Lang {
    /// De uma marca como `pt-BR`, ou do cabeçalho Accept-Language, onde a primeira é a preferida.
    pub fn of(tag: &str) -> Self {
        match tag.trim().get(..2).map(str::to_ascii_lowercase).as_deref() {
            Some("pt") => Self::Portuguese,
            Some("es") => Self::Spanish,
            _ => Self::English,
        }
    }

    pub fn say(self, text: &str) -> &str {
        let at = match self {
            Self::Portuguese => return text,
            Self::English => 0,
            Self::Spanish => 1,
        };
        table().get(text).map_or(text, |found| found[at].as_str())
    }

    /// Troca cada `[[texto]]` da página.
    pub fn page(self, page: &str) -> String {
        let mut out = String::with_capacity(page.len());
        let mut rest = page;
        while let Some((before, inside)) = rest.split_once("[[") {
            let Some((text, after)) = inside.split_once("]]") else { break };
            out += before;
            out += self.say(text);
            rest = after;
        }
        out + rest
    }
}

/// O idioma do aparelho, escolhido quando o programa abre.
pub fn choose(lang: Lang) {
    CURRENT.store(lang as u8, Relaxed);
}

pub fn current() -> Lang {
    [Lang::Portuguese, Lang::English, Lang::Spanish][usize::from(CURRENT.load(Relaxed)) % 3]
}

pub fn txt(text: &'static str) -> &'static str {
    current().say(text)
}

/// O texto traduzido, com os valores no lugar de cada `{}`.
pub fn fill(text: &'static str, values: &[&str]) -> String {
    let mut parts = txt(text).split("{}");
    let mut out = parts.next().unwrap_or_default().to_string();
    for (at, part) in parts.enumerate() {
        out += values.get(at).copied().unwrap_or_default();
        out += part;
    }
    out
}

/// Casas decimais com vírgula ou ponto, conforme o idioma.
pub fn decimal(number: f64) -> String {
    let text = format!("{number:.1}");
    if current() == Lang::English { text } else { text.replace('.', ",") }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;
    use std::fs;
    use std::path::Path;

    /// Os textos entre `open` e aspas que o código mostra.
    fn spoken(source: &str, open: &str, out: &mut BTreeSet<String>) {
        for (at, _) in source.match_indices(open) {
            // Só chamadas inteiras: `txt(`, não `dtxt(`.
            if source[..at].chars().next_back().is_some_and(|c| c.is_alphanumeric() || c == '_') {
                continue;
            }
            let rest = &source[at + open.len()..];
            let end = rest.match_indices('"').map(|(i, _)| i).find(|i| !rest[..*i].ends_with('\\')).unwrap();
            out.insert(rest[..end].replace("\\n", "\n").replace("\\r", "\r").replace("\r\n", "\n"));
        }
    }

    fn sources(dir: &Path, out: &mut BTreeSet<String>) {
        for entry in fs::read_dir(dir).unwrap().flatten() {
            let path = entry.path();
            if path.is_dir() {
                sources(&path, out);
                continue;
            }
            let Ok(text) = fs::read_to_string(&path) else { continue };
            match path.extension().and_then(|e| e.to_str()) {
                Some("rs") if !path.ends_with("lang.rs") => {
                    spoken(&text, "txt(\"", out);
                    spoken(&text, "fill(\"", out);
                }
                Some("java") => spoken(&text, "texto(\"", out),
                Some("html") => out.extend(text.split("[[").skip(1).filter_map(|part| part.split_once("]]")).map(|(text, _)| text.to_string())),
                _ => {}
            }
        }
    }

    #[test]
    fn every_text_has_both_translations() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR"));
        let mut all = BTreeSet::new();
        sources(&root.join("src"), &mut all);
        sources(&root.join("android/app/java"), &mut all);
        all.insert(crate::services::TV_STEP.into());
        for guide in &crate::services::GUIDES {
            all.extend([guide.group, guide.name, guide.price, guide.about, guide.site.0].map(String::from));
            all.extend(guide.steps.iter().map(|s| s.to_string()));
            all.extend(guide.field.iter().flat_map(|(label, example)| [label.to_string(), example.to_string()]));
        }
        all.extend(crate::services::LOGIN.iter().flat_map(|(label, example)| [label.to_string(), example.to_string()]));
        all.extend(crate::services::WAYS.map(String::from));
        assert!(all.len() > 150, "só {} textos encontrados", all.len());
        let missing: Vec<_> = all.iter().filter(|text| !table().contains_key(*text)).collect();
        assert!(missing.is_empty(), "sem tradução: {missing:#?}");
        let left: Vec<_> = table().keys().filter(|text| !all.contains(*text)).collect();
        assert!(left.is_empty(), "sobrando em textos.txt: {left:#?}");
        for (text, translated) in table() {
            for other in translated {
                let edges = |t: &str| (t.starts_with(' '), t.ends_with(' '), t.matches("{}").count(), t.matches('\n').count());
                assert_eq!(edges(text), edges(other), "{text} / {other}");
                // Os textos da página ficam dentro de aspas no JavaScript.
                assert!(!other.is_empty() && !other.contains(['"', '`', '\\']), "{other}");
            }
        }
    }

    #[test]
    fn finds_the_language() {
        assert_eq!(["pt-BR,pt;q=0.9,en;q=0.8", "es-419", "en-US", "fr-FR,pt;q=0.5", ""].map(Lang::of), [Lang::Portuguese, Lang::Spanish, Lang::English, Lang::English, Lang::English]);
        assert_eq!(Lang::Spanish.page("<b>[[Servidor]]</b> [[sem par"), "<b>Servidor</b> [[sem par");
        assert_eq!(Lang::English.page("<b>[[Serviços]]</b>!"), "<b>Services</b>!");
        assert_eq!(fill("Confirme na tela da {}.", &["Sala {}"]), "Confirme na tela da Sala {}.");
    }
}
