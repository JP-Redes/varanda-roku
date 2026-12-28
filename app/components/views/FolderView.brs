' Uma pasta de coleção: os catálogos dela em cima, os títulos embaixo.
sub init()
    for each id in ["title", "name", "sources", "grid", "wait", "help", "settle"]
        m[id] = m.top.findNode(id)
    end for
    m.sources.content = listRoot()
    m.grid.content = listRoot()
    m.sources.observeField("rowItemFocused", "onSource")
    m.sources.observeField("rowItemSelected", "enterGrid")
    m.grid.observeField("itemFocused", "onFocused")
    m.grid.observeField("itemSelected", "onSelected")
    m.settle.observeField("fire", "load")
    m.help.observeField("chosen", "onHelp")
    m.inGrid = false
    m.at = -1
    m.serial = 0
    m.entries = []
end sub

sub onShow(unused = invalid as dynamic)
    if m.listTask = invalid then
        folder = m.top.params.folder
        setHeadline(m.title, folder.title, 75)
        showWait(true)
        m.sources.setFocus(true)
        m.listTask = startTask("folder", { folder: folder }, "onSources")
    else if m.settingUp = true then
        m.settingUp = false
        m.help.visible = false
        showWait(true)
        m.listTask = startTask("folder", { folder: m.top.params.folder }, "onSources")
    else
        setArea(m.inGrid)
    end if
end sub

sub onSources(event as object)
    result = event.getData()
    m.entries = result.list
    m.noKey = result.noKey
    m.noTrakt = result.noTrakt
    showWait(false)
    if m.entries.count() = 0 then
        if m.noKey > 0 then
            offerHelp(txt("Esta pasta usa o TMDB. Ele pede uma chave gratuita sua."), txt("Conectar o TMDB"))
        else if m.noTrakt > 0 then
            offerHelp(txt("Esta pasta usa listas do Trakt. Ele pede as chaves da sua conta."), txt("Conectar o Trakt"))
        else
            offerHelp(txt("Os addons desta pasta não estão instalados neste perfil."), txt("Abrir addons"))
        end if
        if m.top.active then m.help.setFocus(true)
        return
    end if
    root = listRoot()
    row = CreateObject("roSGNode", "ContentNode")
    root.appendChild(row)
    for i = 0 to m.entries.count() - 1
        row.appendChild(pill(m.entries[i].label, "", { at: i }))
    end for
    m.sources.content = root
    m.sources.jumpToRowItem = [0, 0]
    m.at = 0
    load()
end sub

sub onSource()
    path = m.sources.rowItemFocused
    if path.count() < 2 or m.entries.count() = 0 or path[1] = m.at then return
    m.at = path[1]
    m.settle.control = "stop"
    m.settle.control = "start"
end sub

sub load()
    m.serial = m.serial + 1
    m.grid.content = listRoot()
    m.known = {}
    m.skip = 0
    m.ended = false
    m.help.visible = false
    m.name.text = ""
    showWait(true)
    fetch()
end sub

sub fetch()
    m.busy = true
    entry = m.entries[m.at]
    m.task = startTask("catalog", { catalog: entry, skip: m.skip, genre: toText(entry.genre), serial: m.serial }, "onItems")
end sub

sub onItems(event as object)
    if event.getRoSGNode().params.serial <> m.serial then return
    result = event.getData()
    m.busy = false
    m.skip = m.skip + toInt(result.count)
    if m.entries[m.at].canSkip <> true or toInt(result.count) = 0 then m.ended = true
    if m.entries[m.at].base = invalid and toInt(result.count) < 20 then m.ended = true
    nodes = []
    for each item in result.items
        if m.known[item.id] = invalid then
            m.known[item.id] = true
            nodes.push(metaNode(item))
        end if
    end for
    first = m.grid.content.getChildCount() = 0
    showWait(false)
    if nodes.count() = 0 then
        ' Em falha de rede numa página seguinte, a próxima movimentação tenta de novo.
        if result.ok or first then m.ended = true
        if first and result.ok then offerHelp(txt("Este catálogo está vazio."), txt("Tentar de novo"))
        if first and not result.ok then offerHelp(txt("Sem resposta. Confira a internet da TV."), txt("Tentar de novo"), "erro")
        return
    end if
    m.grid.content.appendChildren(nodes)
    if first then
        glide(m.grid, "opacity", 0.0, 1.0, 0.3)
        ' Com um catálogo só, não há o que escolher em cima.
        if m.entries.count() = 1 and m.top.active then setArea(true)
    end if
    if not m.ended and m.grid.content.getChildCount() < 24 then fetch()
end sub

sub showWait(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

sub onHelp()
    if m.entries.count() = 0 then
        m.settingUp = true
        if m.noKey > 0 then
            go("ServicesView", { pick: "tmdb" })
        else if m.noTrakt > 0 then
            go("ServicesView", { pick: "trakt" })
        else
            go("AddonsView")
        end if
        return
    end if
    load()
    setArea(false)
end sub

sub enterGrid()
    setArea(true)
end sub

sub setArea(inGrid as boolean)
    m.inGrid = false
    if m.help.visible then
        m.help.setFocus(true)
    else if inGrid and m.grid.content.getChildCount() > 0 then
        m.inGrid = true
        m.grid.setFocus(true)
        onFocused()
    else
        m.name.text = ""
        m.sources.setFocus(true)
    end if
end sub

sub onFocused()
    item = m.grid.content.getChild(m.grid.itemFocused)
    if item = invalid then return
    if m.inGrid then
        text = joinText([item.data.name, item.data.year], "     ")
        m.name.font = face("strong", 36, text)
        m.name.text = text
    end if
    if not m.ended and m.busy <> true and m.grid.itemFocused >= m.grid.content.getChildCount() - 16 then fetch()
end sub

sub onSelected()
    go("DetailView", { meta: m.grid.content.getChild(m.grid.itemSelected).data })
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "down" and not m.inGrid and not m.help.visible then
        setArea(true)
        return true
    else if m.inGrid and m.entries.count() > 1 and (key = "up" or key = "back") then
        setArea(false)
        return true
    end if
    return false
end function
