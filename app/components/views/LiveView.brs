' Canais das listas M3U e dos addons, por grupo.
sub init()
    for each id in ["name", "now", "groups", "grid", "tip", "wait", "help", "settle", "peek", "preview", "previewBox", "previewWait"]
        m[id] = m.top.findNode(id)
    end for
    useMenu("aovivo")
    m.groups.content = listRoot()
    m.grid.content = listRoot()
    m.groups.observeField("itemFocused", "onGroupFocused")
    m.groups.observeField("itemSelected", "onGroupSelected")
    m.grid.observeField("itemFocused", "onChannelFocused")
    m.grid.observeField("itemSelected", "onChannel")
    m.settle.observeField("fire", "showGroup")
    m.peek.observeField("fire", "askNow")
    m.help.observeField("chosen", "onHelp")
    m.previewWait.observeField("fire", "startPreview")
    m.programs = {}
    m.programs.SetModeCaseSensitive()
    m.tip.visible = false
    m.channels = []
    m.shown = []
    m.group = ""
    m.inGrid = false
    m.failed = 0
    m.every = []
    m.raw = []
    m.secret = {}
    m.moving = false
    m.sources = []
    m.source = -1
    m.picking = false
    m.lists = ""
end sub

sub onShow(unused = invalid as dynamic)
    lists = FormatJson([iptvLists(), loadAddons()])
    if lists <> m.lists then
        m.lists = lists
        load(false)
    else
        if m.raw.count() > 0 and tuneMark() <> m.tuneMark then retuneGroups()
        ' O canal que acabou de ser visto entra em "Vistos há pouco".
        if m.raw.count() > 0 then refreshGroups()
        settleFocus()
        if m.inGrid then onChannelFocused()
    end if
    setupPreview()
    failure = m.global.sourceFailed
    if failure <> invalid and failure.reason <> invalid then
        m.global.sourceFailed = {}
        showDialog(txt("Este canal não abriu"), failure.reason, [txt("Ver os canais")], "onFailRead")
    end if
end sub

sub onHide(unused = invalid as dynamic)
    if m.moving then endMove(false)
    stopPreview()
end sub

sub onClose(unused = invalid as dynamic)
    stopPreview()
    ' A próxima visita pede o PIN de novo.
    m.global.liveOpen = false
end sub

sub onFailRead()
    closeDialog()
    settleFocus()
end sub

sub settleFocus()
    if m.help.visible then
        m.help.setFocus(true)
    else if m.inGrid and m.shown.count() > 0 then
        m.grid.setFocus(true)
    else
        m.groups.setFocus(true)
    end if
end sub

sub load(fresh as boolean)
    m.help.visible = false
    m.inGrid = false
    m.picking = false
    m.group = ""
    m.name.text = ""
    m.tip.visible = false
    ' Até os canais chegarem, nenhuma tecla pode achar os da lista anterior.
    m.shown = []
    m.raw = []
    stopPreview()
    m.pending = invalid
    m.settle.control = "stop"
    m.groups.content = listRoot()
    m.grid.content = listRoot()
    showWait(true)
    m.groups.setFocus(true)
    m.task = startTask("channels", { fresh: fresh }, "onChannels")
end sub

sub showWait(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

sub onChannels(event as object)
    showWait(false)
    result = event.getData()
    m.raw = result.list
    m.sources = result.sources
    ' A fonte escolhida da última vez, se ainda existir.
    m.source = -1
    for i = 0 to m.sources.count() - 1
        if m.sources[i].count > 0 and m.sources[i].name = toText(storeRead("liveSource", "")) then m.source = i
    end for
    retune()
    m.failed = result.failed
    ' O guia chega por trás: a tela não espera por ele.
    m.guideTask = startTask("guideLoad", { fresh: m.freshGuide = true }, "onGuide")
    m.freshGuide = false
    if m.raw.count() = 0 then
        if m.sources.count() = 0 then
            offerHelp(txt("Entre com o seu provedor, adicione uma lista M3U ou instale um addon com canais."), txt("Adicionar TV ao vivo"))
        else if m.failed > 0 then
            offerHelp(txt("A lista de canais não respondeu. Confira o endereço e a internet da TV."), txt("Tentar de novo"), "erro")
        else
            offerHelp(txt("A lista abriu, mas não tem canais ao vivo."), txt("Gerenciar listas"))
        end if
        if m.top.active and not m.menu.hasFocus() then m.help.setFocus(true)
        return
    end if
    buildGroups()
    glide(m.groups, "opacity", 0.0, 1.0, 0.3)
    if m.failed > 0 then m.name.text = txt("Uma das listas não respondeu agora.")
    if m.top.active and not m.menu.hasFocus() then m.groups.setFocus(true)
end sub

sub onGuide()
    m.programs.Clear()
    if m.inGrid then onChannelFocused()
end sub

' O programa no ar do canal em foco.
sub askNow()
    at = m.grid.itemFocused
    if not m.inGrid or at < 0 or at >= m.shown.count() then return
    list = []
    for i = at to at + 3
        if i < m.shown.count() and m.programs[m.shown[i].url] = invalid then list.push(guideChannel(m.shown[i]))
    end for
    if list.count() > 0 then m.nowTask = startTask("guide", { channels: list }, "onNow")
end sub

sub onNow(event as object)
    found = event.getData().programs
    if m.programs.count() > 300 then m.programs.Clear()
    for each url in found
        m.programs[url] = found[url]
    end for
    showNow()
end sub

sub showNow()
    m.now.text = ""
    at = m.grid.itemFocused
    if not m.inGrid or at < 0 or at >= m.shown.count() then return
    text = programLine(m.programs[m.shown[at].url], nowSeconds())
    m.now.font = face("text", 27, text)
    m.now.text = text
end sub

' ---- De onde vêm os canais ----

' at: a posição em m.sources, ou -1 para todas.
function channelsOf(at as integer) as object
    if at < 0 then return m.every
    found = []
    for each channel in m.every
        if channel.source = at then found.push(channel)
    end for
    return found
end function

' A coluna dos grupos vira a lista de fontes; os canais da que está em foco aparecem ao lado.
sub pickSource()
    m.picking = true
    root = listRoot()
    group = listSection(root, txt("Fonte dos canais"))
    group.appendChild(listNode(txt("Todas as fontes"), "", { icon: "pkg:/images/sv_iptv.png", badge: m.every.count().toStr(), data: { kind: "pick", name: "", at: -1 } }))
    for i = 0 to m.sources.count() - 1
        source = m.sources[i]
        badge = source.count.toStr()
        if source.failed then badge = txt("Sem resposta")
        group.appendChild(listNode(source.name, "", { icon: source.icon, badge: badge, dim: source.count = 0, data: { kind: "pick", name: source.name, at: i } }))
    end for
    fillGroups(m.groups, root)
    m.groups.jumpToItem = m.source + 1
    m.group = ""
    onGroupFocused()
end sub

sub chooseSource(at as integer)
    if at >= 0 and m.sources[at].count = 0 then
        tell(m.name, txt("Esta fonte não trouxe canais agora."))
        return
    end if
    m.source = at
    if at < 0 then storeDelete("liveSource") else storeWrite("liveSource", m.sources[at].name)
    m.channels = channelsOf(at)
    leavePicking()
end sub

sub leavePicking()
    m.picking = false
    m.settle.control = "stop"
    m.name.text = ""
    buildGroups()
end sub

sub buildGroups()
    m.entered = invalid
    fillGroups(m.groups, groupsRoot())
    m.pending = itemAtIndex(m.groups, m.firstGroup).data
    m.groups.jumpToItem = m.firstGroup
    showGroup()
end sub

function groupsRoot() as object
    ' "Filmes" e "FILMES" são grupos diferentes na lista.
    totals = exactMap()
    order = []
    for each channel in m.channels
        if totals[channel.group] = invalid then
            totals[channel.group] = 0
            order.push(channel.group)
        end if
        totals[channel.group] = totals[channel.group] + 1
    end for
    order = groupOrder(order, liveTune())
    m.groupNames = order
    root = listRoot()
    ' As ações ficam no topo, longe dos grupos: uma lista pode ter dezenas deles.
    tools = listSection(root, txt("Opções"))
    if m.sources.count() > 1 then
        name = txt("Todas as fontes")
        icon = "pkg:/images/sv_iptv.png"
        if m.source >= 0 then
            name = m.sources[m.source].name
            icon = m.sources[m.source].icon
        end if
        tools.appendChild(listNode(name, "", { icon: icon, data: { kind: "source", name: "" } }))
    end if
    tools.appendChild(listNode(txt("Guia de programação"), "", { data: { kind: "guide", name: "" } }))
    tools.appendChild(listNode(txt("Buscar canal"), "", { data: { kind: "search", name: "" } }))
    tools.appendChild(listNode(txt("Atualizar canais"), "", { data: { kind: "refresh", name: "" } }))
    tools.appendChild(listNode(txt("Gerenciar listas"), "", { data: { kind: "manage", name: "" } }))
    tools.appendChild(listNode(txt("Ajustes da TV ao vivo"), "", { data: { kind: "prefs", name: "" } }))
    channelGroups = listSection(root, txt("Canais"))
    favorites = favoriteChannels().count()
    if favorites > 0 then channelGroups.appendChild(groupNode(txt("Favoritos"), favorites, "favorites"))
    recent = recentChannels().count()
    if recent > 0 then channelGroups.appendChild(groupNode(txt("Vistos há pouco"), recent, "recent"))
    channelGroups.appendChild(groupNode(txt("Todos"), m.channels.count(), "all"))
    for each name in order
        channelGroups.appendChild(groupNode(name, totals[name], "group", groupTitle(name)))
    end for
    for each name in m.secret
        channelGroups.appendChild(listNode(groupTitle(name), "", { badge: "PIN", dim: true, data: { kind: "secret", name: name } }))
    end for
    m.firstGroup = tools.getChildCount()
    return root
end function

function recentChannels() as object
    return channelsByKey(m.channels, asList(storeRead("iptvRecent", [])))
end function

function groupNode(name as string, total as integer, kind as string, label = "" as string) as object
    if label = "" then label = name
    return listNode(label, "", { badge: total.toStr(), data: { kind: kind, name: name } })
end function

function favoriteChannels() as object
    keys = {}
    keys.SetModeCaseSensitive()
    for each key in asList(storeRead("iptvFavorites", []))
        keys[key] = true
    end for
    found = []
    if keys.count() = 0 then return found
    for each channel in m.channels
        if keys[channelKey(channel)] = true then found.push(channel)
    end for
    return found
end function

sub onGroupFocused()
    item = itemAtIndex(m.groups, m.groups.itemFocused)
    if item = invalid then return
    ' Trancado: nada do grupo anterior fica ao lado dele.
    if item.data.kind = "secret" then
        m.settle.control = "stop"
        if m.group <> "secret" + item.data.name then showChannels([])
        m.group = "secret" + item.data.name
        return
    end if
    ' Só grupos de canais mudam a grade; as opções esperam o OK.
    if Instr(1, " source guide search refresh manage prefs secret ", " " + item.data.kind + " ") > 0 then return
    if item.data.kind + item.data.name = m.group then return
    m.pending = item.data
    m.settle.control = "stop"
    m.settle.control = "start"
end sub

sub showGroup()
    if m.pending = invalid then return
    data = m.pending
    m.group = data.kind + data.name
    if data.kind = "favorites" then
        found = favoriteChannels()
    else if data.kind = "recent" then
        found = recentChannels()
    else if data.kind = "pick" then
        found = channelsOf(data.at)
    else if data.kind = "all" then
        found = m.channels
    else
        found = []
        for each channel in m.channels
            if channel.group = data.name then found.push(channel)
        end for
    end if
    showChannels(found)
end sub

sub showChannels(found as object)
    m.shown = found
    m.grid.content = listRoot()
    appendChannels()
    if found.count() > 0 then m.grid.jumpToItem = 0
    glide(m.grid, "opacity", 0.0, 1.0, 0.25)
end sub

' Grupos grandes entram aos poucos, conforme a pessoa desce.
sub appendChannels()
    first = m.grid.content.getChildCount()
    nodes = []
    for i = first to m.shown.count() - 1
        if nodes.count() >= 80 then exit for
        nodes.push(channelNode(m.shown[i]))
    end for
    if nodes.count() > 0 then m.grid.content.appendChildren(nodes)
end sub

function channelNode(channel as object) as object
    node = CreateObject("roSGNode", "ContentNode")
    node.title = channel.name
    node.hdPosterUrl = channel.logo
    return node
end function

sub onGroupSelected()
    data = itemAtIndex(m.groups, m.groups.itemSelected).data
    if data.kind = "refresh" then
        m.freshGuide = true
        load(true)
    else if data.kind = "manage" then
        manageLists()
    else if data.kind = "prefs" then
        go("PrefsView", { page: "aovivo" })
    else if data.kind = "secret" then
        m.wantedGroup = data.name
        askLivePin()
    else if data.kind = "source" then
        pickSource()
    else if data.kind = "pick" then
        chooseSource(data.at)
    else if data.kind = "guide" then
        m.settle.control = "stop"
        m.pending = guideGroup()
        showGroup()
        openGuide(0)
    else if data.kind = "search" then
        dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
        dialog.title = txt("Buscar canal")
        dialog.buttons = [txt("Buscar"), txt("Cancelar")]
        dialog.observeField("buttonSelected", "onSearch")
        m.top.getScene().dialog = dialog
    else
        if data.kind + data.name <> m.group then
            m.pending = data
            showGroup()
        end if
        enterGrid()
    end if
end sub

sub onSearch()
    dialog = m.top.getScene().dialog
    text = LCase(dialog.text.Trim())
    confirmed = dialog.buttonSelected = 0
    closeDialog()
    m.groups.setFocus(true)
    if not confirmed or text = "" then return
    found = []
    for each channel in m.channels
        if Instr(1, LCase(channel.name), text) > 0 then found.push(channel)
    end for
    m.group = "search"
    showChannels(found)
    if found.count() = 0 then
        tell(m.name, txt("Nenhum canal com esse nome."))
    else
        enterGrid()
    end if
end sub

' Para chegar à opção, o foco passa por outros grupos: vale o último em que a pessoa entrou.
function guideGroup() as object
    if m.entered <> invalid then return m.entered
    if favoriteChannels().count() > 0 then return { kind: "favorites", name: txt("Favoritos") }
    return { kind: "all", name: txt("Todos") }
end function

' A grade recebe os canais do grupo aberto, em volta do que está em foco.
sub openGuide(at as integer)
    if m.shown.count() = 0 then return
    near = nearby(at)
    go("GuideView", { channels: near.list, at: near.at, dryRun: m.top.params.dryRun = true })
end sub

function nearby(at as integer) as object
    first = at - 100
    if first < 0 then first = 0
    list = []
    for i = first to m.shown.count() - 1
        if list.count() >= 200 then exit for
        list.push(m.shown[i])
    end for
    return { list: list, at: at - first }
end function

sub enterGrid()
    if m.shown.count() = 0 then return
    if m.pending <> invalid and m.pending.kind <> "pick" and m.pending.kind + m.pending.name = m.group then m.entered = m.pending
    m.inGrid = true
    m.tip.visible = true
    m.grid.setFocus(true)
    onChannelFocused()
end sub

sub leaveGrid()
    m.inGrid = false
    m.tip.visible = false
    m.name.text = ""
    m.now.text = ""
    stopPreview()
    m.groups.setFocus(true)
end sub

sub onChannelFocused()
    at = m.grid.itemFocused
    if at < 0 or at >= m.shown.count() then return
    if at >= m.grid.content.getChildCount() - 24 then appendChannels()
    if not m.inGrid then return
    if m.moving then
        if at <> m.moveAt then carry(at)
        return
    end if
    showName(m.shown[at])
    showNow()
    wantPreview()
    m.peek.control = "stop"
    m.peek.control = "start"
end sub

sub showName(channel as object)
    text = channel.name
    if isFavorite(channel) then text = text + txt("     Favorito")
    ' Com tudo junto, diz de onde é cada canal.
    if m.source < 0 and not m.picking and m.sources.count() > 1 then text = text + "     " + m.sources[channel.source].name
    m.name.font = face("strong", 36, text)
    m.name.text = text
end sub

' O player recebe só os vizinhos, para trocar de canal sem copiar a lista inteira.
sub onChannel()
    if m.moving then
        endMove(true)
        return
    end if
    near = nearby(m.grid.itemSelected)
    params = liveParams(near.list, near.at)
    params.dryRun = m.top.params.dryRun = true
    go("PlayerView", params)
end sub

sub onHelp()
    if m.failed > 0 then
        load(true)
    else if iptvLists().count() = 0 then
        go("ServicesView", { pick: "iptv" })
    else
        manageLists()
    end if
end sub

' Abre Serviços já em TV ao vivo, onde ficam as listas, sem pedir uma nova.
sub manageLists()
    go("ServicesView", { pick: "iptv", look: true })
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.menu.hasFocus() or m.help.visible then return menuKey(key)
    if m.inGrid then
        if m.moving then
            if key = "back" then endMove(false)
            return true
        else if key = "back" or key = "left" then
            leaveGrid()
            return true
        else if key = "options" then
            openOptions()
            return true
        end if
    else if key = "right" then
        enterGrid()
        return true
    else if key = "options" then
        openOptions()
        return true
    else if key = "back" and m.picking then
        leavePicking()
        return true
    end if
    return menuKey(key)
end function
