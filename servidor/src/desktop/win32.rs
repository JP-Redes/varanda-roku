//! As funções do Windows que a janela usa. Os nomes seguem a documentação da Microsoft.
#![allow(non_snake_case, clippy::upper_case_acronyms)]
use std::ffi::c_void;
use std::ptr::null_mut;

pub type Handle = *mut c_void;
pub type WndProc = unsafe extern "system" fn(Handle, u32, usize, isize) -> isize;

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct RECT {
    pub left: i32,
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct POINT {
    pub x: i32,
    pub y: i32,
}

#[repr(C)]
pub struct MSG {
    pub hwnd: Handle,
    pub message: u32,
    pub wparam: usize,
    pub lparam: isize,
    pub time: u32,
    pub point: POINT,
}

#[repr(C)]
pub struct WNDCLASSEXW {
    pub size: u32,
    pub style: u32,
    pub proc: WndProc,
    pub class_extra: i32,
    pub window_extra: i32,
    pub instance: Handle,
    pub icon: Handle,
    pub cursor: Handle,
    pub background: Handle,
    pub menu: *const u16,
    pub name: *const u16,
    pub small_icon: Handle,
}

#[repr(C)]
pub struct PAINTSTRUCT {
    pub dc: Handle,
    pub erase: i32,
    pub area: RECT,
    pub reserved: [u32; 10],
}

#[repr(C)]
pub struct MINMAXINFO {
    pub reserved: POINT,
    pub max_size: POINT,
    pub max_position: POINT,
    pub min_track: POINT,
    pub max_track: POINT,
}

#[repr(C)]
pub struct TRACKMOUSEEVENT {
    pub size: u32,
    pub flags: u32,
    pub hwnd: Handle,
    pub hover_time: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct GUID(pub u32, pub u16, pub u16, pub [u8; 8]);

#[repr(C)]
pub struct NOTIFYICONDATAW {
    pub size: u32,
    pub hwnd: Handle,
    pub id: u32,
    pub flags: u32,
    pub message: u32,
    pub icon: Handle,
    pub tip: [u16; 128],
    pub state: u32,
    pub state_mask: u32,
    pub info: [u16; 256],
    pub version: u32,
    pub info_title: [u16; 64],
    pub info_flags: u32,
    pub guid: GUID,
    pub balloon_icon: Handle,
}

#[repr(C)]
pub struct GdiplusStartupInput {
    pub version: u32,
    pub debug: Handle,
    pub no_thread: i32,
    pub no_codecs: i32,
}

#[link(name = "user32")]
extern "system" {
    pub fn RegisterClassExW(class: *const WNDCLASSEXW) -> u16;
    pub fn CreateWindowExW(ex: u32, class: *const u16, title: *const u16, style: u32, x: i32, y: i32, w: i32, h: i32, parent: Handle, menu: Handle, instance: Handle, param: Handle) -> Handle;
    pub fn DestroyWindow(hwnd: Handle) -> i32;
    pub fn DefWindowProcW(hwnd: Handle, message: u32, wparam: usize, lparam: isize) -> isize;
    pub fn GetMessageW(message: *mut MSG, hwnd: Handle, min: u32, max: u32) -> i32;
    pub fn TranslateMessage(message: *const MSG) -> i32;
    pub fn DispatchMessageW(message: *const MSG) -> isize;
    pub fn PostMessageW(hwnd: Handle, message: u32, wparam: usize, lparam: isize) -> i32;
    pub fn PostQuitMessage(code: i32);
    pub fn RegisterWindowMessageW(name: *const u16) -> u32;
    pub fn ShowWindow(hwnd: Handle, command: i32) -> i32;
    pub fn IsWindowVisible(hwnd: Handle) -> i32;
    pub fn IsIconic(hwnd: Handle) -> i32;
    pub fn SetForegroundWindow(hwnd: Handle) -> i32;
    pub fn AllowSetForegroundWindow(process: u32) -> i32;
    pub fn GetWindowThreadProcessId(hwnd: Handle, process: *mut u32) -> u32;
    pub fn FindWindowW(class: *const u16, title: *const u16) -> Handle;
    pub fn InvalidateRect(hwnd: Handle, area: *const RECT, erase: i32) -> i32;
    pub fn BeginPaint(hwnd: Handle, paint: *mut PAINTSTRUCT) -> Handle;
    pub fn EndPaint(hwnd: Handle, paint: *const PAINTSTRUCT) -> i32;
    pub fn GetClientRect(hwnd: Handle, area: *mut RECT) -> i32;
    pub fn SetWindowPos(hwnd: Handle, after: Handle, x: i32, y: i32, w: i32, h: i32, flags: u32) -> i32;
    pub fn SetTimer(hwnd: Handle, id: usize, every: u32, proc: Handle) -> usize;
    pub fn KillTimer(hwnd: Handle, id: usize) -> i32;
    pub fn SetCapture(hwnd: Handle) -> Handle;
    pub fn ReleaseCapture() -> i32;
    pub fn TrackMouseEvent(event: *mut TRACKMOUSEEVENT) -> i32;
    pub fn LoadCursorW(instance: Handle, name: *const u16) -> Handle;
    pub fn SetCursor(cursor: Handle) -> Handle;
    pub fn LoadImageW(instance: Handle, name: *const u16, kind: u32, w: i32, h: i32, flags: u32) -> Handle;
    pub fn LoadIconW(instance: Handle, name: *const u16) -> Handle;
    pub fn GetKeyState(key: i32) -> i16;
    pub fn GetDpiForWindow(hwnd: Handle) -> u32;
    pub fn GetDpiForSystem() -> u32;
    pub fn SetProcessDpiAwarenessContext(context: isize) -> i32;
    pub fn GetSystemMetrics(index: i32) -> i32;
    pub fn SystemParametersInfoW(action: u32, param: u32, value: Handle, flags: u32) -> i32;
    pub fn DrawTextW(dc: Handle, text: *const u16, count: i32, area: *mut RECT, format: u32) -> i32;
    pub fn CreatePopupMenu() -> Handle;
    pub fn AppendMenuW(menu: Handle, flags: u32, id: usize, text: *const u16) -> i32;
    pub fn TrackPopupMenu(menu: Handle, flags: u32, x: i32, y: i32, reserved: i32, hwnd: Handle, area: *const RECT) -> i32;
    pub fn DestroyMenu(menu: Handle) -> i32;
    pub fn GetCursorPos(point: *mut POINT) -> i32;
    pub fn MessageBoxW(hwnd: Handle, text: *const u16, title: *const u16, kind: u32) -> i32;
    pub fn OpenClipboard(hwnd: Handle) -> i32;
    pub fn CloseClipboard() -> i32;
    pub fn EmptyClipboard() -> i32;
    pub fn SetClipboardData(format: u32, memory: Handle) -> Handle;
    pub fn GetClipboardData(format: u32) -> Handle;
}

#[link(name = "gdi32")]
extern "system" {
    pub fn CreateCompatibleDC(dc: Handle) -> Handle;
    pub fn CreateCompatibleBitmap(dc: Handle, w: i32, h: i32) -> Handle;
    pub fn SelectObject(dc: Handle, object: Handle) -> Handle;
    pub fn DeleteObject(object: Handle) -> i32;
    pub fn DeleteDC(dc: Handle) -> i32;
    pub fn BitBlt(dc: Handle, x: i32, y: i32, w: i32, h: i32, from: Handle, fx: i32, fy: i32, operation: u32) -> i32;
    pub fn SelectClipRgn(dc: Handle, region: Handle) -> i32;
    pub fn IntersectClipRect(dc: Handle, left: i32, top: i32, right: i32, bottom: i32) -> i32;
    pub fn SetTextColor(dc: Handle, color: u32) -> u32;
    pub fn SetBkMode(dc: Handle, mode: i32) -> i32;
    pub fn CreateFontW(h: i32, w: i32, escapement: i32, orientation: i32, weight: i32, italic: u32, underline: u32, strike: u32, charset: u32, precision: u32, clip: u32, quality: u32, family: u32, face: *const u16) -> Handle;
    pub fn AddFontMemResourceEx(data: *const c_void, size: u32, reserved: Handle, count: *mut u32) -> Handle;
}

// Com MinGW, quem liga esta biblioteca é o build.rs.
#[cfg_attr(target_env = "msvc", link(name = "gdiplus"))]
extern "system" {
    pub fn GdiplusStartup(token: *mut usize, input: *const GdiplusStartupInput, output: Handle) -> i32;
    pub fn GdipCreateFromHDC(dc: Handle, graphics: *mut Handle) -> i32;
    pub fn GdipDeleteGraphics(graphics: Handle) -> i32;
    pub fn GdipSetSmoothingMode(graphics: Handle, mode: i32) -> i32;
    pub fn GdipSetPixelOffsetMode(graphics: Handle, mode: i32) -> i32;
    pub fn GdipGraphicsClear(graphics: Handle, color: u32) -> i32;
    pub fn GdipSetClipRect(graphics: Handle, x: f32, y: f32, w: f32, h: f32, mode: i32) -> i32;
    pub fn GdipResetClip(graphics: Handle) -> i32;
    pub fn GdipFlush(graphics: Handle, intention: i32) -> i32;
    pub fn GdipCreateSolidFill(color: u32, brush: *mut Handle) -> i32;
    pub fn GdipDeleteBrush(brush: Handle) -> i32;
    pub fn GdipCreatePen1(color: u32, width: f32, unit: i32, pen: *mut Handle) -> i32;
    pub fn GdipDeletePen(pen: Handle) -> i32;
    pub fn GdipCreatePath(mode: i32, path: *mut Handle) -> i32;
    pub fn GdipDeletePath(path: Handle) -> i32;
    pub fn GdipAddPathArc(path: Handle, x: f32, y: f32, w: f32, h: f32, start: f32, sweep: f32) -> i32;
    pub fn GdipClosePathFigure(path: Handle) -> i32;
    pub fn GdipFillPath(graphics: Handle, brush: Handle, path: Handle) -> i32;
    pub fn GdipCreateBitmapFromStream(stream: Handle, bitmap: *mut Handle) -> i32;
    pub fn GdipCreateBitmapFromScan0(w: i32, h: i32, stride: i32, format: i32, data: *mut u8, bitmap: *mut Handle) -> i32;
    pub fn GdipGetImageWidth(image: Handle, width: *mut u32) -> i32;
    pub fn GdipGetImageHeight(image: Handle, height: *mut u32) -> i32;
    pub fn GdipGetImageGraphicsContext(image: Handle, graphics: *mut Handle) -> i32;
    pub fn GdipSetInterpolationMode(graphics: Handle, mode: i32) -> i32;
    pub fn GdipDrawImageRect(graphics: Handle, image: Handle, x: f32, y: f32, w: f32, h: f32) -> i32;
    pub fn GdipDisposeImage(image: Handle) -> i32;
    pub fn GdipCreateTexture(image: Handle, wrap: i32, brush: *mut Handle) -> i32;
    pub fn GdipTranslateTextureTransform(brush: Handle, x: f32, y: f32, order: i32) -> i32;
    pub fn GdipDrawPath(graphics: Handle, pen: Handle, path: Handle) -> i32;
}

#[link(name = "shell32")]
extern "system" {
    pub fn Shell_NotifyIconW(message: u32, data: *const NOTIFYICONDATAW) -> i32;
    pub fn ShellExecuteW(hwnd: Handle, verb: *const u16, file: *const u16, args: *const u16, dir: *const u16, show: i32) -> Handle;
    pub fn SHGetKnownFolderPath(id: *const GUID, flags: u32, token: Handle, path: *mut *mut u16) -> i32;
}

#[link(name = "ole32")]
extern "system" {
    pub fn CreateStreamOnHGlobal(memory: Handle, owned: i32, stream: *mut Handle) -> i32;
    pub fn CoInitializeEx(reserved: Handle, model: u32) -> i32;
    pub fn CoUninitialize();
    pub fn CoCreateInstance(class: *const GUID, outer: Handle, context: u32, interface: *const GUID, out: *mut Handle) -> i32;
    pub fn CoTaskMemFree(memory: Handle);
}

#[link(name = "advapi32")]
extern "system" {
    pub fn RegSetKeyValueW(root: isize, key: *const u16, name: *const u16, kind: u32, data: *const c_void, size: u32) -> i32;
    pub fn RegGetValueW(root: isize, key: *const u16, name: *const u16, flags: u32, kind: *mut u32, data: *mut c_void, size: *mut u32) -> i32;
    pub fn RegDeleteTreeW(root: isize, key: *const u16) -> i32;
}

#[link(name = "kernel32")]
extern "system" {
    pub fn GetModuleHandleW(name: *const u16) -> Handle;
    pub fn CreateMutexW(security: Handle, owner: i32, name: *const u16) -> Handle;
    pub fn GetLastError() -> u32;
    pub fn GetUserDefaultUILanguage() -> u16;
    pub fn AttachConsole(process: u32) -> i32;
    pub fn GlobalAlloc(flags: u32, size: usize) -> Handle;
    pub fn GlobalFree(memory: Handle) -> Handle;
    pub fn GlobalLock(memory: Handle) -> Handle;
    pub fn GlobalUnlock(memory: Handle) -> i32;
}

#[link(name = "kernel32")]
extern "system" {
    fn SetDefaultDllDirectories(flags: u32) -> i32;
    fn LoadLibraryExW(name: *const u16, file: Handle, flags: u32) -> Handle;
    fn GetProcAddress(library: Handle, name: *const u8) -> Handle;
}

/// LOAD_LIBRARY_SEARCH_SYSTEM32
const SYSTEM_FOLDER: u32 = 0x800;

/// As DLLs passam a vir só da pasta do sistema: o instalador roda em Downloads, onde outra com o mesmo nome poderia estar.
pub fn only_system_libraries() {
    // SAFETY: chamada sem ponteiros.
    unsafe { SetDefaultDllDirectories(SYSTEM_FOLDER) };
}

/// Endereço de uma função do sistema; zero se ela não existe neste Windows.
fn system_function(library: &str, name: &str) -> usize {
    // SAFETY: textos terminados em zero. A biblioteca fica aberta até o fim do programa.
    unsafe {
        let library = LoadLibraryExW(wide(library).as_ptr(), null_mut(), SYSTEM_FOLDER);
        if library.is_null() { 0 } else { GetProcAddress(library, name.as_ptr()) as usize }
    }
}

/// O Windows procura estas bibliotecas primeiro na pasta do programa, antes de a primeira linha dele rodar.
/// Por isso elas não entram na lista de DLLs do executável: são abertas aqui, pelo nome, já da pasta do sistema.
/// Sem a função, vale o resultado depois de `=>`.
macro_rules! from_system {
    ($library:literal: $(fn $name:ident($($arg:ident: $kind:ty),*) -> $out:ty => $fail:expr;)+) => {$(
        pub unsafe fn $name($($arg: $kind),*) -> $out {
            static FOUND: std::sync::OnceLock<usize> = std::sync::OnceLock::new();
            match *FOUND.get_or_init(|| system_function($library, concat!(stringify!($name), "\0"))) {
                0 => $fail,
                at => {
                    // SAFETY: a assinatura é a da documentação da função com esse nome.
                    let call: unsafe extern "system" fn($($kind),*) -> $out = unsafe { std::mem::transmute(at) };
                    unsafe { call($($arg),*) }
                }
            }
        }
    )+};
}

from_system! { "dwmapi.dll":
    fn DwmSetWindowAttribute(hwnd: Handle, attribute: u32, value: *const c_void, size: u32) -> i32 => -1;
}

from_system! { "winhttp.dll":
    fn WinHttpOpen(agent: *const u16, access: u32, proxy: *const u16, bypass: *const u16, flags: u32) -> Handle => null_mut();
    fn WinHttpSetTimeouts(handle: Handle, resolve: i32, connect: i32, send: i32, receive: i32) -> i32 => 0;
    fn WinHttpConnect(session: Handle, host: *const u16, port: u16, reserved: u32) -> Handle => null_mut();
    fn WinHttpOpenRequest(connection: Handle, verb: *const u16, path: *const u16, version: *const u16, referrer: *const u16, accept: Handle, flags: u32) -> Handle => null_mut();
    fn WinHttpSendRequest(request: Handle, headers: *const u16, count: u32, body: Handle, size: u32, total: u32, context: usize) -> i32 => 0;
    fn WinHttpReceiveResponse(request: Handle, reserved: Handle) -> i32 => 0;
    fn WinHttpQueryHeaders(request: Handle, level: u32, name: *const u16, buffer: *mut c_void, size: *mut u32, index: *mut u32) -> i32 => 0;
    fn WinHttpReadData(request: Handle, buffer: *mut c_void, size: u32, read: *mut u32) -> i32 => 0;
    fn WinHttpCloseHandle(handle: Handle) -> i32 => 0;
}

/// Texto no formato do Windows, terminado em zero.
pub fn wide(text: impl AsRef<std::ffi::OsStr>) -> Vec<u16> {
    use std::os::windows::ffi::OsStrExt;
    text.as_ref().encode_wide().chain([0]).collect()
}

/// Copia para um campo de tamanho fixo, cortando o que não couber.
pub fn put(field: &mut [u16], text: &str) {
    let last = field.len() - 1;
    for (slot, unit) in field[..last].iter_mut().zip(text.encode_utf16()) {
        *slot = unit;
    }
}

/// Resposta em texto de um endereço HTTPS.
pub fn fetch(host: &str, path: &str, agent: &str) -> Option<String> {
    String::from_utf8(download(host, path, agent)?).ok()
}

/// Conteúdo de um endereço HTTPS, pelas funções do próprio Windows. No máximo 4 MB.
pub fn download(host: &str, path: &str, agent: &str) -> Option<Vec<u8>> {
    struct Closing(Handle);
    impl Drop for Closing {
        fn drop(&mut self) {
            // SAFETY: aberto por WinHTTP e fechado uma única vez.
            unsafe { WinHttpCloseHandle(self.0) };
        }
    }
    let keep = |handle: Handle| (!handle.is_null()).then_some(Closing(handle));
    let none = std::ptr::null();
    // SAFETY: os textos vivem até o fim da função e cada identificador é conferido antes do uso.
    unsafe {
        let session = keep(WinHttpOpen(wide(agent).as_ptr(), 4, none, none, 0))?;
        WinHttpSetTimeouts(session.0, 8000, 8000, 8000, 8000);
        let connection = keep(WinHttpConnect(session.0, wide(host).as_ptr(), 443, 0))?;
        let request = keep(WinHttpOpenRequest(connection.0, wide("GET").as_ptr(), wide(path).as_ptr(), none, none, null_mut(), 0x0080_0000))?;
        if WinHttpSendRequest(request.0, none, 0, null_mut(), 0, 0, 0) == 0 || WinHttpReceiveResponse(request.0, null_mut()) == 0 {
            return None;
        }
        let (mut status, mut size) = (0u32, 4u32);
        if WinHttpQueryHeaders(request.0, 19 | 0x2000_0000, none, (&raw mut status).cast(), &mut size, null_mut()) == 0 || status != 200 {
            return None;
        }
        let mut body = Vec::new();
        let mut chunk = vec![0u8; 16384];
        loop {
            let mut count = 0;
            if WinHttpReadData(request.0, chunk.as_mut_ptr().cast(), chunk.len() as u32, &mut count) == 0 || body.len() > 4 << 20 {
                return None;
            }
            if count == 0 {
                return Some(body);
            }
            body.extend_from_slice(&chunk[..count as usize]);
        }
    }
}

/// Abre um endereço ou programa como se a pessoa tivesse clicado nele.
pub fn launch(target: impl AsRef<std::ffi::OsStr>, args: &str) -> bool {
    // SAFETY: textos válidos durante a chamada.
    unsafe { ShellExecuteW(null_mut(), std::ptr::null(), wide(target).as_ptr(), wide(args).as_ptr(), std::ptr::null(), 1) as isize > 32 }
}
