//! Programa para computador. No Windows abre uma janela própria; nos demais, liga o servidor e abre o painel no navegador.
#![cfg_attr(windows, windows_subsystem = "windows")]

#[cfg(windows)]
mod desktop;

use std::path::{Path, PathBuf};
use std::process::ExitCode;
use std::sync::Arc;
use varanda_servidor::journal;
use varanda_servidor::lang::{self, fill, txt, Lang};
use varanda_servidor::server::{Options, Server, PORT};
use varanda_servidor::session::Config;
use varanda_servidor::util::save_private;

fn help() -> &'static str {
    txt("Servidor de torrents do Varanda

  --porta N        porta na rede de casa (padrão 11480)
  --espaco N       espaço em disco para o vídeo, em GB (padrão 8)
  --envio N        limite de envio quando compartilhar está ligado, em KB/s (padrão 500)
  --sem-painel     só o servidor, sem janela e sem navegador

No Windows:
  --sem-instalar   abre o servidor sem mostrar a instalação
  --instalar       instala sem perguntar
  --desinstalar    remove o programa e os dados (com --silencioso, sem perguntar)")
}

#[derive(Clone, Copy, PartialEq)]
enum Mode {
    Window,
    Portable,
    Console,
    Install,
    Uninstall,
}

fn main() -> ExitCode {
    #[cfg(windows)]
    desktop::win32::only_system_libraries();
    lang::choose(language());
    let mut port = PORT;
    let mut space = 8;
    let mut upload = 500;
    let mut mode = Mode::Window;
    let mut quiet = false;
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        let mut number = || args.next().and_then(|v| v.parse::<u64>().ok());
        let mut choose = |choice| {
            mode = choice;
            Some(())
        };
        let valid = match arg.as_str() {
            "--porta" => number().and_then(|n| u16::try_from(n).ok()).map(|n| port = n),
            "--espaco" => number().filter(|n| (1..=1000).contains(n)).map(|n| space = n),
            "--envio" => number().filter(|n| *n < 1_000_000).map(|n| upload = n),
            "--sem-painel" => choose(Mode::Console),
            "--sem-instalar" => choose(Mode::Portable),
            "--instalar" => choose(Mode::Install),
            "--desinstalar" => choose(Mode::Uninstall),
            "--silencioso" => {
                quiet = true;
                Some(())
            },
            _ => None,
        };
        if valid.is_none() {
            attach_console();
            println!("{}", help());
            return if arg == "--ajuda" { ExitCode::SUCCESS } else { ExitCode::FAILURE };
        }
    }
    let Some(data) = base_dir() else {
        attach_console();
        eprintln!("{}", txt("Não achei a pasta dos seus dados. Defina a variável HOME e tente de novo."));
        return ExitCode::FAILURE;
    };
    let base = data.clone();
    let start = move || {
        let name = std::env::var("COMPUTERNAME").or_else(|_| std::env::var("HOSTNAME")).unwrap_or_else(|_| txt("Computador").into());
        let session = Config { cache_dir: base.join("cache"), cache_bytes: space << 30, upload_rate: upload * 1024, sharing: Default::default(), public_network: true, allow_local: false };
        Server::start(Options { port, data_dir: base.clone(), name, session })
    };
    if mode == Mode::Console {
        attach_console();
        journal::open(&data, &system());
        return console(start(), false);
    }
    windowed(port, &data, mode, quiet, start)
}

#[cfg(windows)]
fn windowed(port: u16, data: &Path, mode: Mode, quiet: bool, start: impl Fn() -> std::io::Result<Arc<Server>> + Send + Sync + 'static) -> ExitCode {
    use desktop::setup;
    let result = match mode {
        Mode::Install => setup::install(false),
        Mode::Uninstall => {
            if !quiet && !desktop::ask(txt("Remover o Varanda Servidor deste computador? As TVs conectadas também serão esquecidas.")) {
                return ExitCode::SUCCESS;
            }
            setup::uninstall(data).inspect(|()| {
                if !quiet {
                    desktop::tell(txt("O Varanda Servidor foi removido."));
                }
            })
        }
        _ => {
            let setup = mode == Mode::Window && !setup::is_installed_copy();
            desktop::run(desktop::Launch { port, data: data.into(), setup, start: Arc::new(start) });
            Ok(())
        }
    };
    if let Err(problem) = result {
        if !quiet {
            desktop::tell(&fill("Não foi possível terminar: {}", &[&problem.to_string()]));
        }
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}

#[cfg(not(windows))]
fn windowed(_port: u16, data: &Path, _mode: Mode, _quiet: bool, start: impl Fn() -> std::io::Result<Arc<Server>>) -> ExitCode {
    journal::open(data, &system());
    console(start(), true)
}

/// Sem janela própria, o Windows não liga o programa ao terminal de onde ele foi chamado.
fn attach_console() {
    #[cfg(windows)]
    // SAFETY: chamada sem ponteiros; sem terminal, só devolve erro.
    unsafe {
        desktop::win32::AttachConsole(u32::MAX);
    }
}

fn console(started: std::io::Result<Arc<Server>>, browser: bool) -> ExitCode {
    let server = match started {
        Ok(server) => server,
        Err(problem) => {
            eprintln!("{}", fill("O servidor não ligou: {}\nSe ele já estiver aberto em outra janela, use aquela.", &[&problem.to_string()]));
            return ExitCode::FAILURE;
        }
    };
    println!("{}", txt("Servidor do Varanda ligado."));
    match server.address() {
        Some(address) => println!("{}", fill("Na rede de casa: {}", &[&address])),
        None => println!("{}", txt("Este computador está sem rede.")),
    }
    println!("{}", fill("Painel: {}\nPara desligar, use o painel ou feche o programa.", &[&server.panel()]));
    if browser {
        if !open_browser(&server.panel()) {
            println!("{}", txt("Abra o painel pelo endereço acima."));
        }
    }
    server.wait();
    ExitCode::SUCCESS
}

/// Abre o painel no navegador. Os argumentos de um programa são vistos por todos os usuários do computador, e o endereço
/// traz a chave do painel: o navegador recebe um arquivo que só o dono lê e que leva até lá.
fn open_browser(panel: &str) -> bool {
    // Fora das pastas ocultas: navegadores instalados por Snap não as enxergam.
    let Some(home) = std::env::var_os("HOME").map(PathBuf::from).filter(|p| p.is_absolute()) else { return false };
    let page = home.join("varanda-painel.html");
    if save_private(&page, &format!("<!DOCTYPE html><meta charset=\"utf-8\"><title>Varanda Servidor</title><meta http-equiv=\"refresh\" content=\"0;url={panel}\">")).is_err() {
        return false;
    }
    let command = if cfg!(target_os = "macos") { "open" } else { "xdg-open" };
    let opened = std::process::Command::new(command).arg(&page).spawn().is_ok();
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_secs(if opened { 30 } else { 0 }));
        let _ = std::fs::remove_file(page);
    });
    opened
}

/// O idioma do sistema.
fn language() -> Lang {
    #[cfg(windows)]
    // SAFETY: chamada sem argumentos. Os dez bits de baixo são o idioma, sem a região.
    let lang = match unsafe { desktop::win32::GetUserDefaultUILanguage() } & 0x3FF {
        0x16 => Lang::Portuguese,
        0x0A => Lang::Spanish,
        _ => Lang::English,
    };
    #[cfg(not(windows))]
    let lang = Lang::of(&["LC_ALL", "LC_MESSAGES", "LANG"].iter().find_map(|name| std::env::var(name).ok().filter(|v| !v.is_empty())).unwrap_or_default());
    // Para testar os outros idiomas no mesmo computador.
    std::env::var("VARANDA_IDIOMA").map_or(lang, |tag| Lang::of(&tag))
}

/// Descrição do sistema para o relatório.
pub fn system() -> String {
    #[cfg(windows)]
    let name = format!("Windows, compilação {}", desktop::setup::build().unwrap_or_else(|| "desconhecida".into()));
    #[cfg(not(windows))]
    let name = std::env::consts::OS;
    format!("{name}, {}", std::env::consts::ARCH)
}

/// Onde ficam as TVs conectadas e o vídeo. Sem uma pasta da própria pessoa não há lugar seguro: na temporária,
/// outro usuário do computador poderia preparar os arquivos antes.
fn base_dir() -> Option<PathBuf> {
    base_from(|name| std::env::var_os(name))
}

fn base_from(var: impl Fn(&str) -> Option<std::ffi::OsString>) -> Option<PathBuf> {
    let folder = |name: &str| var(name).map(PathBuf::from).filter(|p| p.is_absolute());
    let root = folder("LOCALAPPDATA").or_else(|| folder("XDG_DATA_HOME")).or_else(|| folder("HOME").map(|home| home.join(".local/share")))?;
    Some(root.join("Varanda Servidor"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn never_uses_a_shared_folder() {
        let root = if cfg!(windows) { "C:\\pessoa" } else { "/pessoa" };
        assert_eq!(base_from(|_| None), None);
        assert_eq!(base_from(|name| (name == "HOME").then(|| "".into())), None);
        assert_eq!(base_from(|name| (name == "XDG_DATA_HOME").then(|| "relativa".into())), None);
        assert_eq!(base_from(|name| (name == "HOME").then(|| root.into())), Some(PathBuf::from(root).join(".local/share").join("Varanda Servidor")));
    }
}
