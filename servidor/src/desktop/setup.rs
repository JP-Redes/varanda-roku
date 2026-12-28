//! Instalação só para esta pessoa, sem senha de administrador. O próprio programa é o instalador.
use super::win32::*;
use super::{class_name, QUIT};
use std::ffi::c_void;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::ptr::{null, null_mut};
use std::thread;
use std::time::{Duration, Instant};
use varanda_servidor::lang::txt;
use varanda_servidor::server::PORT;
use varanda_servidor::update::CURRENT;

pub const NAME: &str = "Varanda Servidor";
const KEY: &str = r"Software\Microsoft\Windows\CurrentVersion\Uninstall\Varanda Servidor";
const HKCU: isize = 0x8000_0001_u32 as i32 as isize;
const HKLM: isize = 0x8000_0002_u32 as i32 as isize;
pub const DOWNLOADS: GUID = GUID(0x374D_E290, 0x123F, 0x4565, [0x91, 0x64, 0x39, 0xC4, 0x92, 0x5E, 0x46, 0x7B]);
const DESKTOP: GUID = GUID(0xB4BF_CC3A, 0xDB2C, 0x424C, [0xB0, 0x29, 0x7F, 0xE9, 0x9A, 0x87, 0xC6, 0x41]);
const PROGRAMS: GUID = GUID(0xA77F_5D77, 0x2E2B, 0x44C3, [0xA6, 0xA2, 0xAB, 0xA6, 0x01, 0x05, 0x4A, 0x51]);

pub fn folder() -> Option<PathBuf> {
    std::env::var_os("LOCALAPPDATA").map(|root| PathBuf::from(root).join("Programs").join(NAME))
}

pub fn program() -> Option<PathBuf> {
    folder().map(|f| f.join("varanda-servidor.exe"))
}

/// Este processo é a cópia instalada?
pub fn is_installed_copy() -> bool {
    let (Some(target), Ok(own)) = (program(), std::env::current_exe()) else { return false };
    matches!((target.canonicalize(), own.canonicalize()), (Ok(a), Ok(b)) if a == b)
}

/// Versão já instalada, se houver.
pub fn installed() -> Option<String> {
    read(HKCU, KEY, "DisplayVersion").filter(|_| program().is_some_and(|p| p.exists()))
}

/// Número da compilação do Windows, que diz mais que o nome dele.
pub fn build() -> Option<String> {
    read(HKLM, r"SOFTWARE\Microsoft\Windows NT\CurrentVersion", "CurrentBuildNumber")
}

fn read(root: isize, key: &str, name: &str) -> Option<String> {
    let mut text = [0u16; 32];
    let mut size = size_of_val(&text) as u32;
    // SAFETY: `size` informa o tamanho de `text` em bytes.
    let status = unsafe { RegGetValueW(root, wide(key).as_ptr(), wide(name).as_ptr(), 2, null_mut(), text.as_mut_ptr().cast(), &mut size) };
    (status == 0).then(|| String::from_utf16_lossy(&text).trim_end_matches('\0').to_string())
}

pub fn install(on_desktop: bool) -> io::Result<()> {
    let missing = || io::Error::other(txt("pasta do usuário não encontrada"));
    let (folder, program) = (folder().ok_or_else(missing)?, program().ok_or_else(missing)?);
    fs::create_dir_all(&folder)?;
    close_running();
    let own = std::env::current_exe()?;
    // Um programa aberto não pode ser sobrescrito, mas pode mudar de nome.
    let old = folder.join("anterior.exe");
    let _ = fs::remove_file(&old);
    if program.exists() {
        fs::rename(&program, &old)?;
    }
    if let Err(problem) = fs::copy(&own, &program) {
        let _ = fs::remove_file(&program);
        let _ = fs::rename(&old, &program);
        return Err(problem);
    }
    let _ = fs::remove_file(&old);
    let menu = known(&PROGRAMS).ok_or_else(missing)?;
    shortcut(&menu.join(format!("{NAME}.lnk")), &program)?;
    if on_desktop {
        if let Some(desktop) = known(&DESKTOP) {
            shortcut(&desktop.join(format!("{NAME}.lnk")), &program)?;
        }
    }
    let path = program.display();
    let texts = [
        ("DisplayName", NAME.to_string()),
        ("DisplayVersion", CURRENT.into()),
        ("Publisher", "JP-Redes".into()),
        ("DisplayIcon", path.to_string()),
        ("InstallLocation", folder.display().to_string()),
        ("URLInfoAbout", "https://github.com/JP-Redes/varanda-roku".into()),
        ("UninstallString", format!("\"{path}\" --desinstalar")),
        ("QuietUninstallString", format!("\"{path}\" --desinstalar --silencioso")),
    ];
    for (name, value) in texts {
        let value = wide(value);
        register(name, 1, value.as_ptr().cast(), value.len() * 2)?;
    }
    let size = (fs::metadata(&program)?.len() / 1024) as u32;
    for (name, value) in [("NoModify", 1u32), ("NoRepair", 1), ("EstimatedSize", size)] {
        register(name, 4, (&raw const value).cast(), 4)?;
    }
    Ok(())
}

/// Remove o programa, os atalhos e os dados. Só apaga arquivos com os nomes que o programa cria.
pub fn uninstall(data: &Path) -> io::Result<()> {
    close_running();
    for place in [&PROGRAMS, &DESKTOP] {
        if let Some(place) = known(place) {
            let _ = fs::remove_file(place.join(format!("{NAME}.lnk")));
        }
    }
    for name in ["pareados.txt", "pareados.novo", "compartilhar.txt", "atualizacao.txt", "animacoes.txt", varanda_servidor::journal::FILE] {
        let _ = fs::remove_file(data.join(name));
    }
    // Se o programa fechou de repente, o último vídeo ainda está lá.
    varanda_servidor::server::clear_leftovers(&data.join("cache"));
    let _ = fs::remove_dir(data.join("cache"));
    let _ = fs::remove_dir(data);
    if let (Some(folder), Some(program)) = (folder(), program()) {
        if program.exists() {
            // Aberto, o arquivo não pode ser apagado; vai para a pasta temporária, que o Windows limpa.
            let away = std::env::temp_dir().join(format!("varanda-removido-{}.exe", std::process::id()));
            fs::remove_file(&program).or_else(|_| fs::rename(&program, away))?;
        }
        let _ = fs::remove_file(folder.join("anterior.exe"));
        let _ = fs::remove_dir(folder);
    }
    // SAFETY: texto terminado em zero.
    unsafe { RegDeleteTreeW(HKCU, wide(KEY).as_ptr()) };
    Ok(())
}

/// Pede para a janela aberta desligar e sair, e espera.
fn close_running() {
    let class = wide(class_name(PORT));
    let until = Instant::now() + Duration::from_secs(6);
    // SAFETY: `class` vive durante todo o laço.
    unsafe {
        let window = FindWindowW(class.as_ptr(), null());
        if window.is_null() {
            return;
        }
        PostMessageW(window, QUIT, 0, 0);
        while !FindWindowW(class.as_ptr(), null()).is_null() && Instant::now() < until {
            thread::sleep(Duration::from_millis(50));
        }
    }
    thread::sleep(Duration::from_millis(300));
}

fn register(name: &str, kind: u32, data: *const c_void, size: usize) -> io::Result<()> {
    // SAFETY: quem chama passa `size` bytes válidos em `data`.
    match unsafe { RegSetKeyValueW(HKCU, wide(KEY).as_ptr(), wide(name).as_ptr(), kind, data, size as u32) } {
        0 => Ok(()),
        code => Err(io::Error::from_raw_os_error(code)),
    }
}

pub fn known(id: &GUID) -> Option<PathBuf> {
    use std::os::windows::ffi::OsStringExt;
    let mut text = null_mut();
    // SAFETY: em caso de sucesso, `text` aponta para um texto terminado em zero, liberado aqui.
    unsafe {
        let found = SHGetKnownFolderPath(id, 0, null_mut(), &mut text) == 0;
        let path = found.then(|| {
            let count = (0..).take_while(|i| *text.add(*i) != 0).count();
            PathBuf::from(std::ffi::OsString::from_wide(std::slice::from_raw_parts(text, count)))
        });
        CoTaskMemFree(text.cast());
        path
    }
}

/// Cria um atalho pelo objeto `ShellLink` do Windows.
fn shortcut(at: &Path, target: &Path) -> io::Result<()> {
    const LINK: GUID = GUID(0x0002_1401, 0, 0, [0xC0, 0, 0, 0, 0, 0, 0, 0x46]);
    const LINK_W: GUID = GUID(0x0002_14F9, 0, 0, [0xC0, 0, 0, 0, 0, 0, 0, 0x46]);
    const FILE: GUID = GUID(0x0000_010B, 0, 0, [0xC0, 0, 0, 0, 0, 0, 0, 0x46]);
    type SetText = unsafe extern "system" fn(Handle, *const u16) -> i32;
    type Query = unsafe extern "system" fn(Handle, *const GUID, *mut Handle) -> i32;
    type Save = unsafe extern "system" fn(Handle, *const u16, i32) -> i32;
    type Release = unsafe extern "system" fn(Handle) -> u32;
    let check = |code: i32| if code < 0 { Err(io::Error::other(format!("atalho: {code:#x}"))) } else { Ok(()) };
    // SAFETY: posições fixas de IShellLinkW (5 a 20) e IPersistFile (6); cada objeto só é usado se foi criado e é liberado uma vez.
    unsafe {
        let method = |object: Handle, at: usize| *(*object.cast::<*const Handle>()).add(at);
        let started = CoInitializeEx(null_mut(), 2) >= 0;
        let result = (|| {
            let mut link = null_mut();
            check(CoCreateInstance(&LINK, null_mut(), 1, &LINK_W, &mut link))?;
            let set = |at: usize, text: Vec<u16>| std::mem::transmute::<Handle, SetText>(method(link, at))(link, text.as_ptr());
            let filled = check(set(20, wide(target)));
            set(9, wide(target.parent().unwrap_or(target)));
            set(7, wide(txt("Toca torrents na TV pelo Varanda")));
            let mut file = null_mut();
            let saved = filled.and_then(|()| check(std::mem::transmute::<Handle, Query>(method(link, 0))(link, &FILE, &mut file))).and_then(|()| {
                let done = check(std::mem::transmute::<Handle, Save>(method(file, 6))(file, wide(at).as_ptr(), 1));
                std::mem::transmute::<Handle, Release>(method(file, 2))(file);
                done
            });
            std::mem::transmute::<Handle, Release>(method(link, 2))(link);
            saved
        })();
        if started {
            CoUninitialize();
        }
        result
    }
}
