"""Gera app/images/sv_*.png, os ícones dos serviços, a partir de tools/servicos. Precisa do Pillow e do Edge ou do Chrome.

Origem dos símbolos: Jellyfin, Trakt, Simkl, TMDB e MDBList do Simple Icons (CC0 1.0); Real-Debrid e Premiumize do
Dashboard Icons (Apache 2.0); TorBox do próprio site. As marcas são de seus donos e servem só para identificar cada serviço.
Os de Addons, TV ao vivo, guia e coleções são do Varanda.
"""
import re
import subprocess
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SIZE, SHARP = 96, 4
BROWSERS = [
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    "/usr/bin/google-chrome",
    "/usr/bin/chromium",
]
LINE = '<svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">{}</svg>'
OWN = "#4a4e59"

# nome: (fundo, símbolo, cor do símbolo ou None para manter as originais, tamanho em 96)
ICONS = {
    "addon": (OWN, '<path d="M9 7V5.5a2.5 2.5 0 0 1 5 0V7h4a1 1 0 0 1 1 1v3.5h-1.500a2.5 2.5 0 0 0 0 5H19V20a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V8a1 1 0 0 1 1-1z"/>', None, 62),
    "iptv": (OWN, '<rect x="3" y="7" width="18" height="12.5" rx="2"/><path d="m8.5 2.8 3.5 4 3.5-4M10.5 10.800v5l4-2.500z"/>', None, 60),
    "guide": (OWN, '<rect x="3.5" y="4.5" width="17" height="16" rx="2"/><path d="M3.5 9.500h17M8 2.800v3.400M16 2.800v3.400M7.5 13.300h5M7.5 16.800h8.5"/>', None, 58),
    "collections": (OWN, '<path d="M3 18.500v-12a1.5 1.5 0 0 1 1.5-1.500h4.700l2 2.500h8.300A1.5 1.5 0 0 1 21 9v9.500a1.5 1.5 0 0 1-1.5 1.500h-15A1.5 1.5 0 0 1 3 18.500z"/>', None, 60),
    "jellyfin": ("#0b1622", "jellyfin", "#00a4dc", 60),
    "trakt": ("#9f42c6", "trakt", "#fff", 62),
    "simkl": ("#000", "simkl", "#fff", 58),
    "tmdb": ("#0d253f", "themoviedatabase", "#01b4e4", 70),
    "mdblist": ("#4284ca", "mdblist", "#fff", 60),
    "realdebrid": ("#22301f", "real-debrid", None, 66),
    "premiumize": ("#fff", "premiumize", None, 66),
    "torbox": ("#0c1f19", "torbox", "#04bf8a", 60),
}


def tile(name):
    back, symbol, color, size = ICONS[name]
    if symbol.startswith("<"):
        symbol = LINE.format(symbol)
    else:
        symbol = re.sub(r"<\?xml.*?\?>|<!DOCTYPE.*?>|<metadata>.*?</metadata>", "", (ROOT / f"tools/servicos/{symbol}.svg").read_text("utf-8"), flags=re.S)
        if "viewBox" not in symbol:
            symbol = re.sub(r'width="(\d+)" height="(\d+)"', r'viewBox="0 0 \1 \2"', symbol, count=1)
    paint = f"--cor:{color};" if color else ""
    kind = "cor" if color else ""
    return f'<div style="background:{back}"><span class="{kind}" style="{paint}width:{size}px;height:{size}px">{symbol}</span></div>'


def main():
    browser = next(path for path in BROWSERS if Path(path).exists())
    page = "<!DOCTYPE html><meta charset=utf-8><style>body{margin:0;display:flex}div{flex:none;width:96px;height:96px;border-radius:20px;display:grid;place-items:center}span{display:block}svg{display:block;width:100%;height:100%}.cor *{fill:var(--cor)}</style>"
    with tempfile.TemporaryDirectory() as temp:
        temp = Path(temp)
        (temp / "folha.html").write_text(page + "".join(map(tile, ICONS)), "utf-8")
        subprocess.run([browser, "--headless=new", "--disable-gpu", f"--user-data-dir={temp / 'perfil'}", "--hide-scrollbars", "--default-background-color=00000000", f"--force-device-scale-factor={SHARP}",
                        f"--window-size={SIZE * len(ICONS)},{SIZE}", f"--screenshot={temp / 'folha.png'}", (temp / "folha.html").as_uri()], check=True, capture_output=True, timeout=60)
        sheet = Image.open(temp / "folha.png").convert("RGBA")
        sheet.load()
    side = SIZE * SHARP
    for i, name in enumerate(ICONS):
        sheet.crop((i * side, 0, (i + 1) * side, side)).resize((SIZE, SIZE), Image.LANCZOS).save(ROOT / f"app/images/sv_{name}.png", optimize=True)


main()
