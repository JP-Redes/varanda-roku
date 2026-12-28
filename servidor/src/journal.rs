//! Registros: o que o servidor fez, para achar problemas. Quem escreve aqui nunca inclui nome de vídeo, chave ou endereço de outros participantes.
use crate::update::CURRENT;
use crate::util::lock;
use std::collections::VecDeque;
use std::fmt::Write as _;
use std::fs::{self, OpenOptions};
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

/// Para onde vão os relatórios, quando a pessoa decide enviar.
pub const SUPPORT: &str = "jp.redes@outlook.com.br";
pub const FILE: &str = "registro.txt";
/// Ao passar de `MOST`, ficam as `KEEP` linhas mais novas.
const MOST: usize = 3000;
const KEEP: usize = 2000;
const WIDEST: usize = 300;

static JOURNAL: Mutex<Journal> = Mutex::new(Journal::new());

struct Journal {
    path: Option<PathBuf>,
    system: String,
    lines: VecDeque<String>,
    last: String,
    repeats: u32,
}

impl Journal {
    const fn new() -> Self {
        Self { path: None, system: String::new(), lines: VecDeque::new(), last: String::new(), repeats: 0 }
    }

    fn open(&mut self, dir: &Path, system: &str) {
        let path = dir.join(FILE);
        self.system = system.into();
        if self.path.as_ref() == Some(&path) {
            return;
        }
        let _ = fs::create_dir_all(dir);
        let old = fs::read(&path).map(|bytes| String::from_utf8_lossy(&bytes).into_owned()).unwrap_or_default();
        for line in old.lines().rev().take(KEEP) {
            // Uma queda de energia pode deixar zeros no arquivo, e o Android não aceita texto com eles.
            self.lines.push_front(line.chars().filter(|c| !c.is_control()).collect());
        }
        self.path = Some(path);
    }

    fn note(&mut self, now: &str, text: &str) {
        let text: String = text.chars().map(|c| if c.is_control() { ' ' } else { c }).take(WIDEST).collect();
        if text == self.last {
            self.repeats += 1;
            return;
        }
        self.settle(now);
        self.push(format!("{now} {text}"));
        self.last = text;
    }

    /// Escreve quantas vezes a última linha se repetiu.
    fn settle(&mut self, now: &str) {
        let repeats = std::mem::take(&mut self.repeats);
        if repeats > 0 {
            self.push(format!("{now} A linha anterior se repetiu {repeats} {}.", if repeats == 1 { "vez" } else { "vezes" }));
            self.last.clear();
        }
    }

    fn push(&mut self, line: String) {
        self.lines.push_back(line);
        let Some(path) = &self.path else {
            while self.lines.len() > MOST {
                self.lines.pop_front();
            }
            return;
        };
        if self.lines.len() > MOST {
            self.lines.drain(..self.lines.len() - KEEP);
            let all: String = self.lines.iter().flat_map(|l| [l.as_str(), "\n"]).collect();
            let _ = fs::write(path, all);
        } else if let Ok(mut file) = OpenOptions::new().create(true).append(true).open(path) {
            let _ = writeln!(file, "{}", self.lines[self.lines.len() - 1]);
        }
    }

    fn report(&mut self, now: &str, state: &str) -> String {
        self.settle(now);
        let mut out = format!("Varanda Servidor {CURRENT}\nRelatório de {now}\nSistema: {}\n\n{}\n\nRegistros\n", self.system, state.trim());
        for line in &self.lines {
            let _ = writeln!(out, "{line}");
        }
        out
    }
}

/// Guarda os registros em `dir` e passa a anotar também as falhas internas.
pub fn open(dir: &Path, system: &str) {
    lock(&JOURNAL).open(dir, system);
    let before = std::panic::take_hook();
    std::panic::set_hook(Box::new(move |info| {
        let text = info.payload().downcast_ref::<&str>().map(|s| (*s).to_string()).or_else(|| info.payload().downcast_ref::<String>().cloned()).unwrap_or_default();
        let place = info.location().map(|l| format!("{}:{}", l.file().rsplit(['/', '\\']).next().unwrap_or_default(), l.line())).unwrap_or_default();
        // A falha pode ter sido aqui dentro: esperar a trava prenderia o programa.
        if let Ok(mut journal) = JOURNAL.try_lock() {
            journal.note(&clock(), &format!("Falha interna em {place}: {text}"));
        }
        before(info);
    }));
}

pub fn note(text: impl AsRef<str>) {
    lock(&JOURNAL).note(&clock(), text.as_ref());
}

/// As linhas mais novas, da última para trás.
pub fn recent(count: usize) -> Vec<String> {
    lock(&JOURNAL).lines.iter().rev().take(count).cloned().collect()
}

pub fn last() -> Option<String> {
    lock(&JOURNAL).lines.back().cloned()
}

/// O relatório completo. `state` descreve como o servidor está agora.
pub fn report(state: &str) -> String {
    lock(&JOURNAL).report(&clock(), state)
}

/// Nome para o arquivo do relatório, com a data e a hora.
pub fn report_name() -> String {
    let stamp: String = clock().chars().map(|c| if c.is_ascii_digit() { c } else { '-' }).collect();
    format!("varanda-relatorio-{stamp}.txt")
}

/// Data e hora do aparelho: `2026-12-26 20:07:20`.
fn clock() -> String {
    let [year, month, day, hour, minute, second] = local_time();
    format!("{year:04}-{month:02}-{day:02} {hour:02}:{minute:02}:{second:02}")
}

#[cfg(windows)]
fn local_time() -> [i32; 6] {
    #[link(name = "kernel32")]
    extern "system" {
        #[link_name = "GetLocalTime"]
        fn get_local_time(out: *mut [u16; 8]);
    }
    let mut now = [0u16; 8];
    // SAFETY: SYSTEMTIME são oito números de 16 bits.
    unsafe { get_local_time(&mut now) };
    let [year, month, _, day, hour, minute, second, _] = now.map(i32::from);
    [year, month, day, hour, minute, second]
}

#[cfg(not(windows))]
fn local_time() -> [i32; 6] {
    use std::ffi::{c_int, c_long};
    use std::time::{SystemTime, UNIX_EPOCH};
    /// `struct tm`, com folga para os campos extras de cada sistema.
    #[repr(C)]
    struct Tm {
        fields: [c_int; 9],
        extra: [c_long; 6],
    }
    extern "C" {
        fn localtime_r(time: *const c_long, out: *mut Tm) -> *mut Tm;
    }
    let time = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs()) as c_long;
    let mut out = Tm { fields: [0; 9], extra: [0; 6] };
    // SAFETY: `time_t` é `long` nestes sistemas, e `out` é maior que `struct tm`.
    unsafe { localtime_r(&time, &mut out) };
    let [second, minute, hour, day, month, year, ..] = out.fields;
    [year + 1900, month + 1, day, hour, minute, second]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_lines_between_openings_and_counts_repeats() {
        let dir = std::env::temp_dir().join(format!("varanda-registro-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let mut journal = Journal::new();
        journal.open(&dir, "Teste");
        journal.note("t1", "ligou");
        journal.note("t2", "caiu\nfeio");
        journal.note("t3", "caiu\nfeio");
        journal.note("t4", "voltou");
        let mut again = Journal::new();
        again.open(&dir, "Teste");
        assert_eq!(again.lines, ["t1 ligou", "t2 caiu feio", "t4 A linha anterior se repetiu 1 vez.", "t4 voltou"]);
        let report = again.report("t5", "Desligado");
        assert!(report.contains("Sistema: Teste") && report.contains("Desligado") && report.ends_with("t4 voltou\n"), "{report}");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_damaged_file_does_not_bring_zeros() {
        let dir = std::env::temp_dir().join(format!("varanda-registro-zeros-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        fs::write(dir.join(FILE), "t1 ligou\nt2 \0\0caiu\n").unwrap();
        let mut journal = Journal::new();
        journal.open(&dir, "");
        assert_eq!(journal.lines, ["t1 ligou", "t2 caiu"]);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn without_a_file_the_newest_lines_stay() {
        let mut journal = Journal::new();
        (0..=MOST).for_each(|i| journal.note("t", &format!("linha {i}")));
        assert_eq!((journal.lines.len(), journal.lines.back().map(String::as_str)), (MOST, Some(format!("t linha {MOST}").as_str())));
    }

    #[test]
    fn does_not_grow_forever() {
        let dir = std::env::temp_dir().join(format!("varanda-registro-cheio-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        let mut journal = Journal::new();
        journal.open(&dir, "");
        (0..=MOST).for_each(|i| journal.note("t", &format!("linha {i}")));
        assert_eq!(journal.lines.len(), KEEP);
        let text = fs::read_to_string(dir.join(FILE)).unwrap();
        assert_eq!((text.lines().count(), text.lines().last()), (KEEP, Some(format!("t linha {MOST}").as_str())));
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn clock_is_plausible() {
        let now = clock();
        assert_eq!(now.len(), 19);
        assert!(now.as_str() > "2025" && now.as_str() < "2100", "{now}");
    }
}
