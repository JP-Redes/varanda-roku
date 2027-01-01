' params.profile: perfil a editar; ausente = perfil novo
sub init()
    for each id in ["heading", "preview", "list", "status", "grid"]
        m[id] = m.top.findNode(id)
    end for
    m.list.content = listRoot()
    m.grid.content = listRoot()
    m.list.observeField("itemSelected", "onSelected")
    m.grid.observeField("itemSelected", "onAvatar")
    m.grid.observeField("itemFocused", "onAvatarFocused")
    m.saving = false
    m.creating = false
end sub

sub onShow(unused = invalid as dynamic)
    if m.draft = invalid then
        profile = m.top.params.profile
        if profile = invalid then
            colors = profileColors()
            m.draft = { id: 0, name: "", color: colors[Rnd(colors.count()) - 1], avatarId: "", uri: "", usesPrimary: true, changedAvatar: true, importFrom: 0 }
            m.creating = true
        else
            m.draft = { id: profile.id, name: profile.name, color: profile.color, avatarId: profile.avatarId, uri: profile.uri, usesPrimary: profile.usesPrimary, changedAvatar: false }
            m.heading.text = txt("Editar perfil")
        end if
        fillGrid([])
        build()
        m.task = startTask("avatars", {}, "onAvatars")
    end if
    m.list.setFocus(true)
end sub

function profileColors() as object
    return ["#E53935", "#1E88E5", "#8E24AA", "#43A047", "#FFB300", "#D81B60", "#00ACC1", "#6D4C41"]
end function

sub fillGrid(avatars as object)
    root = listRoot()
    for each avatar in avatars
        root.appendChild(listNode("", "", { data: { id: avatar.id, uri: avatar.uri, color: corPainel(), letter: "" } }))
    end for
    for each color in profileColors()
        root.appendChild(listNode("", "", { data: { id: "", uri: "", color: color, letter: Left(m.draft.name, 1) } }))
    end for
    m.grid.content = root
end sub

sub onAvatars(event as object)
    if event.getData().list.count() > 0 then fillGrid(event.getData().list)
end sub

sub build()
    m.preview.color = m.draft.color
    m.preview.name = m.draft.name
    m.preview.uri = m.draft.uri
    root = listRoot()
    name = plainText(m.draft.name)
    if name = "" then name = txt("Escolher")
    root.appendChild(listNode(txt("Nome"), "", { badge: name, icon: glyph("lapis"), data: { action: "name" } }))
    if m.draft.id <> 1 then
        shared = txt("Próprios")
        if m.draft.usesPrimary then shared = txt("Do principal")
        if toInt(m.draft.importFrom) > 0 then shared = txt("Cópia de ") + m.sourceName
        root.appendChild(listNode(txt("Addons"), "", { badge: shared, icon: "pkg:/images/sv_addon.png", data: { action: "addons" } }))
    end if
    root.appendChild(listNode(txt("Salvar perfil"), "", { icon: glyph("certo"), data: { action: "save" } }))
    focused = m.list.itemFocused
    m.list.content = root
    if focused > 0 then m.list.jumpToItem = focused
end sub

sub onSelected()
    if m.saving then return
    action = m.list.content.getChild(m.list.itemSelected).data.action
    if action = "name" then
        askName()
    else if action = "addons" then
        if m.creating then
            askAddons()
        else
            m.draft.usesPrimary = not m.draft.usesPrimary
            build()
        end if
    else if m.draft.name.trim() = "" then
        askName()
    else
        m.saving = true
        tell(m.status, txt("Salvando na sua conta"))
        params = { dryRun: m.top.params.dryRun = true }
        params.append(m.draft)
        m.saveTask = startTask("profileSave", params, "onSaved")
    end if
end sub

' Perfil novo: usar os do principal, começar do zero ou copiar os de outro perfil.
sub askAddons()
    m.sources = []
    buttons = [txt("Usar sempre os do principal"), txt("Começar sem copiar")]
    for each profile in storeRead("profiles", [])
        ' O próprio perfil recém-criado entra na lista se a primeira cópia falhou.
        if profile.id <> m.draft.id then
            m.sources.push(profile)
            buttons.push(txt("Copiar de ") + plainText(profile.name))
        end if
    end for
    showDialog(txt("Addons do novo perfil"), txt("Na cópia, os addons ficam independentes: mudar em um perfil não muda no outro."), buttons, "onAddons")
end sub

sub onAddons()
    choice = m.top.getScene().dialog.buttonSelected
    closeDialog()
    m.list.setFocus(true)
    if choice < 2 then
        m.draft.importFrom = 0
        m.draft.usesPrimary = choice = 0
        build()
        return
    end if
    m.source = m.sources[choice - 2]
    if m.source.locked then askPin(m.source.name, "onSourcePin") else useSource()
end sub

sub onSourcePin()
    dialog = m.top.getScene().dialog
    pin = dialog.pin
    confirmed = dialog.buttonSelected = 0
    closeDialog()
    m.list.setFocus(true)
    if not confirmed then return
    tell(m.status, txt("Conferindo o PIN"))
    m.pinTask = startTask("profilePin", { id: m.source.id, pin: pin }, "onSourceChecked")
end sub

sub onSourceChecked(event as object)
    status = event.getData().status
    if status = "ok" then useSource() else tell(m.status, pinMessage(status))
end sub

sub useSource()
    m.status.text = ""
    m.draft.importFrom = m.source.id
    m.draft.usesPrimary = false
    m.sourceName = plainText(m.source.name)
    build()
end sub

sub askName()
    dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    dialog.title = txt("Nome do perfil")
    dialog.text = m.draft.name
    dialog.buttons = ["OK", txt("Cancelar")]
    dialog.observeField("buttonSelected", "onName")
    m.top.getScene().dialog = dialog
end sub

sub onName()
    dialog = m.top.getScene().dialog
    text = Left(dialog.text.trim(), 20)
    confirmed = dialog.buttonSelected = 0
    closeDialog()
    if confirmed and text <> "" then m.draft.name = text
    m.status.text = ""
    build()
    m.list.setFocus(true)
end sub

sub onAvatar()
    data = m.grid.content.getChild(m.grid.itemSelected).data
    m.draft.avatarId = data.id
    m.draft.uri = data.uri
    if data.id = "" then m.draft.color = data.color
    m.draft.changedAvatar = true
    build()
    m.list.setFocus(true)
end sub

sub onSaved(event as object)
    m.saving = false
    result = event.getData()
    if not result.ok then
        tell(m.status, result.message)
        ' Criado sem os addons: a próxima tentativa edita este perfil em vez de criar outro.
        if toInt(result.id) > 0 then m.draft.id = result.id
        return
    end if
    m.top.nav = { pop: 1 }
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "right" and m.list.isInFocusChain() then
        m.grid.setFocus(true)
        return true
    else if key = "left" and m.grid.isInFocusChain() then
        m.list.setFocus(true)
        return true
    end if
    return false
end function

' As fotos não têm nome: o Guia de Áudio diz a posição.
sub onAvatarFocused()
    if m.grid.isInFocusChain() then announce(txt("Avatar ") + (m.grid.itemFocused + 1).toStr() + txt(" de ") + m.grid.content.getChildCount().toStr())
end sub
