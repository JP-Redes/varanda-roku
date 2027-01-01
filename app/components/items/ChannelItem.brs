' Canal: logo inteiro, sem corte, e o nome embaixo. Sem logo, o nome ocupa o cartão.
sub init()
    for each id in ["body", "ring", "back", "art", "name"]
        m[id] = m.top.findNode(id)
    end for
    m.name.font = sharedFont("strong", 27)
    m.art.observeField("loadStatus", "onArt")
end sub

sub onSize()
    w = m.top.width - 36
    h = m.top.height - 36
    if w <= 0 or h <= 0 or (w = m.w and h = m.h) then return
    m.w = w
    m.h = h
    m.body.scaleRotateCenter = [w * 0.5, h * 0.5]
    m.ring.width = w + 10
    m.ring.height = h + 10
    m.back.width = w
    m.back.height = h
    m.art.loadWidth = w - 48
    m.art.loadHeight = h - 72
    m.art.width = w - 48
    m.art.height = h - 72
    m.name.width = w - 30
    onArt()
end sub

sub onContent()
    item = m.top.itemContent
    if item = invalid then return
    onSize()
    writeText(m.name, "strong", 27, item.title)
    m.art.uri = item.hdPosterUrl
    onArt()
    onFocus()
end sub

sub onArt()
    if m.h = invalid then return
    ready = m.art.uri <> "" and m.art.loadStatus = "ready"
    m.name.wrap = not ready
    if ready then
        m.name.translation = [15, m.h - 54]
        m.name.height = 48
    else
        m.name.translation = [15, 0]
        m.name.height = m.h
    end if
end sub

sub onFocus()
    level = 0.0
    if m.top.gridHasFocus then level = m.top.focusPercent * m.top.rowFocusPercent
    if level = m.level then return
    m.level = level
    m.ring.blendColor = corFoco()
    swell(level, 15)
end sub
