sub init()
    for each id in ["tabs", "me", "clock", "minute", "here", "mark", "slide", "settings", "gear", "gearBack", "gearName", "reveal"]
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
    m.spots = []
    for each entry in m.entries
        ' Ajustes fica à direita, perto do perfil, separado do que é para assistir.
        if entry.id <> "ajustes" then
            label = m.tabs.createChild("Label")
            label.font = face("strong", 30)
            label.text = entry.label
            wide = label.boundingRect().width + 48
            label.width = wide
            label.height = 58
            label.horizAlign = "center"
            label.vertAlign = "center"
            label.translation = [x, 54]
            m.spots.push({ x: x, wide: wide })
            x = x + wide
        end if
    end for
    m.gearName.font = face("strong", 30)
    m.gearName.text = txt("Ajustes")
    m.gearWide = 56 + m.gearName.boundingRect().width + 24
    m.at = 1
    m.level = 0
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
        label = m.tabs.getChild(i)
        label.color = "0xFFFFFFC7"
        if m.entries[i].id = m.top.current then label.color = corClara()
        if focused and i = m.at then label.color = corTinta()
    end for
    paintHere(focused)
    paintMark(focused)
    paintSettings(focused and m.entries[m.at].id = "ajustes")
    m.me.level = 0
    if focused and m.entries[m.at].id = "perfil" then m.me.level = 1
    if focused then speak(m.entries[m.at].label)
end sub

' A luz da seção aberta some enquanto o foco está em cima dela.
sub paintHere(focused as boolean)
    at = -1
    for i = 0 to m.entries.count() - 1
        if m.entries[i].id = m.top.current then at = i
    end for
    m.here.visible = at >= 0 and not (focused and at = m.at)
    if not m.here.visible then return
    m.here.color = corLuz()
    if m.spots[at] <> invalid then
        m.here.width = m.spots[at].wide - 48
        m.here.translation = [m.spots[at].x + 24, 108]
    else
        ' Ajustes: a engrenagem.
        m.here.width = 34
        m.here.translation = [1526, 108]
    end if
end sub

' O destaque desliza de uma seção para a outra; ao entrar no menu, aparece direto no lugar.
sub paintMark(focused as boolean)
    spot = m.spots[m.at]
    m.slide.control = "stop"
    if not focused or spot = invalid then
        m.mark.opacity = 0
        return
    end if
    m.mark.blendColor = corFoco()
    if m.mark.opacity = 0 then
        m.mark.translation = [spot.x, 54]
        m.mark.width = spot.wide
        m.mark.opacity = 1
        return
    end if
    m.slide.getChild(0).keyValue = [m.mark.translation, [spot.x, 54]]
    m.slide.getChild(1).keyValue = [m.mark.width, spot.wide]
    m.slide.control = "start"
end sub

' A engrenagem está sempre à vista e abre com o nome quando recebe o foco.
sub paintSettings(here as boolean)
    m.gearBack.opacity = 0
    m.gear.blendColor = corClara()
    if here then
        m.gearBack.blendColor = corFoco()
        m.gearBack.opacity = 1
        m.gear.blendColor = corTinta()
        m.gearName.color = corTinta()
    end if
    level = 0
    wide = 58
    if here then
        level = 1
        wide = m.gearWide
    end if
    if level = m.level then return
    m.level = level
    m.reveal.control = "stop"
    m.reveal.getChild(0).keyValue = [m.settings.translation, [1572 - wide, 54]]
    m.reveal.getChild(1).keyValue = [m.gearBack.width, wide]
    m.reveal.getChild(2).keyValue = [m.gearName.opacity, level]
    m.reveal.control = "start"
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
