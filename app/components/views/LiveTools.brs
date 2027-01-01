' Partes da TV ao vivo que a pessoa controla: opções de canal e de grupo (tecla *), PIN e a prévia do canal em foco.

' Refaz a lista a partir dos canais recebidos, com as escolhas da pessoa.
sub retune()
    m.tuneMark = tuneMark()
    done = tuneChannels(m.raw, liveTune(), hasLivePin() and m.global.liveOpen <> true)
    m.every = done.list
    m.secret = done.secret
    m.channels = channelsOf(m.source)
end sub

function tuneMark() as string
    return FormatJson(storeRead("liveTune", {})) + toText(storeRead("livePin", "")) + FormatJson(m.global.liveOpen = true)
end function

' Mudou algo em Ajustes ou nas opções: refaz os grupos e volta ao que estava aberto.
sub retuneGroups()
    retune()
    refreshGroups()
    showGroup()
end sub

' Troca a coluna de grupos sem tirar o foco do grupo aberto.
sub refreshGroups()
    if m.picking then return
    fillGroups(m.groups, groupsRoot())
    items = itemsOf(m.groups)
    at = m.firstGroup
    for i = 0 to items.count() - 1
        if items[i].data.kind + items[i].data.name = m.group then at = i
    end for
    m.pending = items[at].data
    m.groups.jumpToItem = at
end sub

function groupTitle(name as string) as string
    given = mapOf(liveTune().groupNames)[name]
    if given <> invalid then return given
    return groupLabel(name)
end function

' ---- Opções ----

sub openOptions()
    m.optionIds = []
    buttons = []
    if m.inGrid then
        channel = m.shown[m.grid.itemFocused]
        if channel = invalid then return
        m.target = channel
        title = channel.name
        favorite = txt("Pôr nos favoritos")
        if isFavorite(channel) then favorite = txt("Tirar dos favoritos")
        addOption(buttons, "favorite", favorite)
        addOption(buttons, "rename", txt("Mudar o nome"))
        if channel.given <> invalid then addOption(buttons, "original", txt("Voltar ao nome original"))
        ' Em uma busca ou em vistos há pouco, a ordem é outra.
        if Left(m.group, 5) = "group" or Left(m.group, 3) = "all" then addOption(buttons, "move", txt("Mudar de lugar"))
        addOption(buttons, "hide", txt("Esconder o canal"))
    else
        item = itemAtIndex(m.groups, m.groups.itemFocused)
        if item = invalid or item.data.kind <> "group" then return
        m.target = item.data.name
        title = item.title
        addOption(buttons, "groupRename", txt("Mudar o nome"))
        addOption(buttons, "groupUp", txt("Mover para cima"))
        addOption(buttons, "groupDown", txt("Mover para baixo"))
        addOption(buttons, "groupHide", txt("Esconder o grupo"))
        if hasLivePin() and groupLocked(m.target, mapOf(liveTune().locked)) then
            addOption(buttons, "groupFree", txt("Não pedir mais o PIN"))
        else
            addOption(buttons, "groupLock", txt("Proteger com PIN"))
        end if
    end if
    addOption(buttons, "close", txt("Fechar"))
    showDialog(title, txt("O que você escolher vale só nesta TV."), buttons, "onOption")
end sub

sub addOption(buttons as object, id as string, text as string)
    m.optionIds.push(id)
    buttons.push(text)
end sub

function isFavorite(channel as object) as boolean
    for each key in asList(storeRead("iptvFavorites", []))
        if key = channelKey(channel) then return true
    end for
    return false
end function

sub onOption()
    id = m.optionIds[m.top.getScene().dialog.buttonSelected]
    closeDialog()
    settleFocus()
    if id = "favorite" then
        added = toggleFavorite(m.target)
        showName(m.target)
        if added then announce(txt("Favorito")) else announce(txt("Tirado dos favoritos"))
        refreshGroups()
    else if id = "rename" then
        askText(txt("Nome do canal"), m.target.name, "onChannelName")
    else if id = "original" then
        tuneSet("names", channelKey(m.target))
        retuneGroups()
        settleFocus()
    else if id = "move" then
        startMove()
    else if id = "hide" then
        tuneSet("hidden", channelKey(m.target), true)
        retuneGroups()
        if m.shown.count() = 0 then leaveGrid() else settleFocus()
        ' O guia trocaria o aviso pelo programa do canal seguinte.
        m.peek.control = "stop"
        tell(m.now, txt("Canal escondido. Para trazer de volta: Ajustes da TV ao vivo."))
    else if id = "groupRename" then
        askText(txt("Nome do grupo"), groupTitle(m.target), "onGroupName")
    else if id = "groupUp" or id = "groupDown" then
        delta = 1
        if id = "groupUp" then delta = -1
        shiftGroup(delta)
    else if id = "groupHide" then
        tuneSet("groupsHidden", m.target, true)
        m.group = ""
        retuneGroups()
        tell(m.now, txt("Grupo escondido. Para trazer de volta: Ajustes da TV ao vivo."))
    else if id = "groupLock" then
        if hasLivePin() then lockGroup() else newPin("onFirstPin")
    else if id = "groupFree" then
        tuneSet("locked", m.target, false)
        retuneGroups()
    end if
end sub

sub askText(title as string, text as string, onButton as string)
    dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    dialog.title = title
    dialog.text = text
    dialog.buttons = [txt("Guardar"), txt("Cancelar")]
    dialog.observeField("buttonSelected", onButton)
    m.top.getScene().dialog = dialog
end sub

function typedText() as string
    dialog = m.top.getScene().dialog
    text = Left(plainText(dialog.text.Trim()), 40)
    if dialog.buttonSelected <> 0 then text = ""
    closeDialog()
    settleFocus()
    return text
end function

sub onChannelName()
    text = typedText()
    if text = "" then return
    at = m.grid.itemFocused
    tuneSet("names", channelKey(m.target), text)
    retuneGroups()
    m.grid.jumpToItem = at
end sub

sub onGroupName()
    text = typedText()
    if text = "" then return
    tuneSet("groupNames", m.target, text)
    refreshGroups()
end sub

sub shiftGroup(delta as integer)
    names = m.groupNames
    at = -1
    for i = 0 to names.count() - 1
        if names[i] = m.target then at = i
    end for
    if at + delta < 0 or at + delta >= names.count() then return
    last = at
    if delta > 0 then last = at + 1
    if not pinOrder("groupsFirst", moved(names, at, at + delta), last) then
        tell(m.now, txt("Só dá para guardar a ordem dos primeiros 50."))
        return
    end if
    refreshGroups()
end sub

' ---- Mudar um canal de lugar: ele acompanha as setas até o OK ----

sub startMove()
    m.moving = true
    m.moveAt = m.grid.itemFocused
    m.tip.text = txt("OK guarda o lugar")
    tell(m.now, txt("As setas mudam o canal de lugar. OK guarda, Voltar cancela."))
end sub

' Troca só os cartões entre o lugar antigo e o novo: a posição do foco não muda.
sub carry(target as integer)
    m.shown = moved(m.shown, m.moveAt, target)
    first = m.moveAt
    last = target
    if first > last then
        first = target
        last = m.moveAt
    end if
    for i = first to last
        m.grid.content.replaceChild(channelNode(m.shown[i]), i)
    end for
    m.moveAt = target
    announce((target + 1).toStr())
end sub

sub endMove(keep as boolean)
    m.moving = false
    m.tip.text = txt("* mais opções")
    at = m.moveAt
    if keep then
        keys = []
        for i = 0 to m.shown.count() - 1
            if i < 50 then keys.push(channelKey(m.shown[i]))
        end for
        ' Os que ficaram antes dele também são guardados, para nada passar na frente.
        if not pinOrder("first", keys, at) then
            keep = false
            tell(m.now, txt("Só dá para guardar a ordem dos primeiros 50."))
        end if
    end if
    retune()
    if not keep then at = 0
    showGroup()
    m.grid.jumpToItem = at
end sub

' ---- PIN ----

sub newPin(onButton as string)
    pinDialog(txt("Crie um PIN de 4 números"), onButton)
end sub

sub onFirstPin()
    dialog = m.top.getScene().dialog
    pin = toText(dialog.pin)
    confirmed = dialog.buttonSelected = 0 and Len(pin) = 4
    closeDialog()
    settleFocus()
    if not confirmed then return
    storeWrite("livePin", pinDigest(pin))
    lockGroup()
end sub

sub lockGroup()
    tuneSet("locked", m.target, true)
    m.global.liveOpen = false
    m.group = ""
    retuneGroups()
    tell(m.now, txt("Grupo protegido. O PIN é pedido uma vez a cada visita à TV ao vivo."))
end sub

sub askLivePin()
    pinDialog(txt("PIN da TV ao vivo"), "onLivePin")
end sub

sub onLivePin()
    dialog = m.top.getScene().dialog
    pin = toText(dialog.pin)
    confirmed = dialog.buttonSelected = 0
    closeDialog()
    settleFocus()
    if not confirmed then return
    if not livePinIs(pin) then
        tell(m.name, txt("PIN incorreto. Tente de novo."))
        return
    end if
    m.global.liveOpen = true
    m.name.text = ""
    m.group = "group" + m.wantedGroup
    retuneGroups()
end sub

' ---- Prévia do canal em foco ----

sub setupPreview()
    m.previewOn = pref("livePreview") = true
    m.previewBox.visible = false
    m.grid.translation = [588, 237]
    m.grid.numRows = 4
    m.name.width = 1218
    m.now.width = 1218
    if m.previewOn then
        m.grid.translation = [588, 390]
        m.grid.numRows = 3
        m.name.width = 780
        m.now.width = 780
        m.now.wrap = true
        m.now.maxLines = 4
        m.preview.setHttpAgent(CreateObject("roHttpAgent"))
    end if
end sub

sub wantPreview()
    stopPreview()
    if m.previewOn <> true or not m.inGrid or m.moving = true then return
    m.previewWait.control = "stop"
    m.previewWait.control = "start"
end sub

sub startPreview()
    at = m.grid.itemFocused
    if not m.inGrid or not m.top.active or at < 0 or at >= m.shown.count() then return
    params = liveParams([m.shown[at]], 0)
    m.previewStream = params.stream
    m.previewTask = startTask("prepare", { about: {}, type: "tv", id: params.video.id, stream: params.stream, subtitles: [], resume: 0.0, video: { season: 0, episode: 0 } }, "onPreview")
end sub

sub onPreview(event as object)
    result = event.getData()
    if not m.inGrid or not m.top.active or result.problem <> invalid then return
    m.preview.content = playable(result, m.previewStream.headers)
    m.preview.mute = true
    m.preview.control = "play"
    m.previewBox.visible = true
end sub

' Muitos provedores aceitam uma conexão só: a prévia para antes de o player abrir.
sub stopPreview()
    m.previewWait.control = "stop"
    if m.previewTask <> invalid then m.previewTask.unobserveField("result")
    m.previewTask = invalid
    if m.preview.control = "play" then m.preview.control = "stop"
    m.previewBox.visible = false
end sub
