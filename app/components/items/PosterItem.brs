sub init()
    for each id in ["body", "ring", "back", "name", "art", "corners"]
        m[id] = m.top.findNode(id)
    end for
    m.name.font = sharedFont("strong", 27)
    m.art.observeField("loadStatus", "onArt")
end sub

sub onSize()
    ' A margem da célula é a folga para o cartão em foco crescer sem cobrir o vizinho.
    w = m.top.width - 24
    h = m.top.height - 36
    if w <= 0 or h <= 0 or (w = m.w and h = m.h) then return
    m.w = w
    m.h = h
    m.body.scaleRotateCenter = [w / 2, h / 2]
    m.ring.width = w + 10
    m.ring.height = h + 10
    ' O recorte passa 1 px da capa para não sobrar fio de cor na borda.
    m.corners.width = w + 2
    m.corners.height = h + 2
    m.back.width = w
    m.back.height = h
    m.name.width = w - 30
    m.name.height = h - 30
    m.art.loadWidth = w * 1.07
    m.art.loadHeight = h * 1.07
    m.art.width = w
    m.art.height = h
    if m.extra <> invalid then placeExtra()
end sub

sub onContent()
    item = m.top.itemContent
    if item = invalid then return
    ' A lista reaproveita os cartões: larga o item anterior antes de seguir o novo.
    if m.followed <> invalid then m.followed.unobserveFieldScoped("caption")
    m.followed = invalid
    if item.hasField("caption") then
        item.observeFieldScoped("caption", "onCaption")
        m.followed = item
    end if
    onSize()
    m.name.visible = true
    m.back.visible = true
    writeText(m.name, "strong", 27, item.title)
    m.art.uri = item.hdPosterUrl
    hasExtra = item.hasField("caption") and item.caption <> ""
    if hasExtra then showExtra(item)
    ' A legenda já diz o nome: ele não se repete no meio enquanto a capa não chega.
    if hasExtra and item.caption = item.title then m.name.text = ""
    if m.extra <> invalid then
        m.extra.visible = hasExtra
        m.words.visible = hasExtra
    end if
    onArt()
    onFocus()
end sub

' Com a capa carregada, o nome e o fundo por baixo dela deixam de ser desenhados.
sub onArt()
    if m.art.loadStatus <> "ready" or m.art.uri = "" then return
    m.name.visible = false
    m.back.visible = false
end sub

' Legenda, tempo restante e barra existem só em "Continuar assistindo": os outros cartões não pagam por elas.
sub showExtra(item as object)
    if m.extra = invalid then
        m.extra = CreateObject("roSGNode", "Group")
        ' Abaixo do recorte dos cantos e do anel.
        m.body.insertChild(m.extra, m.body.getChildCount() - 2)
        m.strip = m.extra.createChild("Poster")
        m.strip.uri = "pkg:/images/sombra.png"
        m.strip.blendColor = corBase()
        ' As letras ficam fora do que cresce: ampliadas, sairiam serrilhadas.
        m.words = m.top.createChild("Group")
        m.words.translation = m.body.translation
        m.caption = m.words.createChild("Label")
        m.caption.id = "caption"
        m.caption.font = sharedFont("strong", 27)
        m.left = m.words.createChild("Label")
        m.left.font = sharedFont("text", 27)
        m.left.color = "0xFFFFFFD9"
        m.track = m.extra.createChild("Poster")
        m.track.uri = "pkg:/images/barra.9.png"
        m.track.height = 9
        m.track.blendColor = "0xFFFFFF5C"
        m.bar = m.extra.createChild("Poster")
        m.bar.uri = "pkg:/images/barra.9.png"
        m.bar.height = 9
        m.bar.blendColor = corClara()
        placeExtra()
    end if
    writeText(m.caption, "strong", 27, item.caption)
    m.left.text = ""
    if item.hasField("left") then m.left.text = item.left
    m.track.visible = item.progress > 0
    m.bar.visible = item.progress > 0
    m.bar.width = (m.w - 36) * item.progress
    if m.bar.width < 12 then m.bar.width = 12
end sub

sub placeExtra()
    m.strip.width = m.w
    m.strip.height = 180
    m.strip.translation = [0, m.h - 180]
    m.caption.width = m.w - 36
    m.caption.translation = [18, m.h - 102]
    m.left.width = m.w - 36
    m.left.translation = [18, m.h - 64]
    m.track.width = m.w - 36
    m.track.translation = [18, m.h - 24]
    m.bar.translation = [18, m.h - 24]
end sub

sub onCaption()
    if m.extra <> invalid and m.followed <> invalid then writeText(m.caption, "strong", 27, m.followed.caption)
end sub

sub onFocus()
    level = focusLevel()
    if level = m.level then return
    m.level = level
    swell(level, 18)
end sub

function focusLevel() as float
    if not (m.top.rowListHasFocus or m.top.gridHasFocus or m.top.listHasFocus) then return 0
    return m.top.focusPercent * m.top.rowFocusPercent
end function
