//! Lê a resposta do GitHub sobre a última versão publicada. Quem faz o pedido é o sistema, que já tem HTTPS.

pub const HOST: &str = "api.github.com";
pub const PATH: &str = "/repos/JP-Redes/varanda-roku/releases/latest";
pub const AGENT: &str = "varanda-servidor";
pub const CURRENT: &str = env!("CARGO_PKG_VERSION");

#[derive(Debug, Clone, PartialEq)]
pub struct News {
    pub version: String,
    pub notes: String,
}

/// A versão publicada, se for mais nova que `current` e já tiver o arquivo `asset`.
pub fn read(json: &str, current: &str, asset: &str) -> Option<News> {
    let tag = field(json, "tag_name")?;
    let version = tag.trim_start_matches(['v', 'V']).to_string();
    let valid = version.len() <= 15 && version.bytes().all(|b| b.is_ascii_digit() || b == b'.');
    if !valid || rank(&version) <= rank(current) || !json.contains(&format!("/{asset}\"")) {
        return None;
    }
    Some(News { version, notes: readable(&field(json, "body").unwrap_or_default()) })
}

fn rank(version: &str) -> [u32; 3] {
    let mut parts = version.split('.').map(|p| p.parse().unwrap_or(0));
    std::array::from_fn(|_| parts.next().unwrap_or(0))
}

/// Valor de texto da primeira chave com este nome. Dentro de textos as aspas vêm escapadas, então não há confusão com o conteúdo.
fn field(json: &str, key: &str) -> Option<String> {
    let mut rest = json.split_once(&format!("\"{key}\":"))?.1.trim_start().strip_prefix('"')?.chars();
    let mut units: Vec<u16> = Vec::new();
    loop {
        match rest.next()? {
            '"' => return Some(String::from_utf16_lossy(&units)),
            '\\' => match rest.next()? {
                'n' => units.push(10),
                't' => units.push(9),
                'r' | 'b' | 'f' => {}
                'u' => {
                    let code: String = rest.by_ref().take(4).collect();
                    units.push(u16::from_str_radix(&code, 16).ok()?);
                }
                other => units.extend(other.encode_utf16(&mut [0; 2]).iter()),
            },
            other => units.extend(other.encode_utf16(&mut [0; 2]).iter()),
        }
    }
}

/// Markdown simples para texto corrido. O que vem depois de `---` é só para a página do GitHub.
fn readable(body: &str) -> String {
    let mut out: Vec<String> = Vec::new();
    for line in body.lines().map(str::trim).take_while(|l| !l.starts_with("---")).filter(|l| !l.is_empty()) {
        let item = line.strip_prefix("- ").or_else(|| line.strip_prefix("* "));
        let text = item.unwrap_or(line).trim_start_matches('#').trim_start();
        let mut plain = String::new();
        let mut rest = text;
        // Links viram só o texto deles.
        while let Some((before, link)) = rest.split_once('[') {
            plain.push_str(before);
            match link.split_once("](").and_then(|(label, tail)| Some((label, tail.split_once(')')?.1))) {
                Some((label, tail)) => {
                    plain.push_str(label);
                    rest = tail;
                }
                None => {
                    plain.push('[');
                    rest = link;
                }
            }
        }
        plain.push_str(rest);
        let plain: String = plain.replace("**", "").replace("__", "").chars().filter(|c| *c != '`' && !c.is_control() && (*c as u32) < 0x10000).collect();
        out.push(if item.is_some() { format!("•  {plain}") } else { plain });
    }
    out.join("\n").chars().take(700).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    const JSON: &str = r###"{"url":"x","author":{"login":"a"},"tag_name":"v0.9.0","name":"Varanda 0.9","assets":[{"browser_download_url":"https://x/v0.9.0/varanda-servidor.apk"}],"body":"## Novo\r\n- **Um** [link](https://a.b) \"tag_name\": \u00e9 \ud83d\ude00\n\n---\nInstalar"}"###;

    #[test]
    fn announces_only_newer_versions_that_have_the_file() {
        let news = read(JSON, "0.8.0", "varanda-servidor.apk").unwrap();
        assert_eq!(news, News { version: "0.9.0".into(), notes: "Novo\n•  Um link \"tag_name\": é ".into() });
        assert!(read(JSON, "0.9.0", "varanda-servidor.apk").is_none());
        assert!(read(JSON, "0.10.0", "varanda-servidor.apk").is_none());
        assert!(read(JSON, "0.8.0", "varanda-servidor-instalador.exe").is_none());
    }

    #[test]
    fn survives_unexpected_answers() {
        for text in ["", "{}", r#"{"tag_name":"#, r#"{"tag_name":"v9\u12"#, r#"{"tag_name":"9<b>"}/a""#] {
            assert!(read(text, "0.8.0", "a").is_none());
        }
    }
}
