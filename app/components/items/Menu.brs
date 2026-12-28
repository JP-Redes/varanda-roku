sub init()
    for each id in ["tabs", "me", "clock", "minute", "reveal"]
        m[id] = m.top.findNode(id)
    end for
    m.clock.font = face("strong", 30)
    m.entries = [
        { id: "buscar", label: txt("Buscar") }
        { id: "home", label: txt("Início") }
        { id: "movie", label: txt("Filmes") }
        { id: "series", label: txt("Séries") }
        { id: "aovivo", label: txt("TV ao vivo") }
        { id: "biblioteca", label: txt("Biblioteca") }
        { id: "ajustes", label: txt("Ajustes") }
    ]
    x = 348
    for each entry in m.entries
        group = m.tabs.createChild("Group")
        back = group.createChild("Poster")
        back.uri = "pkg:/images/pilula.9.png"
        back.height = 58
        label = group.createChild("Label")
        label.font = face("strong", 30)
        label.text = entry.label
        wide = label.boundingRect().width + 48
        back.width = wide
        label.width = wide
        label.height = 58
        label.horizAlign = "center"
        label.vertAlign = "center"
        ' Ajustes fica à direita, separado do que é para assistir.
        if entry.id = "ajustes" then
            x = 1572 - wide
            group.id = "settings"
            group.opacity = 0
            m.settings = group
        end if
        group.translation = [x, 54]
        x = x + wide + 6
    end for
    m.at = 1
    m.level = 0.0
    m.minute.observeField("fire", "refresh")
    m.top.observeField("focusedChild", "onFocusChange")
    refresh()
    m.minute.control = "start"
    paint()
end sub

' Hora e perfil em uso.
sub refresh(unused = invalid as dynamic)
    if m.clock.text <> clockAt() then m.clock.text = clockAt()
    profile = invalid
    if signedIn() then profile = currentProfile()
    key = FormatJson(profile)
    if key = m.key then return
    m.key = key
    shown = profile <> invalid
    if m.entries.peek().id = "perfil" then m.entries.pop()
    m.me.visible = shown
    if shown then
        m.entries.push({ id: "perfil", label: txt("Trocar perfil") })
        m.me.color = profile.color
        m.me.name = profile.name
        m.me.uri = profile.uri
    end if
    if m.at >= m.entries.count() then m.at = m.entries.count() - 1
    paint()
end sub

function placeOf(id as string) as integer
    for i = 0 to m.entries.count() - 1
        if m.entries[i].id = id then return i
    end for
    return 1
end function

sub onCurrent()
    m.at = placeOf(m.top.current)
    paint()
end sub

' Ao receber o foco, o menu parte da seção aberta.
sub onFocusChange()
    focused = m.top.hasFocus()
    if focused = m.focused then return
    m.focused = focused
    m.at = placeOf(m.top.current)
    paint()
end sub

sub paint()
    m.top.pointed = m.entries[m.at].id
    focused = m.focused = true
    for i = 0 to m.tabs.getChildCount() - 1
        back = m.tabs.getChild(i).getChild(0)
        label = m.tabs.getChild(i).getChild(1)
        current = m.entries[i].id = m.top.current
        here = focused and i = m.at
        back.visible = here or current
        back.blendColor = corClara()
        back.opacity = 0.17
        label.color = "0xFFFFFFC7"
        if current then label.color = corClara()
        if here then
            back.opacity = 1
            label.color = corTinta()
        end if
    end for
    ' A foto do perfil fica sempre à vista. Ajustes surge ao lado dela com o menu em uso.
    level = 0.0
    if focused or m.top.current = "ajustes" then level = 1.0
    if level <> m.level then
        m.level = level
        m.reveal.control = "stop"
        m.reveal.getChild(0).keyValue = [m.settings.opacity, level]
        m.reveal.control = "start"
    end if
    m.me.level = 0
    if focused and m.entries[m.at].id = "perfil" then m.me.level = 1
    if focused then speak(m.entries[m.at].label)
end sub

sub speak(label as string)
    if m.voice = invalid then m.voice = CreateObject("roAudioGuide")
    if m.voice <> invalid then m.voice.Say(txt("Menu. ") + label, true, false)
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "left" or key = "right" then
        move = 1
        if key = "left" then move = -1
        if m.at + move < 0 or m.at + move >= m.entries.count() then return true
        m.at = m.at + move
        paint()
        return true
    else if key = "OK" then
        m.top.chosen = m.entries[m.at].id
        return true
    end if
    return false
end function
