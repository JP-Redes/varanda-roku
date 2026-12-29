//! Põe ícone, versão e manifesto no executável do Windows.
//! Precisa de um `windres` (o do MinGW ou o `llvm-windres`), no PATH ou na variável WINDRES. Sem ele, o programa funciona, mas sem ícone.
use std::path::PathBuf;
use std::process::Command;
use std::{env, fs};

const MANIFEST: &str = r#"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges><requestedExecutionLevel level="asInvoker" uiAccess="false"/></requestedPrivileges></security></trustInfo>
  <dependency><dependentAssembly><assemblyIdentity type="win32" name="Microsoft.Windows.Common-Controls" version="6.0.0.0" processorArchitecture="*" publicKeyToken="6595b64144ccf1df" language="*"/></dependentAssembly></dependency>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1"><application><supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}"/></application></compatibility>
</assembly>
"#;

fn main() {
    println!("cargo:rerun-if-changed=desktop/icone.ico");
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rerun-if-env-changed=WINDRES");
    if env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("windows") {
        return;
    }
    if env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("gnu") {
        // O MinGW que vem com o Rust não traz a biblioteca de importação desta, mas sabe usar a própria DLL.
        let system = PathBuf::from(env::var_os("SystemRoot").unwrap_or_else(|| r"C:\Windows".into())).join("System32");
        println!("cargo:rustc-link-arg-bins={}", system.join("gdiplus.dll").display());
    }
    if env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("msvc") {
        // As DLLs vêm só da pasta do sistema: o instalador roda em Downloads, onde outra com o mesmo nome poderia estar.
        // O MinGW não tem essa opção; nele, a proteção é a de win32.rs, que tests/dlls.rs confere.
        println!("cargo:rustc-link-arg-bins=/DEPENDENTLOADFLAG:0x800");
    }
    let out = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    let version = env::var("CARGO_PKG_VERSION").unwrap();
    let numbers = version.replace('.', ",") + ",0";
    let script = format!(
        r#"1 ICON "icone.ico"
1 24 "programa.manifest"
1 VERSIONINFO
FILEVERSION {numbers}
PRODUCTVERSION {numbers}
FILEOS 0x40004L
FILETYPE 0x1L
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "041604B0"
    BEGIN
      VALUE "CompanyName", "JP-Redes"
      VALUE "FileDescription", "Varanda Servidor"
      VALUE "ProductName", "Varanda Servidor"
      VALUE "OriginalFilename", "varanda-servidor.exe"
      VALUE "LegalCopyright", "GPL-3.0"
      VALUE "FileVersion", "{version}"
      VALUE "ProductVersion", "{version}"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x416, 1200
  END
END
"#
    );
    fs::copy("desktop/icone.ico", out.join("icone.ico")).unwrap();
    fs::write(out.join("programa.manifest"), MANIFEST).unwrap();
    fs::write(out.join("programa.rc"), script).unwrap();
    let tool = env::var("WINDRES").unwrap_or_else(|_| "windres".into());
    let done = Command::new(&tool).current_dir(&out).args(["-O", "coff", "programa.rc", "programa.o"]).status();
    if done.is_ok_and(|s| s.success()) {
        println!("cargo:rustc-link-arg-bins={}", out.join("programa.o").display());
    } else {
        println!("cargo:warning=sem windres: o executável fica sem ícone (veja build.rs)");
    }
}
