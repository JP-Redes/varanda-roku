sub init()
    for each id in ["buttons", "pace", "open"]
        m[id] = m.top.findNode(id)
    end for
    m.height = 66
    m.gap = 12
    m.list = []
    m.focused = false
    m.pace.observeField("opacity", "place")
    m.top.observeField("focusedChild", "onFocusChange")
end sub

' A lista muda com a tela aberta: o foco continua na mesma ação, se ela ainda existir.
sub onItems()
    kept = ""
    if m.list.count() > 0 then kept = m.list[m.top.at].action
    m.buttons.removeChildrenIndex(m.buttons.getChildCount(), 0)
    m.list = []
    at = m.top.at
    for each item in m.top.items
        button = m.buttons.createChild("Group")
        back = button.createChild("Poster")
        back.uri = "pkg:/images/cartao.9.png"
        back.height = m.height
        icon = button.createChild("Poster")
        icon.width = 36
        icon.height = 36
        icon.translation = [15, 15]
        icon.uri = "pkg:/images/ic_" + item.icon + ".png"
        label = button.createChild("Label")
        label.font = sharedFont("strong", 30)
        label.text = item.label
        label.height = m.height
        label.vertAlign = "center"
        label.translation = [66, 0]
        wide = 66 + label.boundingRect().width + 27
        if item.action = kept then at = m.list.count()
        m.list.push({ action: item.action, label: item.label, main: item.main = true, back: back, icon: icon, name: label, wide: wide, from: m.height, goal: m.height })
    end for
    if at >= m.list.count() then at = m.list.count() - 1
    if at < 0 then at = 0
    m.top.at = at
end sub

sub onAt()
    paint(m.sliding = true)
end sub

sub onFocusChange()
    focused = m.top.hasFocus()
    if focused = m.focused then return
    m.focused = focused
    paint(true)
end sub

sub paint(moving as boolean)
    for i = 0 to m.list.count() - 1
        button = m.list[i]
        here = m.focused and i = m.top.at
        button.from = widthNow(button)
        button.goal = m.height
        if button.main or here then button.goal = button.wide
        ink = corClara()
        button.back.blendColor = corPainel()
        if button.main then button.back.blendColor = "0x4A4D55FF"
        if here then
            button.back.blendColor = corFoco()
            ink = corTinta()
        end if
        button.icon.blendColor = ink
        button.name.color = ink
    end for
    m.open.control = "stop"
    if moving then
        m.pace.opacity = 0
        m.open.control = "start"
    else
        m.pace.opacity = 1
    end if
    place()
    if m.focused and m.list.count() > 0 then announce(m.list[m.top.at].label)
end sub

function widthNow(button as object) as float
    return button.from + (button.goal - button.from) * m.pace.opacity
end function

sub place()
    x = 0
    for i = 0 to m.list.count() - 1
        button = m.list[i]
        wide = widthNow(button)
        button.back.width = wide
        ' O nome só aparece onde já há lugar para ele.
        button.name.opacity = (wide - m.height) / (button.wide - m.height)
        button.name.visible = wide > button.wide - 40
        m.buttons.getChild(i).translation = [x, 0]
        x = x + wide + m.gap
    end for
end sub

sub announce(text as string)
    if m.voice = invalid then m.voice = CreateObject("roAudioGuide")
    if m.voice <> invalid then m.voice.Say(text, true, false)
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press or m.list.count() = 0 then return false
    if key = "left" or key = "right" then
        move = 1
        if key = "left" then move = -1
        at = m.top.at + move
        if at < 0 or at >= m.list.count() then return true
        m.sliding = true
        m.top.at = at
        m.sliding = false
        return true
    else if key = "OK" then
        m.top.chosen = m.list[m.top.at].action
        return true
    end if
    return false
end function
