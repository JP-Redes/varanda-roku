sub init()
    for each id in ["glow", "art", "seen", "track", "bar", "name", "note"]
        m[id] = m.top.findNode(id)
    end for
    m.name.font = sharedFont("strong", 27)
    m.note.font = sharedFont("text", 27)
    m.seen.translation = [162, 6]
    m.track.width = 192
    m.track.translation = [12, 104]
    m.bar.translation = [12, 104]
end sub

sub onSize()
    m.glow.width = m.top.width
    m.glow.height = m.top.height
    m.name.width = m.top.width - 276
    m.note.width = m.top.width - 276
end sub

sub onContent()
    item = m.top.itemContent
    if item = invalid then return
    onSize()
    m.art.uri = item.thumb
    writeText(m.name, "strong", 27, item.title)
    m.note.text = item.badge
    m.seen.visible = item.seen
    m.art.opacity = 1
    if item.dim then m.art.opacity = 0.62
    m.track.visible = item.progress > 0
    m.bar.visible = item.progress > 0
    m.bar.width = 192 * item.progress
    if m.bar.width < 12 then m.bar.width = 12
    onFocus()
end sub

sub onFocus()
    level = focusLevel()
    if level = m.level then return
    m.level = level
    m.glow.opacity = level
    m.glow.blendColor = corFoco()
    if level > 0.5 then
        m.name.color = corTinta()
        m.note.color = "0x0C0D10CC"
    else
        m.name.color = corClara()
        m.note.color = corSuave()
    end if
end sub

function focusLevel() as float
    if not (m.top.rowListHasFocus or m.top.gridHasFocus or m.top.listHasFocus) then return 0
    return m.top.focusPercent * m.top.rowFocusPercent
end function
