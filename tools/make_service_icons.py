"""Gera app/images/sv_*.png e it_*.png, os ícones dos serviços e dos Ajustes, a partir de tools/servicos. Precisa do Pillow e do Edge ou do Chrome.

Origem dos símbolos: Jellyfin, Emby, Plex, Trakt, Simkl, TMDB e MDBList do Simple Icons (CC0 1.0); Real-Debrid e Premiumize do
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

# O fundo é sempre claro o bastante para a forma aparecer sobre o cartão escuro da lista.
# nome: (fundo, símbolo, cor do símbolo ou None para manter as originais, tamanho em 96)
ICONS = {
    "addon": (OWN, '<path d="M9 7V5.5a2.5 2.5 0 0 1 5 0V7h4a1 1 0 0 1 1 1v3.5h-1.500a2.5 2.5 0 0 0 0 5H19V20a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V8a1 1 0 0 1 1-1z"/>', None, 62),
    "iptv": (OWN, '<rect x="3" y="7" width="18" height="12.5" rx="2"/><path d="m8.5 2.8 3.5 4 3.5-4M10.5 10.800v5l4-2.500z"/>', None, 60),
    "guide": (OWN, '<rect x="3.5" y="4.5" width="17" height="16" rx="2"/><path d="M3.5 9.500h17M8 2.800v3.400M16 2.800v3.400M7.5 13.300h5M7.5 16.800h8.5"/>', None, 58),
    "collections": (OWN, '<path d="M3 18.500v-12a1.5 1.5 0 0 1 1.5-1.500h4.700l2 2.500h8.300A1.5 1.5 0 0 1 21 9v9.500a1.5 1.5 0 0 1-1.5 1.500h-15A1.5 1.5 0 0 1 3 18.500z"/>', None, 60),
    "jellyfin": ("#1d2f4d", "jellyfin", "#00a4dc", 60),
    "emby": ("#1f421b", "emby", "#52b54b", 60),
    "plex": ("#3a3d47", "plex", "#ebaf00", 66),
    "trakt": ("#9f42c6", "trakt", "#fff", 62),
    "simkl": ("#3a3d47", "simkl", "#fff", 58),
    "tmdb": ("#123a5e", "themoviedatabase", "#01b4e4", 70),
    "mdblist": ("#4284ca", "mdblist", "#fff", 60),
    "realdebrid": ("#31502c", "real-debrid", None, 66),
    "premiumize": ("#fff", "premiumize", None, 66),
    "torbox": ("#124a39", "torbox", "#04bf8a", 60),
}


# Os dos itens de Ajustes, no mesmo quadro: saem como it_<nome>.png.
OPTIONS = {
    "perfil": '<circle cx="12" cy="8" r="4"/><path d="M4.5 20.5c.8-4 3.8-6 7.5-6s6.7 2 7.5 6"/>',
    "pessoas": '<circle cx="9" cy="8.5" r="3.5"/><path d="M2.5 20c.6-3.5 3.2-5.3 6.5-5.3s5.9 1.8 6.5 5.3M16 5.2a3.5 3.5 0 0 1 0 6.6M18 14.9c2 .7 3.2 2.5 3.5 5.1"/>',
    "sincronizar": '<path d="M4 11a8 8 0 0 1 14-4.3L20 9M20 4v5h-5M20 13a8 8 0 0 1-14 4.3L4 15M4 20v-5h5"/>',
    "sair": '<path d="M10 4H6a1.5 1.5 0 0 0-1.5 1.5v13A1.5 1.5 0 0 0 6 20h4M15 16l4-4-4-4M19 12H9.5"/>',
    "entrar": '<path d="M14 4h4a1.5 1.5 0 0 1 1.5 1.5v13A1.5 1.5 0 0 1 18 20h-4M10 16l4-4-4-4M14 12H4.5"/>',
    "servicos": '<rect x="4" y="4" width="6.5" height="6.5" rx="1.5"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.5"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.5"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.5"/>',
    "baixar": '<path d="M12 4v11M7.5 11l4.5 4.5 4.5-4.5M4.5 19.5h15"/>',
    "atualizar": '<path d="M12 16V5M7.5 9.5 12 5l4.5 4.5M4.5 19.5h15"/>',
    "fontes": '<path d="M4 8h15M15 4l4 4-4 4M20 16H5M9 12l-4 4 4 4"/>',
    "qualidade": '<rect x="3" y="5.5" width="18" height="13" rx="2"/><path d="M7.3 9.5v5M10.8 9.5v5M7.3 12h3.5M14 9.5v5h.8a2.5 2.5 0 0 0 0-5z"/>',
    "som": '<path d="M4 9.5v5h3.5l4.5 4v-13l-4.5 4zM15.5 9a4.2 4.2 0 0 1 0 6M18 6.5a8 8 0 0 1 0 11"/>',
    "repetir": '<path d="M19.5 12a7.5 7.5 0 1 1-2.3-5.4L19.5 9M19.5 4v5h-5"/>',
    "legendas": '<rect x="3" y="5" width="18" height="14" rx="2.5"/><path d="M7 12h4M14.5 12H17M7 15.5h6M16.5 15.5h.5"/>',
    "player": '<circle cx="12" cy="12" r="9"/><path d="M10 8.5v7l5.5-3.5z"/>',
    "inicio": '<path d="m4 11 8-7 8 7M6 9.5V20h12V9.5M10 20v-5.5h4V20"/>',
    "idioma": '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.5 2.5 3.8 5.5 3.8 9s-1.3 6.5-3.8 9c-2.5-2.5-3.8-5.5-3.8-9s1.3-6.5 3.8-9z"/>',
    "texto": '<path d="M5 7.5V5h14v2.5M12 5v14M9 19h6"/>',
    "tamanho": '<path d="M3 18 7.5 6 12 18M4.5 14.5h6M14 18l3-8 3 8M15 15.5h4"/>',
    "cor": '<path d="M12 3.5s6 6.2 6 10.5a6 6 0 0 1-12 0c0-4.3 6-10.5 6-10.5z"/>',
    "fundo": '<rect x="4" y="4" width="16" height="16" rx="2"/><path d="M4 13 13 4M7 20 20 7M14.5 20l5.5-5.5"/>',
    "contorno": '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="4"/>',
    "altura": '<path d="M12 4v16M8 8l4-4 4 4M8 16l4 4 4-4"/>',
    "buscar": '<circle cx="10.5" cy="10.5" r="6"/><path d="m15 15 5 5"/>',
    "avancar": '<path d="M5 6v12l7-6zM12.5 6v12l7-6z"/>',
    "voltar": '<path d="M19 6v12l-7-6zM11.5 6v12l-7-6z"/>',
    "creditos": '<path d="M5 6h14M7.5 10h9M5 14h14M7.5 18h9"/>',
    "pergunta": '<circle cx="12" cy="12" r="9"/><path d="M9.5 9.5a2.5 2.5 0 1 1 3.6 2.3c-.8.4-1.1.9-1.1 1.7M12 16.8v.1"/>',
    "estrela": '<path d="m12 4 2.4 5.2 5.6.6-4.2 3.8 1.2 5.6-5-2.9-5 2.9 1.2-5.6L4 9.8l5.6-.6z"/>',
    "aviso": '<path d="M12 4 21 19.5H3zM12 10v4.3M12 16.9v.1"/>',
    "olho": '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"/><circle cx="12" cy="12" r="3"/>',
    "escondido": '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12zM4.5 4l15 16"/>',
    "cadeado": '<rect x="5" y="10.5" width="14" height="10" rx="2"/><path d="M8 10.5V8a4 4 0 0 1 8 0v2.5"/>',
    "ordem": '<path d="M7 5v14M4 16l3 3 3-3M17 19V5M14 8l3-3 3 3"/>',
    "fileiras": '<rect x="3.5" y="5" width="17" height="5.5" rx="1.5"/><rect x="3.5" y="13.5" width="17" height="5.5" rx="1.5"/>',
    "filme": '<rect x="3.5" y="5" width="17" height="14" rx="2"/><path d="M8 5v14M16 5v14M3.5 12H8M16 12h4.5"/>',
    "relogio": '<circle cx="12" cy="12" r="9"/><path d="M12 7v5.3l3.5 2"/>',
    "biblioteca": '<path d="M6.5 4h11v16L12 16l-5.5 4z"/>',
    "lua": '<path d="M19.5 14.5A8 8 0 1 1 10 4.5a6.5 6.5 0 0 0 9.5 10z"/>',
    "lapis": '<path d="m5 19 1-4L16 5l3 3L9 18zM14 7l3 3"/>',
    "certo": '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
    "servidor": '<rect x="3" y="4.5" width="18" height="12" rx="2"/><path d="M8.5 20h7M12 16.5V20"/>',
    "limpar": '<path d="M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 12.5h9l1-12.5M10.5 11v5M13.5 11v5"/>',
    "opcao": '<circle cx="12" cy="12" r="7.5"/>',
    "atual": '<circle cx="12" cy="12" r="7.5"/><circle cx="12" cy="12" r="3" fill="#fff"/>',
}
ICONS.update({f"it_{name}": (OWN, drawing, None, 56) for name, drawing in OPTIONS.items()})
COLUMNS = 10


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
    page = "<!DOCTYPE html><meta charset=utf-8><style>body{margin:0;width:960px;display:flex;flex-wrap:wrap}div{flex:none;width:96px;height:96px;border-radius:20px;display:grid;place-items:center}span{display:block}svg{display:block;width:100%;height:100%}.cor *{fill:var(--cor)}</style>"
    with tempfile.TemporaryDirectory() as temp:
        temp = Path(temp)
        (temp / "folha.html").write_text(page + "".join(map(tile, ICONS)), "utf-8")
        subprocess.run([browser, "--headless=new", "--disable-gpu", f"--user-data-dir={temp / 'perfil'}", "--hide-scrollbars", "--default-background-color=00000000", f"--force-device-scale-factor={SHARP}",
                        f"--window-size={SIZE * COLUMNS},{SIZE * -(-len(ICONS) // COLUMNS)}", f"--screenshot={temp / 'folha.png'}", (temp / "folha.html").as_uri()], check=True, capture_output=True, timeout=60)
        sheet = Image.open(temp / "folha.png").convert("RGBA")
        sheet.load()
    side = SIZE * SHARP
    for i, name in enumerate(ICONS):
        left, top = i % COLUMNS * side, i // COLUMNS * side
        file = name if name.startswith("it_") else f"sv_{name}"
        sheet.crop((left, top, left + side, top + side)).resize((SIZE, SIZE), Image.LANCZOS).save(ROOT / f"app/images/{file}.png", optimize=True)


main()
