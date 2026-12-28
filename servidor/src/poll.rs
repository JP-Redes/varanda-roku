//! Espera por atividade em muitas conexões de uma vez (`WSAPoll` no Windows, `poll` nos demais).
use std::net::TcpStream;
use std::time::Duration;

#[cfg(windows)]
mod sys {
    pub type Raw = usize;
    pub const READ: i16 = 0x0300;
    pub const WRITE: i16 = 0x0010;
    #[link(name = "ws2_32")]
    extern "system" {
        #[link_name = "WSAPoll"]
        pub fn poll(items: *mut super::Item, count: u32, timeout: i32) -> i32;
    }
    pub fn raw(stream: &std::net::TcpStream) -> Raw {
        use std::os::windows::io::AsRawSocket;
        stream.as_raw_socket() as Raw
    }
}

#[cfg(unix)]
mod sys {
    pub type Raw = i32;
    pub const READ: i16 = 1;
    pub const WRITE: i16 = 4;
    #[cfg(any(target_os = "linux", target_os = "android"))]
    type Count = std::ffi::c_ulong;
    #[cfg(not(any(target_os = "linux", target_os = "android")))]
    type Count = std::ffi::c_uint;
    extern "C" {
        #[link_name = "poll"]
        fn c_poll(items: *mut super::Item, count: Count, timeout: i32) -> i32;
    }
    /// # Safety
    /// `items` precisa apontar para `count` itens válidos.
    pub unsafe fn poll(items: *mut super::Item, count: u32, timeout: i32) -> i32 {
        // SAFETY: garantido por quem chama.
        unsafe { c_poll(items, count as Count, timeout) }
    }
    pub fn raw(stream: &std::net::TcpStream) -> Raw {
        use std::os::fd::AsRawFd;
        stream.as_raw_fd()
    }
}

/// Mesmo formato de `pollfd` e `WSAPOLLFD`.
#[repr(C)]
pub struct Item {
    raw: sys::Raw,
    events: i16,
    found: i16,
}

impl Item {
    pub fn new(stream: &TcpStream, write: bool) -> Self {
        Self { raw: sys::raw(stream), events: sys::READ | if write { sys::WRITE } else { 0 }, found: 0 }
    }

    /// Há dados, erro ou fim de conexão: nos três casos, ler revela o que houve.
    pub fn readable(&self) -> bool {
        self.found & !sys::WRITE != 0
    }
}

pub fn wait(items: &mut [Item], timeout: Duration) {
    let count = if items.is_empty() {
        -1
    } else {
        // SAFETY: `items` é uma fatia válida, com o formato que o sistema espera.
        unsafe { sys::poll(items.as_mut_ptr(), items.len() as u32, timeout.as_millis() as i32) }
    };
    if count < 0 {
        std::thread::sleep(timeout);
    }
}
