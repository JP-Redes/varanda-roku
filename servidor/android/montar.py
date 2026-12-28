"""Monta o aplicativo Android, sem Gradle.

  python android/montar.py <pasta das ferramentas>

A pasta tem jdk, ndk, build-tools e platform, cada uma com o pacote oficial extraído dentro.
A chave de assinatura fica nela, em `assinatura`: guarde uma cópia. Sem a mesma chave, o Android recusa atualizações.
"""
import os
import re
import secrets
import shutil
import subprocess
import sys
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "android" / "app"
MIN_SDK, TARGET_SDK = "24", "35"
TARGETS = {"aarch64-linux-android": ("aarch64-linux-android", "arm64-v8a"), "armv7-linux-androideabi": ("armv7a-linux-androideabi", "armeabi-v7a")}


def run(*command, **extra):
    result = subprocess.run([str(c) for c in command], capture_output=True, text=True, encoding="utf-8", errors="replace", **extra)
    if result.returncode:
        sys.exit(f"Falhou: {Path(str(command[0])).name}\n{result.stdout}\n{result.stderr}")
    return result.stdout


def main():
    tools = Path(sys.argv[1]).resolve()
    only = lambda name: next(p for p in (tools / name).iterdir() if p.is_dir())
    java, ndk, build, platform = only("jdk") / "bin", only("ndk"), only("build-tools"), only("platform") / "android.jar"
    clang = ndk / "toolchains/llvm/prebuilt/windows-x86_64/bin/clang.exe"
    # As ferramentas do Android não aceitam acentos no caminho: tudo é montado fora do projeto.
    work = tools / "montagem"
    shutil.rmtree(work, ignore_errors=True)
    shutil.copytree(APP, work / "app")
    app, version = work / "app", re.search(r'^version = "(.+?)"', (ROOT / "Cargo.toml").read_text("utf-8"), re.M)[1]
    major, minor, patch = map(int, version.split("."))

    def library(target):
        triple, abi = TARGETS[target]
        name = target.replace("-", "_").upper()
        flags = f"-Clink-arg=--target={triple}{MIN_SDK} -Clink-arg=-Wl,-z,max-page-size=16384"
        # Opções pensadas para o Windows tomariam o lugar destas.
        clean = {k: v for k, v in os.environ.items() if k not in ("RUSTFLAGS", "CARGO_ENCODED_RUSTFLAGS")}
        env = {**clean, f"CARGO_TARGET_{name}_LINKER": str(clang), f"CARGO_TARGET_{name}_RUSTFLAGS": flags, "CARGO_TARGET_DIR": str(tools / "build" / abi)}
        run("cargo", "rustc", "--release", "--lib", "--crate-type", "cdylib", "--target", target, cwd=ROOT, env=env)
        return abi, tools / "build" / abi / target / "release" / "libvaranda_servidor.so"

    def dex():
        (work / "assets").mkdir()
        for font in ("text.ttf", "strong.ttf", "titulo.ttf"):
            shutil.copy(ROOT / "desktop" / font, work / "assets")
        run(build / "aapt2.exe", "compile", "--dir", app / "res", "-o", work / "res.zip")
        run(build / "aapt2.exe", "link", "-o", work / "base.apk", "-I", platform, "-A", work / "assets", "--manifest", app / "AndroidManifest.xml", "--java", work / "gen", "--min-sdk-version", MIN_SDK,
            "--target-sdk-version", TARGET_SDK, "--version-name", version, "--version-code", major * 10000 + minor * 100 + patch, work / "res.zip")
        sources = [*(app / "java").rglob("*.java"), *(work / "gen").rglob("*.java")]
        run(java / "javac.exe", "-encoding", "UTF-8", "-Xlint:-options", "-source", "8", "-target", "8", "-classpath", platform, "-d", work / "classes", *sources)
        # O d8.bat não lida bem com espaços; o programa dentro dele é este.
        run(java / "java.exe", "-cp", build / "lib/d8.jar", "com.android.tools.r8.D8", "--release", "--min-api", MIN_SDK, "--lib", platform, "--output", work, *(work / "classes").rglob("*.class"))

    with ThreadPoolExecutor() as pool:
        packaged = pool.submit(dex)
        libraries = list(pool.map(library, TARGETS))
        packaged.result()
    with zipfile.ZipFile(work / "base.apk", "a", zipfile.ZIP_DEFLATED) as apk:
        apk.write(work / "classes.dex", "classes.dex")
        for abi, path in libraries:
            apk.write(path, f"lib/{abi}/libvaranda_servidor.so", zipfile.ZIP_STORED)
    run(build / "zipalign.exe", "-f", "-P", "16", "4", work / "base.apk", work / "alinhado.apk")

    keys = tools / "assinatura"
    store, secret = keys / "varanda.p12", keys / "senha.txt"
    if not store.exists():
        keys.mkdir(exist_ok=True)
        secret.write_text(secrets.token_hex(24))
        run(java / "keytool.exe", "-genkeypair", "-keystore", store, "-storetype", "PKCS12", "-storepass:file", secret, "-alias", "varanda", "-keyalg", "RSA", "-keysize", "3072",
            "-validity", "20000", "-dname", "CN=Varanda")
    signer = [java / "java.exe", "-jar", build / "lib/apksigner.jar"]
    signed = work / "varanda-servidor.apk"
    run(*signer, "sign", "--ks", store, "--ks-pass", f"file:{secret}", "--out", signed, work / "alinhado.apk")
    run(*signer, "verify", signed)
    ready = ROOT / "pronto"
    ready.mkdir(exist_ok=True)
    print(shutil.copy(signed, ready / "varanda-servidor.apk"), signed.stat().st_size // 1024, "KB")


if __name__ == "__main__":
    main()
