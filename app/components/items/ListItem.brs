sub init()
    for each id in ["back", "glow", "title", "detail", "badge", "mark", "section", "body", "icon", "iconBack", "letter", "cut"]
        m[id] = m.top.findNode(id)
    end for
    m.title.font = sharedFont("strong", 36)
    m.detail.font = sharedFont("text", 27)
    m.badge.font = sharedFont("strong", 27)
    m.mark.font = sharedFont("strong", 36)
    m.section.font = sharedFont("strong", 27)
    m.letter.font = sharedFont("strong", 36)
    m.icon.observeField("loadStatus", "showIcon")
end sub

sub onContent()
    item = m.top.itemContent
    if item = invalid then return
    writeText(m.title, "strong", 36, item.title)
    writeText(m.detail, "text", 27, item.detail)
    m.badge.text = item.badge
    ' Só a lista de fontes tem a coluna da qualidade.
    m.marked = item.hasField("mark")
    m.mark.visible = m.marked
    if m.marked then m.mark.text = item.mark
    onSize()
    onFocus()
end sub

sub onSize()
    item = m.top.itemContent
    w = m.top.width
    h = m.top.height
    if item = invalid or w = 0 or h = 0 then return
    ' O primeiro item do grupo traz o título dele em cima, fora do cartão.
    titled = item.hasField("section") and item.section <> ""
    m.section.visible = titled
    m.body.translation = [0, 0]
    if titled then
        m.section.text = item.section
        m.section.width = w
        m.body.translation = [0, 51]
        h = h - 51
    end if
    for each node in [m.back, m.glow]
        node.width = w
        node.height = h
    end for
    badgeWidth = 0
    if item.badge <> "" then
        m.badge.width = 0
        badgeWidth = m.badge.boundingRect().width + 3
        if badgeWidth > w * 0.45 then badgeWidth = Int(w * 0.45)
    end if
    m.badge.width = badgeWidth
    m.badge.translation = [w - badgeWidth - 36, 24]
    m.badge.height = 0
    left = 36
    if m.marked = true then left = 180
    ' O ícone do serviço ou o logo do addon. O fundo mantém visível um logo claro no cartão em foco.
    m.pictured = item.hasField("icon")
    if m.pictured then
        size = 51
        if h > 120 then size = 72
        for each node in [m.icon, m.iconBack, m.letter]
            node.width = size
            node.height = size
        end for
        if m.dots = invalid then m.dots = CreateObject("roDeviceInfo").GetUIResolution().height / 1080
        m.cut.translation = [27, Int((h - size) / 2)]
        m.cut.maskSize = [size * m.dots, size * m.dots]
        m.icon.loadWidth = size
        m.icon.loadHeight = size
        if m.icons <> item.icon then
            m.icons = item.icon
            m.nextIcons = item.icon.Split(" ")
            m.icon.uri = m.nextIcons.Shift()
        end if
        left = 27 + size + 24
    end if
    showIcon()
    m.mark.height = h
    m.mark.vertAlign = "center"
    m.title.width = w - badgeWidth - 42 - left
    if item.detail = "" then
        m.badge.vertAlign = "center"
        m.title.height = h
        m.title.vertAlign = "center"
        m.title.translation = [left, 0]
        m.badge.translation = [w - badgeWidth - 36, 0]
        m.badge.height = h
    else
        m.title.height = 0
        m.title.vertAlign = "top"
        m.badge.vertAlign = "top"
        ' O detalhe pode ter uma linha ou duas: o conjunto fica no meio do cartão.
        m.detail.width = w - 36 - left
        m.detail.height = 0
        used = 48 + m.detail.boundingRect().height
        top = Int((h - used) / 2)
        if top < 18 then top = 18
        m.title.translation = [left, top]
        m.detail.translation = [left, top + 48]
        m.detail.height = h - top - 60
        m.badge.translation = [w - badgeWidth - 36, top + 6]
    end if
end sub

' O logo pode ter um segundo endereço. Sem nenhum que abra, a inicial do nome em uma cor própria.
sub showIcon()
    item = m.top.itemContent
    m.icon.visible = m.pictured = true
    m.cut.visible = m.icon.visible
    m.letter.visible = false
    if item = invalid or not m.icon.visible then return
    m.iconBack.blendColor = "0x3A3D47FF"
    if m.icon.uri <> "" and m.icon.loadStatus <> "failed" then return
    if m.nextIcons.count() > 0 then
        m.icon.uri = m.nextIcons.Shift()
        return
    end if
    m.icon.visible = false
    m.letter.visible = true
    m.letter.text = UCase(Left(item.title, 1))
    m.iconBack.blendColor = letterColor(item.title)
end sub

sub onFocus()
    item = m.top.itemContent
    if item = invalid then return
    level = focusLevel()
    m.glow.opacity = level
    m.glow.blendColor = corFoco()
    if level > 0.5 then
        m.title.color = corTinta()
        m.detail.color = "0x0C0D10D9"
        m.badge.color = "0x0C0D10CC"
        m.mark.color = corTinta()
    else
        m.title.color = corClara()
        if item.dim then m.title.color = corSuave()
        m.detail.color = corSuave()
        m.badge.color = "0xFFFFFFD9"
        m.mark.color = m.title.color
    end if
end sub

function focusLevel() as float
    if not (m.top.rowListHasFocus or m.top.gridHasFocus or m.top.listHasFocus) then return 0
    return m.top.focusPercent * m.top.rowFocusPercent
end function
