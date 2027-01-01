sub init()
    for each id in ["about", "list", "steps", "paper"]
        m[id] = m.top.findNode(id)
    end for
    m.list.observeField("itemSelected", "onSelected")
    m.closed = false
    paintQr(m.paper, "https://github.com/JP-Redes/varanda-roku/releases/latest", 9)
    build()
end sub

' O servidor entrega o endereço dele nesta porta, só com a tela aberta.
sub startPair()
    if m.pair <> invalid then return
    m.pair = m.top.createChild("PairTask")
    m.pair.port = 11481
    m.pair.observeField("offer", "onOffer")
    m.pair.control = "run"
end sub

sub stopPair()
    if m.pair <> invalid then m.pair.stop = true
    m.pair = invalid
end sub

sub onShow(unused = invalid as dynamic)
    m.list.setFocus(true)
    startPair()
    build()
end sub

sub onClose(unused = invalid as dynamic)
    m.closed = true
    stopPair()
end sub

sub build()
    root = listRoot()
    server = torrentServer()
    if server = invalid then
        root.appendChild(listNode("Varanda Servidor", txt("Grátis. Um computador ou celular da casa baixa e envia o vídeo para a TV. Siga os passos ao lado."), { badge: txt("Conectar"), icon: glyph("servidor"), data: { action: "help" } }))
    else
        root.appendChild(listNode(server.name, server.address.Replace("http://", "") + Chr(10) + txt("Deixe o servidor aberto enquanto assiste. OK para testar."), { badge: txt("Conectado"), icon: glyph("servidor"), data: { action: "test" } }))
        root.appendChild(listNode(txt("Desconectar o servidor"), txt("A TV deixa de usar este aparelho para os torrents."), { icon: glyph("sair"), data: { action: "off" } }))
    end if
    account = debridAccount()
    if account = invalid then
        root.appendChild(listNode(txt("Usar um serviço pago"), txt("Real-Debrid, TorBox ou Premiumize baixam por você, sem nada ligado em casa."), { badge: txt("Conectar"), icon: glyph("baixar"), data: { action: "services" } }))
    else
        root.appendChild(listNode(debridName(account.service), txt("Os torrents abrem por ele, sem nada ligado em casa. OK para abrir Serviços."), { badge: txt("Conectado"), icon: "pkg:/images/sv_" + account.service + ".png", data: { action: "services" } }))
    end if
    focused = m.list.itemFocused
    m.list.content = root
    if focused > 0 and focused < root.getChildCount() then m.list.jumpToItem = focused
end sub

sub onSelected()
    m.picked = m.list.content.getChild(m.list.itemSelected).data
    action = m.picked.action
    if action = "services" then
        ' A tela Serviços usa a mesma porta.
        stopPair()
        wanted = "realdebrid"
        if debridAccount() <> invalid then wanted = "debridOn"
        go("ServicesView", { pick: wanted })
    else if action = "test" then
        check(torrentServer())
    else if action = "off" then
        showDialog(txt("Desconectar o servidor?"), txt("Os torrents deixam de abrir por ele. Para voltar, conecte de novo pelo Varanda Servidor."), [txt("Cancelar"), txt("Desconectar")], "onLeave")
    else
        tell(m.about, txt("Esta tela já está esperando. No Varanda Servidor, escolha esta TV e use Conectar."))
    end if
end sub

sub onLeave()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if not confirmed then return
    storeDelete("torrentServer")
    build()
    tell(m.about, txt("Servidor desconectado desta TV."))
end sub

' ---- Varanda Servidor ----

' O pedido vem da rede: quem está na TV confirma.
sub onOffer()
    ' Com uma pergunta aberta, outro pedido trocaria o que a pessoa está lendo.
    if m.closed or m.top.getScene().dialog <> invalid then return
    m.offered = m.pair.offer
    showDialog(txt("Conectar a ") + m.offered.name + "?", txt("Ele pede para enviar vídeos a esta TV. Endereço: ") + m.offered.address.Replace("http://", ""), [txt("Cancelar"), txt("Conectar")], "onOffered")
end sub

sub onOffered()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if confirmed then check(m.offered)
end sub

sub check(server as object)
    m.checking = server
    tell(m.about, txt("Procurando o servidor…"))
    m.task = startTask("torrentCheck", { server: server }, "onChecked")
end sub

sub onChecked(event as object)
    state = event.getData().state
    if state = "denied" then
        tell(m.about, txt("O servidor desconectou esta TV. Nele, escolha esta TV e use Conectar."))
        return
    else if state <> "on" then
        tell(m.about, txt("O servidor não respondeu. Confira se ele está aberto e se o firewall permite a rede de casa."))
        return
    end if
    storeWrite("torrentServer", m.checking)
    build()
    tell(m.about, txt("Conectado. Os torrents já aparecem na lista de fontes."))
end sub
