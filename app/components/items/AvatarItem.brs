sub init()
    m.avatar = m.top.findNode("avatar")
end sub

sub onSize()
    if m.top.width > 30 then m.avatar.size = m.top.width - 30
end sub

sub onContent()
    item = m.top.itemContent
    if item = invalid then return
    onSize()
    m.avatar.color = item.data.color
    m.avatar.name = item.data.letter
    m.avatar.uri = item.data.uri
    onFocus()
end sub

sub onFocus()
    m.avatar.level = focusLevel()
end sub

function focusLevel() as float
    if not (m.top.rowListHasFocus or m.top.gridHasFocus or m.top.listHasFocus) then return 0
    return m.top.focusPercent * m.top.rowFocusPercent
end function
