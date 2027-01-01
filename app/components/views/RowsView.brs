' As fileiras do Início: quais aparecem e em que ordem.
sub init()
    for each id in ["about", "place", "list", "sideTitle", "sideText", "wait"]
        m[id] = m.top.findNode(id)
    end for
    m.lines = []
    m.moving = false
    m.list.content = listRoot()
    m.list.observeField("itemSelected", "onSelected")
    m.list.observeField("itemFocused", "onFocused")
    m.wait.mode = "pulse"
    m.task = startTask("homeRows", {}, "onLines")
end sub

sub onShow(unused = invalid as dynamic)
    m.list.setFocus(true)
end sub

sub onLines(event as object)
    m.wait.mode = ""
    m.wait.visible = false
    m.lines = event.getData().list
    if m.lines.count() = 0 then
        tell(m.about, txt("Nenhum addon instalado. Os catálogos daqui vêm deles."))
        return
    end if
    build()
    m.list.setFocus(true)
end sub

sub build()
    root = listRoot()
    group = listSection(root, "")
    for each line in m.lines
        group.appendChild(lineNode(line))
    end for
    refillGroups(m.list, root)
    onFocused()
end sub

function lineNode(line as object) as object
    badge = txt("Escondida")
    icon = "escondido"
    if line.shown then
        badge = txt("Aparece")
        icon = "olho"
    end if
    return listNode(line.name, "", { badge: badge, icon: glyph(icon), dim: not line.shown, about: line.from + Chr(10) + Chr(10) + txt("OK mostra ou esconde. A tecla * muda a fileira de lugar."), data: {} })
end function

sub onFocused()
    at = m.list.itemFocused
    if m.moving and at <> m.at and at >= 0 then
        m.lines = moved(m.lines, m.at, at)
        first = m.at
        last = at
        if first > last then
            first = at
            last = m.at
        end if
        for i = first to last
            node = lineNode(m.lines[i])
            m.list.content.replaceChild(node, i)
        end for
        m.at = at
    end if
    describe(itemAtIndex(m.list, at), at)
end sub

sub onSelected()
    if m.moving then
        drop()
        return
    end if
    at = m.list.itemSelected
    line = m.lines[at]
    line.shown = not line.shown
    m.lines[at] = line
    tune = homeTune()
    tune.on.Delete(line.key)
    if line.shown <> line.own then tune.on[line.key] = line.shown
    storeWrite("homeRows", tune)
    build()
    announce(itemAtIndex(m.list, at).badge)
end sub

sub drop()
    m.moving = false
    tune = homeTune()
    tune.order = []
    for each line in m.lines
        if tune.order.count() < 80 then tune.order.push(line.key)
    end for
    storeWrite("homeRows", tune)
    tell(m.about, txt("Guardado. Continuar assistindo fica sempre no alto."))
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press or m.lines.count() = 0 then return false
    if key = "options" and not m.moving then
        m.moving = true
        m.at = m.list.itemFocused
        m.before = m.lines
        tell(m.about, txt("As setas mudam a fileira de lugar. OK guarda, Voltar cancela."))
        return true
    else if key = "back" and m.moving then
        m.moving = false
        m.lines = m.before
        build()
        tell(m.about, txt("A ordem ficou como estava."))
        return true
    end if
    return false
end function
