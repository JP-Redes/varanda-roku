sub init()
    for each id in ["body", "ring", "back", "art", "tag", "tagBack", "tagText", "name", "seen", "track", "bar", "strip", "mask", "pulse"]
        m[id] = m.top.findNode(id)
    end for
    m.tagText.font = sharedFont("strong", 27)
    m.name.font = sharedFont("strong", 27)
    m.pulse.observeField("opacity", "stretch")
end sub

sub onSize()
    w = m.top.width - 24
    h = Int(w * 9 / 16)
    if w <= 0 or w = m.w then return
    m.w = w
    m.h = h
    cutCorners(w, h)
    if m.veiled <> true then
        m.art.loadWidth = w * 1.08
        m.art.loadHeight = h * 1.08
    end if
    m.seen.translation = [w - 60, 12]
    m.track.width = w - 40
    m.track.translation = [20, h - 24]
    m.bar.translation = [20, h - 24]
    ' As letras ficam fora do que cresce: ampliadas, sairiam serrilhadas.
    m.name.width = w - 40
    m.name.height = 36
    stretch()
end sub

sub stretch()
    if m.w = invalid then return
    spot = spreadOf(m.pulse.opacity, 18)
    placeCut(spot)
    for each node in [m.back, m.art]
        node.width = spot.w
        node.height = spot.h
    end for
    m.strip.width = spot.w
    m.strip.translation = [0, spot.h - 150]
    m.ring.translation = [spot.x - 5, spot.y - 5]
    m.ring.width = spot.w + 10
    m.ring.height = spot.h + 10
    m.ring.opacity = m.pulse.opacity
end sub

sub onContent()
    item = m.top.itemContent
    if item = invalid then return
    onSize()
    ' Imagem pedida em poucos pontos: esticada, ela vira um borrão.
    veiled = item.hasField("veil") and item.veil
    if veiled <> (m.veiled = true) then
        m.veiled = veiled
        m.art.uri = ""
        m.art.loadWidth = m.w * 1.08
        m.art.loadHeight = m.h * 1.08
        if veiled then
            m.art.loadWidth = 16
            m.art.loadHeight = 9
        end if
    end if
    m.art.uri = item.thumb
    writeText(m.name, "strong", 27, item.title)
    m.tag.visible = item.badge <> ""
    m.tagText.text = item.badge
    m.tagBack.width = m.tagText.boundingRect().width + 30
    m.seen.visible = item.seen
    m.track.visible = item.progress > 0
    m.bar.visible = item.progress > 0
    m.bar.blendColor = corFoco()
    ' O nome sobe quando há barra de progresso embaixo dele.
    lift = 24
    if m.track.visible then lift = 42
    m.name.translation = [32, m.top.height - 54 - lift]
    m.bar.width = (m.w - 40) * item.progress
    if m.bar.width < 12 then m.bar.width = 12
    m.art.opacity = 1
    if item.dim then m.art.opacity = 0.62
    onFocus()
end sub

sub onFocus()
    level = focusLevel()
    if level = m.level then return
    m.level = level
    m.ring.blendColor = corFoco()
    widen(level)
end sub

function focusLevel() as float
    if not (m.top.rowListHasFocus or m.top.gridHasFocus or m.top.listHasFocus) then return 0
    return m.top.focusPercent * m.top.rowFocusPercent
end function
