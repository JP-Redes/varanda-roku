//! O Windows procura uma DLL primeiro na pasta do programa, e o instalador roda em Downloads. As únicas que podem estar na
//! lista do executável são as que ele sempre pega da pasta do sistema; as outras são abertas por win32.rs.
#![cfg(windows)]
use std::collections::BTreeSet;

/// As de HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\KnownDLLs, as que elas trazem e as do próprio carregador.
const SAFE: [&str; 11] = ["kernel32.dll", "ntdll.dll", "user32.dll", "gdi32.dll", "gdiplus.dll", "ole32.dll", "shell32.dll", "advapi32.dll", "msvcrt.dll", "ws2_32.dll", "bcryptprimitives.dll"];

fn word(file: &[u8], at: usize) -> usize {
    u32::from_le_bytes(file[at..at + 4].try_into().unwrap()) as usize
}

fn half(file: &[u8], at: usize) -> usize {
    u16::from_le_bytes(file[at..at + 2].try_into().unwrap()) as usize
}

/// Nomes na tabela de importação de um executável de 64 bits.
fn imports(file: &[u8]) -> BTreeSet<String> {
    let header = word(file, 0x3c);
    let (sections, options) = (half(file, header + 6), header + 24);
    assert_eq!(half(file, options), 0x20b, "não é de 64 bits");
    let table = options + half(file, header + 20);
    let place = |address: usize| {
        (0..sections).map(|i| table + i * 40).find_map(|s| {
            let (size, start, raw) = (word(file, s + 8).max(word(file, s + 16)), word(file, s + 12), word(file, s + 20));
            (start..start + size).contains(&address).then(|| address - start + raw)
        })
    };
    let mut out = BTreeSet::new();
    let mut at = place(word(file, options + 120)).unwrap();
    while word(file, at + 12) != 0 {
        let name = &file[place(word(file, at + 12)).unwrap()..];
        out.insert(String::from_utf8_lossy(&name[..name.iter().position(|b| *b == 0).unwrap()]).to_ascii_lowercase());
        at += 20;
    }
    out
}

#[test]
fn only_system_libraries_are_loaded_by_name() {
    let list = imports(&std::fs::read(env!("CARGO_BIN_EXE_varanda-servidor")).unwrap());
    assert!(list.contains("kernel32.dll"), "{list:?}");
    // Só a versão final é entregue: sem as otimizações dela sobra uma DLL que ninguém usa. Use `cargo test --release --test dlls`.
    let list: Vec<_> = list.into_iter().filter(|name| !(cfg!(debug_assertions) && name == "userenv.dll")).collect();
    let strange: Vec<_> = list.iter().filter(|name| !SAFE.contains(&name.as_str()) && !name.starts_with("api-ms-win-")).collect();
    assert!(strange.is_empty(), "poderiam vir da pasta do programa: {strange:?}");
}

/// Uma DLL estragada ao lado do programa: se ele a escolhesse em vez da do sistema, nem abriria.
#[test]
fn libraries_beside_the_program_are_ignored() {
    #[link(name = "kernel32")]
    extern "system" {
        fn SetErrorMode(mode: u32) -> u32;
    }
    // SAFETY: chamada sem ponteiros. O programa aberto herda a escolha de não mostrar janelas de erro.
    unsafe { SetErrorMode(0x8003) };
    let dir = std::env::temp_dir().join(format!("varanda-dlls-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let program = dir.join("instalador.exe");
    std::fs::copy(env!("CARGO_BIN_EXE_varanda-servidor"), &program).unwrap();
    let mut chosen = Vec::new();
    for name in ["dwmapi", "winhttp", "cryptbase", "bcrypt", "bcryptprimitives", "gdiplus", "uxtheme", "version", "profapi", "comctl32", "ntmarta", "sspicli"] {
        let fake = dir.join(format!("{name}.dll"));
        std::fs::write(&fake, "nada").unwrap();
        if !std::process::Command::new(&program).arg("--ajuda").output().is_ok_and(|run| run.status.success()) {
            chosen.push(name);
        }
        std::fs::remove_file(fake).unwrap();
    }
    std::fs::remove_dir_all(dir).unwrap();
    assert!(chosen.is_empty(), "vieram da pasta do programa: {chosen:?}");
}
