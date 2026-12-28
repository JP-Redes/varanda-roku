sub init()
    for each id in ["back", "glow", "name", "icon"]
        m[id] = m.top.findNode(id)
    end for
    m.name.font = sharedFont("strong", 30)
end sub

sub onSize()
    for each node in [m.back, m.glow]
        node.width = m.top.width
        node.height = m.top.height
    end for
    m.name.width = m.top.width - 48
    m.name.height = m.top.height
    placeName()
end sub

' Ícone e nome ficam centralizados como um conjunto só.
sub placeName()
    item = m.top.itemContent
    if item = invalid then return
    m.name.horizAlign = "center"
    m.name.translation = [24, 0]
    if item.thumb = "" then return
    m.name.width = 0
    wide = m.name.boundingRect().width + 3
    if wide > m.top.width - 99 then wide = m.top.width - 99
    m.name.width = wide
    m.name.horizAlign = "left"
    left = (m.top.width - wide - 51) / 2
    m.icon.translation = [left, (m.top.height - 36) / 2]
    m.name.translation = [left + 51, 0]
end sub

sub onContent()
    if m.top.itemContent = invalid then return
    onSize()
    ' Filtro (dim) é uma pílula; botão tem os cantos dos cartões.
    shape = "pkg:/images/cartao.9.png"
    if m.top.itemContent.dim then shape = "pkg:/images/pilula.9.png"
    if m.back.uri <> shape then
        m.back.uri = shape
        m.glow.uri = shape
    end if
    m.name.text = m.top.itemContent.title
    m.icon.uri = m.top.itemContent.thumb
    placeName()
    onFocus()
end sub

sub onFocus()
    item = m.top.itemContent
    if item = invalid then return
    level = focusLevel()
    m.glow.opacity = level
    chosen = m.top.focusPercent > 0.5
    ' Fundo quase opaco: o texto não depende da imagem que está atrás.
    m.back.visible = item.kind <> "quiet"
    m.back.opacity = 0.92
    m.back.blendColor = corPainel()
    if item.dim then m.back.blendColor = corCartao()
    ' O botão principal e o filtro escolhido ficam mais claros que os outros.
    if item.kind = "main" or (item.dim and chosen) then m.back.blendColor = "0x4A4D55FF"
    if level > 0.5 then
        m.name.color = corTinta()
        m.icon.blendColor = corTinta()
        return
    end if
    m.icon.blendColor = corClara()
    if item.dim and not chosen then
        m.name.color = corSuave()
    else
        m.name.color = corClara()
    end if
end sub

function focusLevel() as float
    if not (m.top.rowListHasFocus or m.top.gridHasFocus or m.top.listHasFocus) then return 0
    return m.top.focusPercent * m.top.rowFocusPercent
end function
