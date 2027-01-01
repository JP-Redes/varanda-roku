"""Gera a marca Varanda e as imagens do app (requer Pillow)."""
import math
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT, BRAND = ROOT / "app" / "images", ROOT / "marca"
WHITE, BASE, TILE, LIGHT = (255, 255, 255), (12, 13, 16), (26, 29, 36), (255, 181, 71)
GREY = (107, 110, 118)
S = 4
# A logo em uma grade de 100: dois traços que formam o V e a luz acesa em cima. Gira em torno de TURN.
ARMS, STROKE, LAMP, TURN = (((17, 34), (50, 81)), ((83, 34), (50, 81))), 17, (50, 29, 12), (50, 52)
VIEW = (8, 16.5, 92, 90)  # o que a logo ocupa na grade
TITLE = ROOT / "servidor" / "desktop" / "titulo.ttf"


def solid(mask, color=WHITE):
    image = Image.new("RGBA", mask.size, (*color, 0))
    image.putalpha(mask)
    return image


def drawing(width, height, unit, left, top, paint):
    """Máscara em que paint(line, circle) usa as medidas da grade; (left, top) é o canto dela."""
    k = 16 if width < 64 else S
    mask = Image.new("L", (round(width * k), round(height * k)), 0)
    draw = ImageDraw.Draw(mask)

    def circle(x, y, r, fill=255):
        x, y, r = (x - left) * unit * k, (y - top) * unit * k, r * unit * k
        draw.ellipse((x - r, y - r, x + r, y + r), fill=fill)

    def line(a, b, stroke):
        dx, dy = b[0] - a[0], b[1] - a[1]
        size = math.hypot(dx, dy)
        nx, ny = -dy / size * stroke / 2, dx / size * stroke / 2
        draw.polygon([((x - left) * unit * k, (y - top) * unit * k) for x, y in ((a[0] + nx, a[1] + ny), (b[0] + nx, b[1] + ny), (b[0] - nx, b[1] - ny), (a[0] - nx, a[1] - ny))], fill=255)
        circle(*a, stroke / 2)
        circle(*b, stroke / 2)

    paint(line, circle)
    return mask.resize((round(width), round(height)), Image.LANCZOS)


def arms(line, circle):
    for a, b in ARMS:
        line(a, b, STROKE)


def symbol_box(width, height, unit, left, top, color=WHITE, light=LIGHT):
    image = solid(drawing(width, height, unit, left, top, arms), color)
    lamp = solid(drawing(width, height, unit, left, top, lambda line, circle: circle(*LAMP)), light)
    return Image.alpha_composite(image, lamp)


def symbol(width, color=WHITE):
    """Só a logo, sem margem."""
    unit = width / (VIEW[2] - VIEW[0])
    return symbol_box(width, round((VIEW[3] - VIEW[1]) * unit), unit, VIEW[0], VIEW[1], color)


def app_icon(width, height, share=0.62, radius=0.0):
    """Ícone dos apps: a logo no quadro escuro."""
    k = 16 if width < 64 else S
    mask = Image.new("L", (width * k, height * k), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, width * k - 1, height * k - 1), radius * width * k, fill=255)
    image = solid(mask.resize((width, height), Image.LANCZOS), TILE)
    unit = min(width, height) * share / 84
    mark = symbol_box(width, height, unit, 50 - width / unit / 2, 53.25 - height / unit / 2)
    return Image.alpha_composite(image, mark)


def wordmark(size, color=WHITE):
    font = ImageFont.truetype(str(TITLE), size * S)
    box = font.getbbox("Varanda", anchor="ls")
    mask = Image.new("L", (box[2] + S, box[3] - box[1] + 2 * S), 0)
    ImageDraw.Draw(mask).text((0, S - box[1]), "Varanda", font=font, fill=255, anchor="ls")
    return solid(mask.resize((round(mask.width / S), round(mask.height / S)), Image.LANCZOS), color)


def lockup(size, color=WHITE):
    """Logo e nome lado a lado, com o nome em letras de "size"."""
    mark, name = symbol(round(size * 1.05), color), wordmark(size, color)
    gap, height = round(size * 0.4), max(mark.height, name.height)
    image = Image.new("RGBA", (mark.width + gap + name.width, height), (*color, 0))
    image.alpha_composite(mark, (0, (height - mark.height) // 2))
    image.alpha_composite(name, (mark.width + gap, (height - name.height) // 2))
    return image


def notice(name, broken):
    """Desenho dos avisos: a logo no quadro. No erro, a luz caiu e se apagou."""
    n = 300
    unit = n / 150
    mask = Image.new("L", (n * S, n * S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, n * S - 1, n * S - 1), 24 * unit * S, fill=255)
    image = solid(mask.resize((n, n), Image.LANCZOS), TILE)
    if broken:
        image = Image.alpha_composite(image, solid(drawing(n, n, unit, -25, -25, arms), GREY))
        ring = drawing(n, n, unit, -25, -25, lambda line, circle: (circle(94, 78, 12), circle(94, 78, 9, 0)))
        image = Image.alpha_composite(image, solid(ring, LIGHT))
    else:
        image = Image.alpha_composite(image, symbol_box(n, n, unit, -25, -25))
    image.save(OUT / name)


def nine(name, radius, size=64, stroke=0, corners=False, pad=0):
    """Imagem que estica. corners: só o que fica fora dos cantos. pad: borda vazia, para girar sem serrilhar."""
    n = size * S
    mask = Image.new("L", (n, n), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, n - 1, n - 1), radius * S, fill=255)
    if stroke:
        draw.rounded_rectangle((stroke * S, stroke * S, n - 1 - stroke * S, n - 1 - stroke * S), (radius - stroke) * S, fill=0)
    if corners:
        mask = ImageChops.invert(mask)
    full = size + 2 * pad
    image = Image.new("RGBA", (full + 2, full + 2), (255, 255, 255, 0))
    image.paste(solid(mask.resize((size, size), Image.LANCZOS)), (1 + pad, 1 + pad))
    for i in range(radius + pad + 1, full + 1 - radius - pad):
        image.putpixel((i, 0), (0, 0, 0, 255))
        image.putpixel((0, i), (0, 0, 0, 255))
    image.save(OUT / name)


def cut(name, width, height, radius):
    """Máscara que corta os cantos de uma capa: a parte branca é a que aparece."""
    mask = Image.new("L", (width * S, height * S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, width * S - 1, height * S - 1), radius * S, fill=255)
    solid(mask.resize((width, height), Image.LANCZOS)).save(OUT / name)


def veil(name, width, height, alpha):
    image = Image.new("RGBA", (width, height))
    for y in range(height):
        for x in range(width):
            image.putpixel((x, y), (255, 255, 255, round(255 * min(1.0, max(0.0, alpha(x / (width - 1), y / (height - 1)))))))
    image.save(OUT / name)


def smooth(t):
    t = min(1.0, max(0.0, t))
    return t * t * (3 - 2 * t)


def icon(name, paint):
    """Ícones em grade de 48, traço de 4, pontas redondas."""
    k = 2 * S
    mask = Image.new("L", (48 * k, 48 * k), 0)
    draw = ImageDraw.Draw(mask)

    def line(points, width=4, fill=255):
        points = [(x * k, y * k) for x, y in points]
        draw.line(points, fill=fill, width=width * k, joint="curve")
        for x, y in points:
            r = width * k / 2
            draw.ellipse((x - r, y - r, x + r, y + r), fill=fill)

    def box(x0, y0, x1, y1, radius=2, width=0):
        if width:
            draw.rounded_rectangle((x0 * k, y0 * k, x1 * k, y1 * k), radius * k, outline=255, width=width * k)
        else:
            draw.rounded_rectangle((x0 * k, y0 * k, x1 * k, y1 * k), radius * k, fill=255)

    def solid_shape(points, soften=3):
        draw.polygon([(x * k, y * k) for x, y in points], fill=255)
        line([*points, points[0]], soften)

    def text(value, x, y, size):
        font = ImageFont.truetype(str(ROOT / "app/fonts/display.ttf"), size * k)
        draw.text((x * k, y * k), value, font=font, fill=255, anchor="mm")

    paint(line, box, solid_shape, text, draw, k)
    solid(mask.resize((96, 96), Image.LANCZOS)).save(OUT / f"ic_{name}.png")


def skip(forward):
    def paint(line, box, shape, text, draw, k):
        arc = [(24 + 17 * math.sin(math.radians(a)) * (1 if forward else -1), 26 - 17 * math.cos(math.radians(a))) for a in range(-300, 1, 6)]
        line(arc)
        side = 1 if forward else -1
        line([(24 - side * 1 + side * 0, 3), (24 + side * 6, 9), (24 - side * 1, 15)])
        text("10", 24, 27, 15)
    return paint



def gear(line, box, shape, text, d, k):
    points = []
    for tooth in range(8):
        for turn, r in ((-13, 14.5), (-9, 20), (9, 20), (13, 14.5)):
            a = math.radians(tooth * 45 + turn)
            points.append((24 + r * math.sin(a), 24 - r * math.cos(a)))
    shape(points, 2)
    d.ellipse((17 * k, 17 * k, 31 * k, 31 * k), fill=0)


ICONS = {
    "play": lambda line, box, shape, text, d, k: shape([(15, 9), (15, 39), (39, 24)]),
    "pausa": lambda line, box, shape, text, d, k: (box(12, 8, 20, 40), box(28, 8, 36, 40)),
    "proximo": lambda line, box, shape, text, d, k: (shape([(10, 10), (10, 38), (31, 24)]), box(35, 8, 40, 40)),
    "anterior": lambda line, box, shape, text, d, k: (shape([(38, 10), (38, 38), (17, 24)]), box(8, 8, 13, 40)),
    "volta10": skip(False),
    "avanca10": skip(True),
    "legendas": lambda line, box, shape, text, d, k: (box(4, 9, 44, 39, 6, 4), line([(12, 24), (20, 24)]), line([(27, 24), (36, 24)]), line([(12, 31), (27, 31)]), line([(34, 31), (36, 31)])),
    "fontes": lambda line, box, shape, text, d, k: (line([(7, 16), (40, 16)]), line([(32, 8), (40, 16), (32, 24)]), line([(41, 33), (8, 33)]), line([(16, 25), (8, 33), (16, 41)])),
    "episodios": lambda line, box, shape, text, d, k: (box(5, 19, 43, 42, 4, 4), line([(10, 12), (38, 12)]), line([(16, 5), (32, 5)]), shape([(21, 26), (21, 35), (28, 30.5)], 2)),
    "visto": lambda line, box, shape, text, d, k: line([(11, 25), (20, 34), (37, 15)], 6),
    "junto": lambda line, box, shape, text, d, k: (box(5, 6, 43, 28, 4, 4), [(d.ellipse(((x - 5) * k, 24 * k, (x + 5) * k, 34 * k), fill=255), line([(x - 6, 42), (x - 4, 39), (x + 4, 39), (x + 6, 42)])) for x in (15, 33)]),
    "mais": lambda line, box, shape, text, d, k: (line([(24, 9), (24, 39)]), line([(9, 24), (39, 24)])),
    "filmes": lambda line, box, shape, text, d, k: (box(5, 8, 43, 40, 4, 4), line([(14, 10), (14, 38)]), line([(34, 10), (34, 38)]), line([(7, 24), (14, 24)]), line([(34, 24), (41, 24)])),
    "biblioteca": lambda line, box, shape, text, d, k: line([(12, 7), (36, 7), (36, 41), (24, 31), (12, 41), (12, 7)]),
    "salvo": lambda line, box, shape, text, d, k: shape([(12, 7), (36, 7), (36, 41), (24, 31), (12, 41)], 4),
    "aleatorio": lambda line, box, shape, text, d, k: (line([(6, 14), (13, 14), (30, 34), (41, 34)]), line([(6, 34), (13, 34), (18, 28)]), line([(25, 20), (30, 14), (41, 14)]), line([(35, 8), (41, 14), (35, 20)]), line([(35, 28), (41, 34), (35, 40)])),
    "comentarios": lambda line, box, shape, text, d, k: (line([(9, 8), (39, 8), (42, 11), (42, 30), (39, 33), (23, 33), (14, 41), (14, 33), (9, 33), (6, 30), (6, 11), (9, 8)]), line([(15, 17), (33, 17)], 3), line([(15, 25), (27, 25)], 3)),
    "tirar": lambda line, box, shape, text, d, k: (d.ellipse((5 * k, 5 * k, 43 * k, 43 * k), outline=255, width=4 * k), line([(17, 17), (31, 31)]), line([(31, 17), (17, 31)])),
    "repetir": lambda line, box, shape, text, d, k: (line([(24 + 16 * math.sin(math.radians(a)), 25 - 16 * math.cos(math.radians(a))) for a in range(30, 331, 6)]), line([(33, 3), (33, 12), (42, 12)])),
    "ajustes": gear,
    "estrela": lambda line, box, shape, text, d, k: shape([(24 + r * math.sin(math.radians(a)), 25 - r * math.cos(math.radians(a))) for a, r in ((i * 36, 20 if i % 2 == 0 else 9) for i in range(10))], 2),
}


OUT.mkdir(exist_ok=True)
BRAND.mkdir(exist_ok=True)
for name, w, h in (("icon_fhd", 540, 405), ("icon_hd", 290, 218)):
    app_icon(w, h).save(OUT / f"{name}.png")
sizes = [256, 128, 64, 48, 40, 32, 24, 20, 16]
# Pequena, a logo precisa de mais do quadro para o V não fechar.
windows = [app_icon(n, n, 0.62 if n > 48 else 0.74, 0.24) for n in sizes]
windows[0].save(ROOT / "servidor/desktop/icone.ico", sizes=[(n, n) for n in sizes], append_images=windows[1:])
for name, w, h in (("splash_fhd", 1920, 1080), ("splash_hd", 1280, 720)):
    Image.new("RGB", (w, h), BASE).save(OUT / f"{name}.png")

# Abertura: na tela, a grade da logo vale 3,6 px (MainScene.xml tem as posições).
nine("braco.9.png", 30, size=62, pad=2)
wordmark(240).save(OUT / "nome.png")
lockup(37).save(OUT / "logo_menu.png")
lockup(54).save(OUT / "logo.png")
# Espera: o V gira em torno do centro da imagem, que é o ponto de giro da logo.
solid(drawing(132, 132, 1.2, TURN[0] - 55, TURN[1] - 55, arms)).save(OUT / "espera_v.png")
solid(drawing(48, 48, 1, 0, 0, lambda line, circle: circle(24, 24, 23))).save(OUT / "ponto.png")
notice("aviso_vazio.png", False)
notice("aviso_erro.png", True)

nine("cartao.9.png", 12)
nine("anel.9.png", 17, stroke=5)
nine("quadro.9.png", 20)
nine("quadro_anel.9.png", 25, stroke=5)
nine("quadro_cantos.9.png", 20, corners=True)
nine("barra.9.png", 4, size=12)
nine("etiqueta.9.png", 8, size=24)
cut("corte_capa.png", 272, 384, 12)
# Ícones de serviços e addons: todos com a mesma forma.
cut("corte_icone.png", 96, 96, 21)
cut("corte_larga.png", 520, 292, 12)
cut("corte_quadrada.png", 384, 384, 12)


def shade(u, v):
    """Fundo do Início: escuro à esquerda e embaixo, com a capa livre à direita."""
    side = 0.94 - 0.28 * u / 0.32 if u < 0.32 else 0.05 + 0.61 * smooth((0.62 - u) / 0.30)
    top = 0.55 * smooth(1 - v / 0.2)
    foot = 0.88 * smooth((v - 0.42) / 0.40) if v < 0.82 else 0.88 + 0.12 * (v - 0.82) / 0.18
    return 1 - (1 - side) * (1 - top) * (1 - foot)


veil("shade.png", 320, 180, shade)
veil("shade_player.png", 16, 180, lambda u, v: 0.75 * smooth(1 - v / 0.28) + 0.92 * smooth((v - 0.5) / 0.4))
veil("topo.png", 4, 128, lambda u, v: 0.88 * smooth(1 - v))
veil("sombra.png", 4, 128, lambda u, v: 0.94 * smooth(v * 1.25))


def disc(name, inner=0):
    n = 240 * S
    mask = Image.new("L", (n, n), 0)
    draw = ImageDraw.Draw(mask)
    draw.ellipse((0, 0, n - 1, n - 1), fill=255)
    if inner:
        draw.ellipse((inner * S, inner * S, n - 1 - inner * S, n - 1 - inner * S), fill=0)
    solid(mask.resize((240, 240), Image.LANCZOS)).save(OUT / name)


disc("disco.png")
disc("argola.png", inner=19)
for name, paint in ICONS.items():
    icon(name, paint)

app_icon(1024, 768).save(BRAND / "icone.png")
lockup(240, WHITE).save(BRAND / "logo-claro.png")
lockup(240, BASE).save(BRAND / "logo-escuro.png")
for name, color in (("claro", WHITE), ("escuro", BASE)):
    lines = "".join("M%d %dL%d %d" % (*a, *b) for a, b in ARMS)
    (BRAND / f"simbolo-{name}.svg").write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="8 16.5 84 73.5"><path fill="none" stroke="#%02X%02X%02X" stroke-width="%d" stroke-linecap="round" d="%s"/><circle cx="%d" cy="%d" r="%d" fill="#%02X%02X%02X"/></svg>' % (*color, STROKE, lines, *LAMP, *LIGHT),
        encoding="utf-8")
