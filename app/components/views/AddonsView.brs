sub init()
    for each id in ["list", "address", "pin", "wait", "status", "paper"]
        m[id] = m.top.findNode(id)
    end for
    m.list.observeField("itemSelected", "onSelected")
    m.pin.text = (99999 + Rnd(900000)).toStr()
    m.pair = m.top.createChild("PairTask")
    m.pair.id = "pair"
    m.pair.pin = m.pin.text
    m.pair.observeField("address", "onAddress")
    m.pair.observeField("submitted", "onSubmitted")
    m.pair.observeField("pin", "onNewPin")
    m.pair.observeField("state", "onPairState")
    m.pair.control = "run"
    build([])
    m.wait.mode = "pulse"
    announce(m.status.text)
    refresh()
end sub

sub onShow(unused = invalid as dynamic)
    m.list.setFocus(true)
end sub

sub onClose(unused = invalid as dynamic)
    m.pair.stop = true
end sub

sub onAddress()
    m.address.text = m.pair.address.Replace("http://", "")
    m.paper.visible = paintQr(m.paper, m.pair.address + "/?c=" + m.pin.text, 9)
end sub

' Alguém errou demais tentando adivinhar: a escuta trocou o código.
sub onNewPin()
    m.pin.text = m.pair.pin
    if m.pair.address <> "" then onAddress()
end sub

sub onPairState()
    if m.pair.state = "stop" and m.pair.address = "" then m.address.text = txt("Indisponível. Use “Digitar URL”.")
end sub

sub refresh()
    m.task = startTask("manifests", {}, "onManifests")
end sub

sub onManifests(event as object)
    m.wait.mode = ""
    m.wait.visible = false
    m.status.visible = false
    build(event.getData().list)
end sub

sub build(manifests as object)
    root = listRoot()
    root.appendChild(listNode(txt("Digitar URL"), txt("Escreva o endereço do manifesto com o controle ou com o app da Roku no celular."), { icon: "pkg:/images/sv_addon.png", data: { action: "type" } }))
    for each manifest in manifests
        badge = ""
        if manifest.failed = true then badge = txt("Sem resposta")
        detail = manifest.description
        ' A URL pode conter chaves pessoais do addon: mostra só o servidor.
        host = manifest.url.Split("/")
        if host.count() > 2 then detail = host[2] + txt("     OK remove") + Chr(10) + detail
        root.appendChild(listNode(manifest.name, detail, { badge: badge, icon: toText(manifest.logo), data: { action: "remove", url: manifest.url, name: manifest.name } }))
    end for
    focused = m.list.itemFocused
    m.list.content = root
    if focused > 0 and focused < root.getChildCount() then m.list.jumpToItem = focused
end sub

sub onSelected()
    m.picked = m.list.content.getChild(m.list.itemSelected).data
    if m.picked.action = "type" then
        dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
        dialog.title = txt("URL do addon")
        dialog.message = [txt("Termina em /manifest.json")]
        dialog.buttons = [txt("Adicionar"), txt("Cancelar")]
        dialog.observeField("buttonSelected", "onTyped")
        m.top.getScene().dialog = dialog
    else
        showDialog(txt("Remover ") + m.picked.name + "?", txt("Os catálogos e as fontes dele deixam de aparecer."), [txt("Cancelar"), txt("Remover")], "onRemove")
    end if
end sub

sub onTyped()
    dialog = m.top.getScene().dialog
    text = dialog.text
    confirmed = dialog.buttonSelected = 0
    closeDialog()
    if confirmed and text <> "" then install(text)
end sub

sub onRemove()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if not confirmed then return
    removeAddon(m.picked.url)
    refresh()
end sub

' O pedido vem da rede sem criptografia: quem está na TV confirma.
sub onSubmitted()
    m.offered = canonicalAddonUrl(m.pair.submitted)
    showDialog(txt("Adicionar este addon?"), txt("Enviado pelo celular: ") + addonNotice(m.offered), [txt("Cancelar"), txt("Adicionar")], "onOffered")
end sub

sub onOffered()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if confirmed then install(m.offered)
end sub

sub install(url as string)
    m.installTask = startTask("install", { url: url }, "onInstalled")
end sub

sub onInstalled(event as object)
    result = event.getData()
    print "[addons] instalado="; result.ok
    title = txt("Addon adicionado")
    if not result.ok then title = txt("Não foi possível adicionar")
    showDialog(title, result.message)
    refresh()
end sub
