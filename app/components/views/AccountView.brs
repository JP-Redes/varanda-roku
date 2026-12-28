sub init()
    for each id in ["about", "list", "place", "side", "sideTitle", "sideText", "panel", "url", "paper", "poll"]
        m[id] = m.top.findNode(id)
    end for
    useMenu("ajustes")
    m.closed = false
    m.exiting = false
    m.global.observeFieldScoped("syncBusy", "onSyncBusy")
    m.list.content = listRoot()
    m.list.observeField("itemSelected", "onSelected")
    m.list.observeField("itemFocused", "onFocused")
    m.poll.observeField("fire", "onPollTime")
    build()
end sub

sub settleFocus()
    m.list.setFocus(true)
end sub

sub onShow(unused = invalid as dynamic)
    m.list.setFocus(true)
    if m.login = invalid then build()
    if m.top.params.pick <> invalid and m.picked <> true then
        m.picked = true
        items = itemsOf(m.list)
        for i = 0 to items.count() - 1
            if items[i].data.action = m.top.params.pick then m.list.jumpToItem = i
        end for
    end if
end sub

sub onSynced(ok = true as dynamic)
    if m.exiting then return
    if signedIn() then
        tell(m.about, m.email + txt("Sincronizado agora."))
        if ok = false then tell(m.about, m.email + txt("A sincronização falhou. Verifique a internet e tente de novo."))
    else
        build()
    end if
end sub

sub onClose(unused = invalid as dynamic)
    m.closed = true
    m.poll.control = "stop"
    m.login = invalid
    m.global.unobserveFieldScoped("syncBusy")
    if m.exiting then m.global.syncHold = false
end sub

sub build()
    root = listRoot()
    group = listSection(root, txt("Conta"))
    if signedIn() then
        session = storeRead("session", {})
        m.email = ""
        if toText(session.email) <> "" then m.email = session.email + "     "
        m.about.text = m.email + txt("Addons, progresso, biblioteca e vistos ficam sincronizados.")
        name = ""
        if currentProfile() <> invalid then name = toText(currentProfile().name)
        group.appendChild(listNode(txt("Trocar perfil"), "", { badge: name, about: txt("Cada perfil tem a própria biblioteca e o que está assistindo. Aqui também se cria e edita."), data: { action: "profiles" } }))
        group.appendChild(listNode(txt("Sincronizar agora"), "", { about: txt("Envia e recebe addons, progresso, biblioteca e vistos. O app também faz isso sozinho."), data: { action: "sync" } }))
        group.appendChild(listNode(txt("Sair da conta"), "", { about: txt("Os dados saem desta TV e continuam na sua conta. O app pergunta antes."), data: { action: "logout" } }))
    else
        m.about.text = txt("Entre com a sua conta Nuvio para trazer seus addons, o que está assistindo e a biblioteca.")
        group.appendChild(listNode(txt("Entrar com a conta Nuvio"), "", { about: txt("Mostra um código para aprovar no celular. A senha nunca é digitada na TV."), data: { action: "login" } }))
    end if

    group = listSection(root, txt("Conteúdo"))
    group.appendChild(listNode(txt("Addons"), "", { badge: loadAddons().count().toStr(), about: txt("Trazem os catálogos e as fontes dos vídeos. Adicione pelo celular ou remova os que não usa."), data: { action: "addons" } }))
    group.appendChild(listNode(txt("Serviços"), "", { about: txt("Jellyfin, TV ao vivo, serviços pagos de torrent, TMDB, MDBList, Trakt e Simkl. Todos opcionais."), data: { action: "services" } }))
    server = txt("Conectar")
    if storeRead("torrentServer", invalid) <> invalid or storeRead("debrid", invalid) <> invalid then server = txt("Conectado")
    group.appendChild(listNode("Torrents", "", { badge: server, about: txt("Quem baixa os torrents para a TV: um aparelho da casa com o Varanda Servidor ou um serviço pago."), data: { action: "torrents" } }))

    group = listSection(root, txt("Reprodução"))
    room = ""
    if currentParty() <> invalid then room = txt("Sala aberta")
    group.appendChild(listNode(txt("Assistir junto"), "", { badge: room, about: txt("Entre com o código de uma sala e veja no mesmo ponto que os outros. Para criar uma, use o botão do player."), data: { action: "party" } }))
    if storeRead("autoPick", false) = true then
        group.appendChild(listNode(txt("Escolha da fonte"), "", { badge: txt("Automática"), about: txt("O app abre a melhor fonte sozinho. O botão Ver as fontes continua na página do título. OK troca."), data: { action: "autoPick" } }))
        names = { "": txt("Máxima"), "1080p": txt("Até 1080p"), "720p": txt("Até 720p") }
        group.appendChild(listNode(txt("Qualidade da escolha automática"), "", { badge: names[toText(storeRead("autoQuality", ""))], about: txt("O limite que o app respeita ao escolher. OK troca."), data: { action: "autoQuality" } }))
        names = { "": txt("Tanto faz"), own: txt("Dublado"), original: txt("Original") }
        group.appendChild(listNode(txt("Áudio da escolha automática"), "", { badge: names[toText(storeRead("autoVoice", ""))], about: txt("O áudio que o app prefere ao escolher. OK troca."), data: { action: "autoVoice" } }))
    else
        group.appendChild(listNode(txt("Escolha da fonte"), "", { badge: txt("Manual"), about: txt("Você escolhe em uma lista antes de cada vídeo. Na automática, o app abre a melhor. OK troca."), data: { action: "autoPick" } }))
    end if
    group.appendChild(listNode(txt("Tentar outra fonte quando uma falha"), "", { badge: onOff("autoSource"), about: txt("Se a fonte não abrir, o app passa para outra parecida, até três vezes."), data: { action: "autoSource" } }))

    group = listSection(root, txt("App"))
    names = { "": txt("Automático"), pt: "Português", en: "English", es: "Español" }
    group.appendChild(listNode(txt("Idioma"), "", { badge: names[toText(storeRead("language", ""))], about: txt("Português, inglês ou espanhol. No automático, segue o idioma da TV."), data: { action: "language" } }))
    group.appendChild(listNode(txt("Textos do TMDB no idioma do app"), "", { badge: onOff("ptTexts"), about: txt("Nomes e sinopses traduzidos. Desligado, ficam como o addon envia."), data: { action: "portuguese" } }))
    version = CreateObject("roAppInfo").GetVersion()
    group.appendChild(listNode(txt("Procurar atualização"), "", { badge: txt("Versão ") + version, about: txt("O app também avisa sozinho quando há versão nova."), data: { action: "update" } }))
    refillGroups(m.list, root)
    onFocused()
end sub

function onOff(key as string) as string
    if storeRead(key, true) = true then return txt("Ligado")
    return txt("Desligado")
end function

sub onSelected()
    if m.exiting then return
    m.picked = itemAtIndex(m.list, m.list.itemSelected).data
    action = m.picked.action
    if action = "login" then
        tell(m.about, txt("Pedindo um código…"))
        m.startTask = startTask("loginStart", {}, "onCode")
    else if action = "sync" then
        tell(m.about, m.email + txt("Sincronizando…"))
        m.global.syncRequest = "sync"
    else if action = "portuguese" then
        storeWrite("ptTexts", storeRead("ptTexts", true) <> true)
        build()
    else if action = "autoSource" then
        storeWrite("autoSource", storeRead("autoSource", true) <> true)
        build()
    else if action = "language" then
        ' A lista mostra cada idioma no nome dele: quem parou em um desconhecido acha o seu.
        showDialog(txt("Idioma"), txt("O app recomeça no idioma escolhido."), [txt("Cancelar"), txt("Automático, o da TV"), "Português", "English", "Español"], "onLanguage")
    else if action = "autoPick" then
        storeWrite("autoPick", storeRead("autoPick", false) <> true)
        build()
    else if action = "autoQuality" then
        cycle("autoQuality", ["", "1080p", "720p"])
    else if action = "autoVoice" then
        cycle("autoVoice", ["", "own", "original"])
    else if action = "profiles" then
        go("ProfilesView", { pop: 2 })
    else if action = "party" then
        go("PartyView")
    else if action = "torrents" then
        go("TorrentView")
    else if action = "addons" then
        go("AddonsView")
    else if action = "services" then
        go("ServicesView")
    else if action = "update" then
        tell(m.about, txt("Procurando uma versão nova…"))
        m.updateTask = startTask("update", { force: true }, "onUpdate")
    else if action = "logout" then
        showDialog(txt("Sair da conta?"), txt("Os dados sincronizados saem desta TV e continuam na sua conta. Os addons adicionados só nesta TV são apagados."), [txt("Cancelar"), txt("Sair")], "onLogout")
    end if
end sub

sub onLanguage()
    chosen = m.top.getScene().dialog.buttonSelected
    closeDialog()
    m.list.setFocus(true)
    if chosen < 1 then return
    language = ["", "pt", "en", "es"][chosen - 1]
    if language = toText(storeRead("language", "")) then return
    storeWrite("language", language)
    m.global.languageChanged = true
end sub

sub onFocused()
    describe(itemAtIndex(m.list, m.list.itemFocused), m.list.itemFocused)
end sub

' Cada OK passa para o valor seguinte.
sub cycle(key as string, values as object)
    at = 0
    for i = 0 to values.count() - 1
        if values[i] = toText(storeRead(key, "")) then at = i
    end for
    storeWrite(key, values[(at + 1) mod values.count()])
    build()
end sub

sub onCode(event as object)
    if m.closed then return
    result = event.getData()
    if not result.ok then
        tell(m.about, txt("O servidor da Nuvio não respondeu. Tente de novo."))
        return
    end if
    m.login = result
    m.url.text = ""
    m.paper.visible = paintQr(m.paper, result.url, 12)
    if not m.paper.visible then m.url.text = result.url
    m.panel.visible = true
    m.side.visible = false
    glide(m.panel, "opacity", 0.0, 1.0, 0.35)
    tell(m.about, txt("Aguardando a sua aprovação…"))
    if result.interval > 0 then m.poll.duration = result.interval
    m.poll.control = "start"
end sub

sub onPollTime()
    if m.login = invalid then return
    m.pollTask = startTask("loginPoll", { code: m.login.code, nonce: m.login.nonce }, "onPolled")
end sub

sub onPolled(event as object)
    if m.login = invalid then return
    status = event.getData().status
    if status = "pending" then
        m.poll.control = "start"
        return
    end if
    m.login = invalid
    m.panel.visible = false
    m.side.visible = true
    build()
    if status = "approved" then
        go("ProfilesView", { pop: 2, fresh: true })
    else
        tell(m.about, txt("O código expirou ou foi recusado. Peça outro."))
    end if
end sub

sub onUpdate(event as object)
    if not m.top.active then return
    result = event.getData()
    if not result.ok then
        tell(m.about, txt("Não foi possível consultar o GitHub agora. Tente mais tarde."))
    else if result.newer then
        go("UpdateView", { update: result })
    else
        tell(m.about, txt("Você já está na versão mais recente."))
    end if
end sub

sub onLogout()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if not confirmed then return
    beginLogout(false)
end sub

' A saída espera a sincronização em curso: ela ainda gravaria dados depois da limpeza.
sub beginLogout(force as boolean)
    m.exiting = true
    m.force = force
    tell(m.about, txt("Enviando o que falta e saindo…"))
    m.global.syncHold = true
    if not m.global.syncBusy then runLogout()
end sub

sub onSyncBusy()
    if m.exiting and not m.global.syncBusy and m.exitTask = invalid then runLogout()
end sub

sub runLogout()
    m.exitTask = startTask("logout", { force: m.force }, "onExited")
end sub

sub onExited(event as object)
    m.exitTask = invalid
    m.exiting = false
    m.global.syncHold = false
    build()
    m.list.setFocus(true)
    if not event.getData().ok then showDialog(txt("Há progresso ainda não enviado"), txt("Não consegui falar com a conta. Se sair agora, o que foi visto sem internet se perde."), [txt("Continuar na conta"), txt("Sair mesmo assim")], "onForce")
end sub

sub onForce()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if confirmed then beginLogout(true)
end sub

' Durante a saída as teclas esperam: fechar a tela deixaria a limpeza pela metade.
function onKeyEvent(key as string, press as boolean) as boolean
    if m.exiting or not press then return m.exiting
    return menuKey(key)
end function
