//! Bencode: o formato de dados do BitTorrent. A leitura não copia e tem limites contra entradas maliciosas.

const MAX_DEPTH: u32 = 24;
const MAX_NODES: u32 = 600_000;

#[derive(Debug, PartialEq)]
pub enum Value<'a> {
    Int(i64),
    Bytes(&'a [u8]),
    List(Vec<Value<'a>>),
    Dict(Vec<(&'a [u8], Value<'a>)>),
}

impl<'a> Value<'a> {
    pub fn get(&self, key: &str) -> Option<&Value<'a>> {
        match self {
            Value::Dict(entries) => entries.iter().find(|(name, _)| *name == key.as_bytes()).map(|(_, value)| value),
            _ => None,
        }
    }

    pub fn int(&self) -> Option<i64> {
        match self {
            Value::Int(value) => Some(*value),
            _ => None,
        }
    }

    pub fn bytes(&self) -> Option<&'a [u8]> {
        match self {
            Value::Bytes(value) => Some(value),
            _ => None,
        }
    }

    pub fn list(&self) -> Option<&[Value<'a>]> {
        match self {
            Value::List(value) => Some(value),
            _ => None,
        }
    }

    pub fn get_int(&self, key: &str) -> Option<i64> {
        self.get(key)?.int()
    }

    pub fn get_bytes(&self, key: &str) -> Option<&'a [u8]> {
        self.get(key)?.bytes()
    }
}

/// Lê um valor do começo de `data` e diz quantos bytes ele ocupou.
pub fn parse_prefix(data: &[u8]) -> Option<(Value<'_>, usize)> {
    let mut parser = Parser { data, at: 0, nodes: 0 };
    let value = parser.value(0)?;
    Some((value, parser.at))
}

pub fn parse(data: &[u8]) -> Option<Value<'_>> {
    parse_prefix(data).map(|(value, _)| value)
}

struct Parser<'a> {
    data: &'a [u8],
    at: usize,
    nodes: u32,
}

impl<'a> Parser<'a> {
    fn value(&mut self, depth: u32) -> Option<Value<'a>> {
        self.nodes += 1;
        if depth > MAX_DEPTH || self.nodes > MAX_NODES {
            return None;
        }
        match self.data.get(self.at)? {
            b'i' => {
                self.at += 1;
                self.number(b'e').map(Value::Int)
            }
            b'l' => {
                self.at += 1;
                let mut items = Vec::new();
                while !self.ended()? {
                    items.push(self.value(depth + 1)?);
                }
                Some(Value::List(items))
            }
            b'd' => {
                self.at += 1;
                let mut entries = Vec::new();
                while !self.ended()? {
                    let key = self.string()?;
                    entries.push((key, self.value(depth + 1)?));
                }
                Some(Value::Dict(entries))
            }
            b'0'..=b'9' => self.string().map(Value::Bytes),
            _ => None,
        }
    }

    fn ended(&mut self) -> Option<bool> {
        let end = *self.data.get(self.at)? == b'e';
        self.at += usize::from(end);
        Some(end)
    }

    fn number(&mut self, stop: u8) -> Option<i64> {
        let length = self.data[self.at..].iter().take(21).position(|b| *b == stop)?;
        let text = std::str::from_utf8(&self.data[self.at..self.at + length]).ok()?;
        self.at += length + 1;
        if text.starts_with('+') {
            return None;
        }
        text.parse().ok()
    }

    fn string(&mut self) -> Option<&'a [u8]> {
        let length = usize::try_from(self.number(b':')?).ok()?;
        let end = self.at.checked_add(length)?;
        let bytes = self.data.get(self.at..end)?;
        self.at = end;
        Some(bytes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_nested_values() {
        let (value, used) = parse_prefix(b"d1:ai-3e1:bl2:xyi0eee-resto").unwrap();
        assert_eq!(used, 21);
        assert_eq!(value.get_int("a"), Some(-3));
        assert_eq!(value.get("b").unwrap().list().unwrap()[0], Value::Bytes(b"xy"));
    }

    #[test]
    fn refuses_broken_input() {
        for bad in [&b"i12"[..], b"5:abc", b"d1:a", b"l", b"ie", b"i+1e", b"-1:a", b"99999999999999999999:a", b"di1e1:ae", b""] {
            assert!(parse(bad).is_none(), "{bad:?}");
        }
        assert!(parse(&vec![b'l'; 100_000]).is_none());
    }
}
