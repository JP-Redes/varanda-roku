//! O programa do Windows: janela própria, ícone perto do relógio, instalador e aviso de versão nova.
#![allow(clippy::too_many_arguments)]

mod paint;
pub mod setup;
pub mod win32;
mod window;

use std::path::PathBuf;
use std::ptr::{null, null_mut};
use std::sync::Arc;
use std::time::Duration;
use varanda_servidor::journal;
use varanda_servidor::server::Server;
use win32::*;

/// Mensagens entre janelas do próprio programa.
pub const SHOW: u32 = 0x8003;
pub const QUIT: u32 = 0x8004;

pub struct Launch {
    pub port: u16,
    pub data: PathBuf,
    /// Mostrar a tela de instalação em vez do servidor.
    pub setup: bool,
    pub start: Arc<dyn Fn() -> std::io::Result<Arc<Server>> + Send + Sync>,
}

pub fn class_name(port: u16) -> String {
    format!("VarandaServidor{port}")
}

pub fn run(launch: Launch) {
    if !launch.setup && !first_copy(launch.port) {
        return;
    }
    if !launch.setup {
        const CLOSED: &str = "Programa fechado.";
        journal::open(&launch.data, &crate::system());
        if journal::last().is_some_and(|line| !line.ends_with(CLOSED)) {
            journal::note("Da última vez, o programa não fechou normalmente.");
        }
        journal::note(format!("Programa aberto, versão {}.", varanda_servidor::update::CURRENT));
        window::run(launch);
        return journal::note(CLOSED);
    }
    window::run(launch);
}

/// Se o programa já está aberto, mostra aquela janela em vez de abrir outra.
fn first_copy(port: u16) -> bool {
    let name = class_name(port);
    for _ in 0..30 {
        // SAFETY: textos terminados em zero; o identificador do mutex fica aberto de propósito até o fim do programa.
        unsafe {
            let mutex = CreateMutexW(null_mut(), 1, wide(format!("Local\\{name}")).as_ptr());
            if GetLastError() != 183 {
                return true;
            }
            let window = FindWindowW(wide(&name).as_ptr(), null());
            if !window.is_null() {
                let mut process = 0;
                GetWindowThreadProcessId(window, &mut process);
                AllowSetForegroundWindow(process);
                PostMessageW(window, SHOW, 0, 0);
                return false;
            }
            close(mutex);
        }
        // A cópia anterior está acabando de fechar.
        std::thread::sleep(Duration::from_millis(100));
    }
    true
}

fn close(handle: Handle) {
    use std::os::windows::io::{FromRawHandle, OwnedHandle};
    if !handle.is_null() {
        // SAFETY: identificador recém-criado, sem outro dono.
        drop(unsafe { OwnedHandle::from_raw_handle(handle) });
    }
}

/// Pergunta de sim ou não. Devolve se a pessoa disse sim.
pub fn ask(text: &str) -> bool {
    ask_over(null_mut(), text)
}

/// A mesma pergunta, presa a uma janela.
pub fn ask_over(owner: Handle, text: &str) -> bool {
    // SAFETY: textos terminados em zero.
    unsafe { MessageBoxW(owner, wide(text).as_ptr(), wide(setup::NAME).as_ptr(), 0x4 | 0x20 | 0x100) == 6 }
}

pub fn tell(text: &str) {
    // SAFETY: textos terminados em zero.
    unsafe { MessageBoxW(null_mut(), wide(text).as_ptr(), wide(setup::NAME).as_ptr(), 0x40) };
}
