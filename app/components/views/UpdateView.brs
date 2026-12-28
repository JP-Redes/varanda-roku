' Aviso de versão nova, aberto por cima da tela atual. params.update vem de tasks/update.brs.
sub init()
    for each id in ["title", "current", "notes", "buttons", "paper", "steps"]
        m[id] = m.top.findNode(id)
    end for
    m.top.findNode("panel").blendColor = "0x1A1D24FF"
    m.choice = 0
    x = 0
    for each text in [txt("Lembrar depois"), txt("Ignorar esta versão")]
        button = m.buttons.createChild("Group")
        button.translation = [x, 0]
        back = button.createChild("Poster")
        back.uri = "pkg:/images/cartao.9.png"
        back.width = 384
        back.height = 78
        label = button.createChild("Label")
        label.font = face("strong", 30)
        label.width = 384
        label.height = 78
        label.horizAlign = "center"
        label.vertAlign = "center"
        label.text = text
        x = x + 408
    end for
    paint()
end sub

sub onShow(unused = invalid as dynamic)
    update = m.top.params.update
    m.title.text = "Varanda " + update.version + txt(" disponível")
    m.current.text = txt("Nesta TV: versão ") + update.current
    m.notes.text = update.notes
    if update.notes = "" then m.notes.text = txt("Esta versão não tem notas.")
    if not paintQr(m.paper, "https://github.com/JP-Redes/varanda-roku/releases/latest", 9) then m.paper.visible = false
    m.paper.translation = [1410 - m.paper.width / 2, 216]
    address = txt("http:// e o IP da TV")
    addresses = CreateObject("roDeviceInfo").GetIPAddrs()
    for each name in addresses
        address = "http://" + addresses[name]
    end for
    m.steps.text = txt("1. Aponte a câmera e baixe o varanda.zip.") + Chr(10) + txt("2. No navegador, abra ") + address + txt(" e envie o arquivo.") + Chr(10) + txt("Sua conta e seu progresso continuam.")
    m.top.setFocus(true)
    announce(m.title.text + ". " + m.notes.text)
end sub

' "Lembrar depois" e a tecla voltar adiam por três dias.
sub onClose(unused = invalid as dynamic)
    until = nowSeconds() + 259200
    if m.ignored = true then until = 2147483000
    storeWrite("update", { version: m.top.params.update.version, until: until })
end sub

sub paint()
    for i = 0 to 1
        button = m.buttons.getChild(i)
        focused = i = m.choice
        button.getChild(0).blendColor = corPainel()
        button.getChild(1).color = corClara()
        if focused then
            button.getChild(0).blendColor = corClara()
            button.getChild(1).color = corTinta()
            if m.top.active then announce(button.getChild(1).text)
        end if
    end for
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "left" or key = "right" then
        m.choice = 0
        if key = "right" then m.choice = 1
        paint()
    else if key = "OK" then
        m.ignored = m.choice = 1
        m.top.nav = { pop: 1 }
    else
        return false
    end if
    return true
end function
