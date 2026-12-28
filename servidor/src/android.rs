//! Ligação com o app Android (classe `br.varanda.servidor.Nativo`), direto pela tabela do JNI.
use crate::journal;
use crate::lang::{self, Lang};
use crate::server::{Options, Server, PORT};
use crate::session::Config;
use crate::update;
use crate::util::lock;
use std::ffi::{c_char, c_void, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;

static SERVER: Mutex<Option<Arc<Server>>> = Mutex::new(None);

type Env = *mut *const *const c_void;
type Object = *mut c_void;

// Posições na tabela de funções do JNI, fixas pela especificação.
const NEW_STRING_UTF: usize = 167;
const GET_STRING_UTF_CHARS: usize = 169;
const RELEASE_STRING_UTF_CHARS: usize = 170;

/// # Safety
/// `env` precisa ser o ambiente da thread atual e `text`, uma String do Java (ou nulo).
unsafe fn read(env: Env, text: Object) -> String {
    if text.is_null() {
        return String::new();
    }
    // SAFETY: a tabela tem estas funções nestas posições, com estas assinaturas; os caracteres são copiados antes de liberar.
    unsafe {
        let get: extern "system" fn(Env, Object, *mut u8) -> *const c_char = std::mem::transmute(*(*env).add(GET_STRING_UTF_CHARS));
        let release: extern "system" fn(Env, Object, *const c_char) = std::mem::transmute(*(*env).add(RELEASE_STRING_UTF_CHARS));
        let chars = get(env, text, std::ptr::null_mut());
        if chars.is_null() {
            return String::new();
        }
        let out = CStr::from_ptr(chars).to_string_lossy().into_owned();
        release(env, text, chars);
        out
    }
}

/// # Safety
/// `env` precisa ser o ambiente da thread atual.
unsafe fn write(env: Env, text: &str) -> Object {
    // O JNI não aceita UTF-8 de quatro bytes.
    let text: String = text.chars().filter(|c| *c != '\0').map(|c| if c as u32 > 0xFFFF { '?' } else { c }).collect();
    let Ok(text) = CString::new(text) else { return std::ptr::null_mut() };
    // SAFETY: posição e assinatura fixas pela especificação do JNI; `text` vive até o fim da chamada.
    unsafe {
        let new: extern "system" fn(Env, *const c_char) -> Object = std::mem::transmute(*(*env).add(NEW_STRING_UTF));
        new(env, text.as_ptr())
    }
}

/// Liga o servidor e devolve o endereço do painel, ou nulo se não foi possível.
///
/// # Safety
/// Chamada pelo Java com os argumentos declarados em `Nativo.ligar`.
#[no_mangle]
pub unsafe extern "system" fn Java_br_varanda_servidor_Nativo_ligar(env: Env, _class: Object, data: Object, cache: Object, cache_bytes: i64, name: Object) -> Object {
    // SAFETY: argumentos vindos do Java, na thread de `env`.
    let (data, cache, name) = unsafe { (read(env, data), read(env, cache), read(env, name)) };
    let panel = catch_unwind(AssertUnwindSafe(|| {
        let mut current = lock(&SERVER);
        if current.is_none() {
            let session = Config { cache_dir: PathBuf::from(cache), cache_bytes: cache_bytes.max(0) as u64, upload_rate: 300 * 1024, sharing: Default::default(), public_network: true, allow_local: false };
            // Logo depois de desligar, a porta pode levar um instante para ficar livre.
            for wait in [0, 200, 400, 800] {
                std::thread::sleep(Duration::from_millis(wait));
                *current = Server::start(Options { port: PORT, data_dir: PathBuf::from(&data), name: name.clone(), session: session.clone() }).ok();
                if current.is_some() {
                    break;
                }
            }
        }
        current.as_ref().map(|server| server.panel())
    }));
    // SAFETY: `env` é o ambiente desta thread.
    panel.ok().flatten().map_or(std::ptr::null_mut(), |text| unsafe { write(env, &text) })
}

/// Guarda os registros em `data`. Chamada antes de tudo.
///
/// # Safety
/// Chamada pelo Java com os argumentos declarados em `Nativo.registrar`.
#[no_mangle]
pub unsafe extern "system" fn Java_br_varanda_servidor_Nativo_registrar(env: Env, _class: Object, data: Object, system: Object) {
    // SAFETY: argumentos vindos do Java, na thread de `env`.
    let (data, system) = unsafe { (read(env, data), read(env, system)) };
    let _ = catch_unwind(|| journal::open(&PathBuf::from(data), &system));
}

/// # Safety
/// Chamada pelo Java com os argumentos declarados em `Nativo.anotar`.
#[no_mangle]
pub unsafe extern "system" fn Java_br_varanda_servidor_Nativo_anotar(env: Env, _class: Object, text: Object) {
    // SAFETY: argumentos vindos do Java, na thread de `env`.
    let text = unsafe { read(env, text) };
    let _ = catch_unwind(|| journal::note(text));
}

/// # Safety
/// Chamada pelo Java com os argumentos declarados em `Nativo.idioma`.
#[no_mangle]
pub unsafe extern "system" fn Java_br_varanda_servidor_Nativo_idioma(env: Env, _class: Object, tag: Object) {
    // SAFETY: argumentos vindos do Java, na thread de `env`.
    let tag = unsafe { read(env, tag) };
    lang::choose(Lang::of(&tag));
}

/// # Safety
/// Chamada pelo Java com os argumentos declarados em `Nativo.texto`.
#[no_mangle]
pub unsafe extern "system" fn Java_br_varanda_servidor_Nativo_texto(env: Env, _class: Object, text: Object) -> Object {
    // SAFETY: argumentos vindos do Java, na thread de `env`.
    unsafe {
        let text = read(env, text);
        write(env, catch_unwind(|| lang::current().say(&text)).unwrap_or(&text))
    }
}

/// As linhas mais novas dos registros, da última para trás.
///
/// # Safety
/// Chamada pelo Java, sem argumentos.
#[no_mangle]
pub unsafe extern "system" fn Java_br_varanda_servidor_Nativo_registros(env: Env, _class: Object) -> Object {
    let text = catch_unwind(|| journal::recent(400).join("\n")).unwrap_or_default();
    // SAFETY: `env` é o ambiente desta thread.
    unsafe { write(env, &text) }
}

/// # Safety
/// Chamada pelo Java, sem argumentos.
#[no_mangle]
pub unsafe extern "system" fn Java_br_varanda_servidor_Nativo_relatorio(env: Env, _class: Object) -> Object {
    let server = lock(&SERVER).clone();
    let text = catch_unwind(AssertUnwindSafe(|| journal::report(&server.map_or_else(|| "Servidor desligado".into(), |s| s.summary())))).unwrap_or_default();
    // SAFETY: `env` é o ambiente desta thread.
    unsafe { write(env, &text) }
}

/// Bloqueia até o servidor ser desligado, pelo painel ou pelo app.
#[no_mangle]
pub extern "system" fn Java_br_varanda_servidor_Nativo_esperar(_env: Env, _class: Object) {
    let server = lock(&SERVER).clone();
    if let Some(server) = server {
        server.wait();
        let mut current = lock(&SERVER);
        if current.as_ref().is_some_and(|now| Arc::ptr_eq(now, &server)) {
            *current = None;
        }
    }
}

/// Encerra o vídeo aberto. Usada quando o aparelho sai do Wi-Fi, para não gastar a internet móvel.
#[no_mangle]
pub extern "system" fn Java_br_varanda_servidor_Nativo_pararVideo(_env: Env, _class: Object) {
    let server = lock(&SERVER).clone();
    if let Some(server) = server {
        let _ = catch_unwind(AssertUnwindSafe(|| server.close_video()));
    }
}

/// Versão nova na resposta do GitHub: a primeira linha é a versão e o resto, as notas. Nulo se não houver.
///
/// # Safety
/// Chamada pelo Java com os argumentos declarados em `Nativo.novidade`.
#[no_mangle]
pub unsafe extern "system" fn Java_br_varanda_servidor_Nativo_novidade(env: Env, _class: Object, json: Object) -> Object {
    // SAFETY: argumentos vindos do Java, na thread de `env`.
    let json = unsafe { read(env, json) };
    let news = catch_unwind(|| update::read(&json, update::CURRENT, "varanda-servidor.apk")).ok().flatten();
    // SAFETY: `env` é o ambiente desta thread.
    news.map_or(std::ptr::null_mut(), |n| unsafe { write(env, &format!("{}\n{}", n.version, n.notes)) })
}

#[no_mangle]
pub extern "system" fn Java_br_varanda_servidor_Nativo_desligar(_env: Env, _class: Object) {
    let server = lock(&SERVER).clone();
    if let Some(server) = server {
        let _ = catch_unwind(AssertUnwindSafe(|| server.stop()));
    }
}
