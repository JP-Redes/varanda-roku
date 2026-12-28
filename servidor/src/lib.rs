//! Servidor de torrents do Varanda, sem dependências externas.
#[cfg(target_os = "android")]
mod android;
pub mod bencode;
pub mod dht;
pub mod http;
pub mod journal;
pub mod lang;
pub mod meta;
pub mod net;
pub mod peer;
pub mod picker;
pub mod poll;
pub mod roku;
pub mod server;
pub mod services;
pub mod session;
pub mod sha1;
pub mod store;
pub mod tracker;
pub mod update;
pub mod util;
