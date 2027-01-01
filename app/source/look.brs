' Identidade: quase preto e branco; a cor vem das capas. O âmbar é a luz da logo: marca só o que está aceso
' (o canal favorito, a hora no guia, a barra de tempo em foco).
function corClara() as string
    return "0xFFFFFFFF"
end function

function corSuave() as string
    return "0xFFFFFFB3"
end function

function corTinta() as string
    return "0x0C0D10FF"
end function

function corLuz() as string
    return accentOr("0xFFB547FF")
end function

' O que está em foco. Branco, ou a cor de destaque que a pessoa escolheu.
function corFoco() as string
    return accentOr(corClara())
end function

function accentOr(usual as string) as string
    chosen = m.global.accent
    if chosen = invalid or chosen = "" then return usual
    return chosen
end function

' kind: display, text ou strong. As fontes do app cobrem o alfabeto latino; outras escritas usam a da Roku.
function face(kind as string, size as integer, sample = "" as string) as object
    system = needsSystemFont(sample)
    key = kind + size.toStr()
    if system then key = key + "s"
    return sharedFont(kind, size, system)
end function

' Um só nó de fonte por tipo e tamanho para o app inteiro: carregar o arquivo em cada cartão custava caro.
function sharedFont(kind as string, size as integer, system = false as boolean) as object
    key = "font_" + kind + size.toStr()
    if system then key = key + "_roku"
    if m.global.hasField(key) then return m.global[key]
    font = CreateObject("roSGNode", "Font")
    font.uri = "pkg:/fonts/" + kind + ".ttf"
    if system then
        font.uri = "font:MediumBoldSystemFont"
        if kind = "text" then font.uri = "font:MediumSystemFont"
    end if
    font.size = size
    m.global.addField(key, "node", false)
    m.global[key] = font
    return font
end function

' Nos itens de lista, o rótulo já nasce com a fonte certa: só troca quando a escrita exige a da Roku.
sub writeText(label as object, kind as string, size as integer, text as string)
    system = needsSystemFont(text)
    key = "sys_" + label.id
    if system <> (m[key] = true) then
        label.font = face(kind, size, text)
        m[key] = system
    end if
    label.text = text
end sub

function needsSystemFont(text as string) as boolean
    if text = "" then return false
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(text)
    for each value in bytes
        if (value >= 206 and value <= 225) or (value >= 227 and value <= 237) then return true
    end for
    return false
end function

function corBase() as string
    return "0x0C0D10FF"
end function

' Fundo dos botões e dos painéis que ficam sobre imagem ou vídeo.
function corPainel() as string
    return "0x2D2F34FF"
end function

' Fundo dos itens de lista e dos cartões.
function corCartao() as string
    return "0x212328FF"
end function

' Letra legível sobre uma cor "#RRGGBB": branca, ou grafite quando o branco não chega a 3:1.
function inkFor(hex as string) as string
    if Left(hex, 1) <> "#" or Len(hex) < 7 then return corClara()
    bytes = CreateObject("roByteArray")
    bytes.FromHexString(Mid(hex, 2, 6))
    weights = [0.2126, 0.7152, 0.0722]
    light = 0.0
    for i = 0 to 2
        part = bytes[i] / 255
        if part <= 0.03928 then part = part / 12.92 else part = ((part + 0.055) / 1.055) ^ 2.4
        light = light + weights[i] * part
    end for
    if 1.05 / (light + 0.05) < 3 then return corTinta()
    return corClara()
end function

' Escala do app: 27 nota, 30 texto, 36 rótulo, 54, 75 e 96 títulos. tests/run.js recusa outros tamanhos.
' Título comprido desce um degrau.
function headlineSize(text as string, large as integer) as integer
    if Len(text) <= 22 then return large
    if large = 96 and Len(text) <= 38 then return 75
    return 54
end function

' Cartão em foco: cresce até "growth" px na largura, a partir do centro, dentro da margem da célula
' (a Roku corta o que passa dela). Mudança brusca, como a volta do menu, vira uma animação curta.
sub swell(level as float, growth as integer)
    width = m.w
    if width = invalid then return
    size = 1 + growth * level / width
    if Abs(size - m.body.scale[0]) * width < growth * 0.5 then
        if m.pop <> invalid then m.pop.control = "stop"
        m.body.scale = [size, size]
        m.ring.opacity = level
        return
    end if
    if m.pop = invalid then
        m.pop = m.top.createChild("Animation")
        m.pop.duration = 0.22
        m.pop.easeFunction = "outCubic"
        m.popSize = m.pop.createChild("Vector2DFieldInterpolator")
        m.popSize.key = [0, 1]
        m.popSize.fieldToInterp = "body.scale"
        m.popRing = m.pop.createChild("FloatFieldInterpolator")
        m.popRing.key = [0, 1]
        m.popRing.fieldToInterp = "ring.opacity"
    end if
    m.pop.control = "stop"
    m.popSize.keyValue = [m.body.scale, [size, size]]
    m.popRing.keyValue = [m.ring.opacity, level]
    m.pop.control = "start"
end sub

' ---- Capas com os cantos cortados ----
' A máscara (MaskGroup) recorta de verdade: há imagem atrás dos cartões, e um canto pintado apareceria. Ela é medida em
' pontos da TV e não segue uma escala; por isso a capa em foco cresce pelo tamanho das peças, em stretch() de cada cartão.

sub cutCorners(width as integer, height as integer)
    if m.dots = invalid then m.dots = CreateObject("roDeviceInfo").GetUIResolution().height / 1080
    shape = "capa"
    if width > height * 1.3 then
        shape = "larga"
    else if width > height * 0.85 then
        shape = "quadrada"
    end if
    m.mask.maskUri = "pkg:/images/corte_" + shape + ".png"
end sub

' O retângulo da capa com o foco em "level" (0 a 1): até "growth" px mais larga, sem sair do centro.
function spreadOf(level as float, growth as integer) as object
    width = m.w + growth * level
    height = m.h * width / m.w
    return { x: (m.w - width) / 2, y: (m.h - height) / 2, w: width, h: height }
end function

sub placeCut(spot as object)
    m.mask.translation = [spot.x, spot.y]
    m.mask.maskSize = [spot.w * m.dots, spot.h * m.dots]
end sub

' Mudança brusca de foco, como a volta do menu, vira uma animação curta.
sub widen(level as float)
    if Abs(level - m.pulse.opacity) < 0.5 then
        if m.pop <> invalid then m.pop.control = "stop"
        m.pulse.opacity = level
        return
    end if
    if m.pop = invalid then
        m.pop = m.top.createChild("Animation")
        m.pop.duration = 0.22
        m.pop.easeFunction = "outCubic"
        m.popLevel = m.pop.createChild("FloatFieldInterpolator")
        m.popLevel.key = [0, 1]
        m.popLevel.fieldToInterp = "pulse.opacity"
    end if
    m.pop.control = "stop"
    m.popLevel.keyValue = [m.pulse.opacity, level]
    m.pop.control = "start"
end sub

' Fundo da inicial de quem não tem logo: o mesmo nome tem sempre a mesma cor.
function letterColor(name as string) as string
    colors = ["0x8E3B46FF", "0x2F6F73FF", "0x5B4B9AFF", "0x3F6B3CFF", "0x9A5B22FF", "0x2F5C9AFF"]
    total = 0
    for i = 1 to Len(name)
        total = total + Asc(Mid(name, i, 1)) * i
    end for
    return colors[total mod colors.count()]
end function
