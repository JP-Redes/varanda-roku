' Serviços opcionais: Jellyfin, Emby, Plex, listas de TV ao vivo, Trakt, Simkl, notas do MDBList e os serviços pagos de torrent.
sub init()
    for each id in ["about", "list", "place", "side", "sideTitle", "sideText", "phone", "phoneTitle", "phonePaper", "phonePin", "phoneAddress", "login", "loginTitle", "loginLead", "loginPaper", "loginCode", "loginPage", "poll"]
        m[id] = m.top.findNode(id)
    end for
    m.loginCode.font = face("display", 75)
    m.list.observeField("itemSelected", "onSelected")
    m.list.observeField("itemFocused", "onFocused")
    m.poll.observeField("fire", "onPollTime")
    m.closed = false
    m.asking = ""
    m.wanted = ""
    m.phonePin.text = (99999 + Rnd(900000)).toStr()
    m.note = m.about.text
    m.denied = 0
    ' O Varanda Servidor configura por esta porta, só com a tela aberta e depois do sim na TV.
    m.desk = m.top.createChild("PairTask")
    m.desk.port = 11481
    m.desk.desk = true
    m.desk.observeField("knock", "onKnock")
    m.desk.observeField("order", "onOrder")
    build()
    m.desk.control = "run"
end sub

' Aviso no alto da tela, que o app do celular ou do computador também mostra.
sub say(text as string)
    tell(m.about, text)
    m.note = text
    publish()
end sub

sub publish()
    m.desk.board = deskBoard(m.note, m.entry)
end sub

sub onShow(unused = invalid as dynamic)
    m.list.setFocus(true)
    wanted = toText(m.top.params.pick)
    if wanted <> "" then
        lookOnly = m.top.params.look = true
        m.top.params = {}
        jumpTo(wanted)
        if not lookOnly and needsText(wanted) then ask(wanted)
    end if
end sub

sub onClose(unused = invalid as dynamic)
    m.closed = true
    endLogin()
    m.desk.stop = true
    if m.pair <> invalid then m.pair.stop = true
end sub

' Leva o foco ao serviço. Devolve false se ele não está na lista: já conectado.
function jumpTo(action as string) as boolean
    items = itemsOf(m.list)
    for i = 0 to items.count() - 1
        if items[i].data.action = action then
            m.list.jumpToItem = i
            return true
        end if
    end for
    return false
end function

' Os grupos e a ordem são os mesmos do Varanda Servidor (servidor/src/services.rs).
sub build()
    root = listRoot()
    group = listSection(root, txt("Vídeos e canais"))
    for each kind in serverKinds()
        account = serverAccount(kind)
        if account = invalid then
            addService(group, serverName(kind), txt("Conectar"), txt("Filmes e séries do seu próprio servidor, junto com os addons."), { action: kind })
        else
            addService(group, serverName(kind), txt("Conectado"), joinText([account.server, account.name], "     ") + Chr(10) + txt("OK para testar ou desconectar."), { action: kind + "On", server: kind })
        end if
    end for
    addService(group, txt("TV ao vivo"), iptvLists().count().toStr() + txt(" de 5"), txt("Lista M3U, ou servidor, usuário e senha do seu provedor (Xtream). OK para adicionar."), { action: "iptv" })
    for each url in iptvLists()
        addService(group, listName(url), txt("Conectado"), txt("Os canais aparecem em TV ao vivo, no menu do Início. OK para remover."), { action: "iptvOn", url: url })
    end for
    if iptvLists().count() > 0 then
        if toText(storeRead("iptvGuide", "")) = "" then
            addService(group, txt("Endereço do guia"), txt("Automático"), txt("A programação vem do provedor ou da lista. Se faltar, informe um endereço XMLTV."), { action: "guide" })
        else
            addService(group, txt("Endereço do guia"), txt("Conectado"), txt("Endereço XMLTV de ") + hostOf(storeRead("iptvGuide", "")) + txt(". OK para voltar ao automático."), { action: "guideOn", key: "iptvGuide" })
            if toText(storeRead("iptvGuide2", "")) = "" then
                addService(group, txt("Segundo guia"), txt("Adicionar"), txt("Completa a programação dos canais que faltam no primeiro."), { action: "guide" })
            else
                addService(group, txt("Segundo guia"), txt("Conectado"), txt("Endereço XMLTV de ") + hostOf(storeRead("iptvGuide2", "")) + txt(". OK para remover."), { action: "guideOn", key: "iptvGuide2" })
            end if
        end if
    end if

    group = listSection(root, txt("Torrents"))
    debrid = debridAccount()
    for each service in debridServices()
        if debrid <> invalid and debrid.service = service then
            addService(group, debridName(service), txt("Conectado"), txt("Os torrents abrem por ele, sem nada ligado em casa. OK para testar, desconectar ou ver seus arquivos."), { action: "debridOn", service: service })
        else
            addService(group, debridName(service), txt("Conectar"), txt("Serviço pago. Baixa o torrent nos servidores dele e entrega o link pronto para a TV."), { action: service })
        end if
    end for

    group = listSection(root, txt("Catálogos e notas"))
    if toText(storeRead("tmdbKey", "")) = "" then
        addService(group, "TMDB", txt("Conectar"), txt("Abre as pastas de coleções que usam o TMDB. Pede uma chave gratuita."), { action: "tmdb" })
    else
        addService(group, "TMDB", txt("Conectado"), txt("A chave está nesta TV. OK para desconectar."), { action: "tmdbOn" })
    end if
    if toText(storeRead("collectionsUrl", "")) = "" then
        addService(group, txt("Coleções de um arquivo"), txt("Conectar"), txt("As da conta Nuvio já aparecem no Início. Aqui entra um arquivo exportado pelo Nuvio."), { action: "collections" })
    else
        addService(group, txt("Coleções de um arquivo"), txt("Conectado"), txt("De ") + hostOf(storeRead("collectionsUrl", "")) + txt(". OK para remover."), { action: "collectionsOn" })
    end if
    if toText(storeRead("mdblist", "")) = "" then
        addService(group, txt("Notas do MDBList"), txt("Conectar"), txt("Rotten Tomatoes, Metacritic, Letterboxd e outras na página do título. Pede uma chave gratuita."), { action: "mdblist" })
    else
        addService(group, txt("Notas do MDBList"), txt("Conectado"), txt("As notas aparecem na página do título. OK para desconectar."), { action: "mdblistOn" })
    end if

    group = listSection(root, txt("Histórico"))
    for each site in ["trakt", "simkl"]
        if historyAccount(site) <> invalid then
            addService(group, historyName(site), txt("Conectado"), txt("O que você termina de ver neste perfil vai para o seu histórico. OK para desconectar."), { action: site + "On", site: site })
        else if site = "trakt" then
            addService(group, "Trakt", txt("Conectar"), txt("Histórico do que você termina de ver e a sua lista “Quero ver” no Início. Pede uma chave gratuita da sua conta."), { action: site })
        else
            addService(group, "Simkl", txt("Conectar"), txt("Histórico do que você termina de ver neste perfil. Pede uma chave gratuita da sua conta."), { action: site })
        end if
    end for
    refillGroups(m.list, root)
    onFocused()
    publish()
end sub

sub addService(group as object, name as string, state as string, about as string, data as object)
    group.appendChild(listNode(name, "", { badge: state, about: about, icon: serviceIcon(data), data: data }))
end sub

function serviceIcon(data as object) as string
    name = toText(data.service, data.action)
    if Right(name, 2) = "On" then name = Left(name, Len(name) - 2)
    return "pkg:/images/sv_" + name + ".png"
end function

sub onFocused()
    describe(itemAtIndex(m.list, m.list.itemFocused), m.list.itemFocused)
end sub

' O pedido em andamento ocupa o lugar da descrição e continua se o foco andar: só Voltar o cancela.
sub showSide()
    m.side.visible = not (m.phone.visible or m.login.visible)
end sub

sub onSelected()
    m.picked = itemAtIndex(m.list, m.list.itemSelected).data
    action = m.picked.action
    if m.entry <> invalid and (action = "jellyfin" or action = "emby") and m.entry.service = action then
        askUser()
    else if m.asking = action then
        typeText(action)
    else if needsText(action) then
        ask(action)
    else if historyName(action) <> "" or debridName(action) <> "" or action = "plex" then
        askCode(action)
    else if action = "debridOn" then
        showDialog(debridName(m.picked.service), txt("A conta está conectada a esta TV."), [txt("Testar"), txt("Desconectar"), txt("Ver meus arquivos"), txt("Cancelar")], "onDebrid")
    else if m.picked.server <> invalid then
        showDialog(serverName(m.picked.server), txt("Este servidor está conectado a esta TV."), [txt("Testar"), txt("Desconectar"), txt("Cancelar")], "onServer")
    else if action = "iptvOn" then
        showDialog(txt("Remover a lista de ") + hostOf(m.picked.url) + "?", txt("Os canais dela saem da TV ao vivo."), [txt("Cancelar"), txt("Remover")], "onRemoveList")
    else if action = "tmdbOn" then
        showDialog(txt("Desconectar o TMDB?"), txt("A chave é apagada desta TV. As pastas de coleções que usam o TMDB deixam de abrir."), [txt("Cancelar"), txt("Desconectar")], "onTmdbOff")
    else if action = "collectionsOn" then
        showDialog(txt("Remover as coleções do arquivo?"), txt("As pastas dele saem do Início e o endereço é apagado desta TV."), [txt("Cancelar"), txt("Remover")], "onCollectionsOff")
    else if action = "guideOn" then
        showDialog(txt("Voltar ao guia automático?"), txt("O endereço XMLTV é apagado desta TV."), [txt("Cancelar"), txt("Apagar")], "onGuideOff")
    else if m.picked.site <> invalid then
        showDialog(txt("Desconectar o ") + historyName(m.picked.site) + "?", txt("O histórico que já está lá continua. As chaves servem para todos os perfis desta TV."), [txt("Cancelar"), txt("Desconectar"), txt("Desconectar e apagar as chaves")], "onHistoryOff")
    else if action = "mdblistOn" then
        showDialog(txt("Desconectar o MDBList?"), txt("A chave é apagada desta TV e as notas saem da página do título."), [txt("Cancelar"), txt("Desconectar")], "onMdblistOff")
    end if
end sub

sub askCode(service as string, keys = "" as string)
    endAsk()
    endLogin()
    m.wanted = service
    if historyName(service) <> "" then
        say(txt("Pedindo um código ao ") + historyName(service) + "…")
        m.startTask = startTask("historyStart", { site: service, keys: keys }, "onEntry")
    else if service = "plex" then
        say(txt("Pedindo um código ao ") + "Plex…")
        m.startTask = startTask("serverStart", { kind: service }, "onEntry")
    else
        say(txt("Pedindo um código ao ") + debridName(service) + "…")
        m.startTask = startTask("debridStart", { service: service }, "onEntry")
    end if
end sub

' ---- Pelo app do celular ou do computador ----

sub onKnock()
    if m.closed or m.top.getScene().dialog <> invalid or m.denied >= 3 then return
    m.knock = m.desk.knock
    m.desk.waiting = m.knock.key + " " + m.knock.from
    ' O nome é o próprio aparelho que diz; o endereço, não.
    showDialog(txt("Configurar por ") + m.knock.name + "?", txt("Endereço do aparelho: ") + m.knock.from + Chr(10) + txt("Enquanto esta tela estiver aberta, esse aparelho poderá conectar serviços a esta TV."), [txt("Cancelar"), txt("Permitir")], "onKnocked")
end sub

sub onKnocked()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    m.desk.waiting = ""
    if confirmed then
        m.denied = 0
        m.desk.allowed = m.knock.key + " " + m.knock.from
        m.guest = m.knock.name
        say(txt("Pronto. Continue em ") + m.knock.name + ".")
    else
        m.denied = m.denied + 1
    end if
end sub

sub onOrder()
    if m.closed then return
    order = m.desk.order
    if m.top.getScene().dialog <> invalid then
        say(txt("Feche o aviso aberto na TV e tente de novo."))
        return
    end if
    endAsk()
    endLogin()
    if order.service = "addon" then
        ' Um addon escolhe o que a TV abre: além da permissão ao aparelho, cada um é confirmado.
        m.addonUrl = canonicalAddonUrl(order.text)
        say(txt("Confirme o addon na TV."))
        showDialog(txt("Adicionar este addon?"), txt("Enviado por ") + m.guest + ": " + addonNotice(m.addonUrl), [txt("Cancelar"), txt("Adicionar")], "onAddonAnswer")
    else if not jumpTo(order.service) then
        say(txt("Esse serviço já está conectado. Para trocar a conta, desconecte na TV."))
    else if (order.service = "jellyfin" or order.service = "emby") and serverAddress(order.text) <> "" then
        ' A senha do servidor será digitada para esse servidor: a pessoa confere qual é.
        m.offered = { action: order.service, text: serverAddress(order.text) }
        say(txt("Confirme o servidor na TV."))
        showDialog(askTexts(order.service).title + "?", txt("Enviado por ") + m.guest + ": " + m.offered.text, [txt("Cancelar"), txt("Conectar")], "onServerAnswer")
    else if needsText(order.service) or (historyName(order.service) <> "" and order.text <> "") then
        apply(order.service, order.text)
    else
        askCode(order.service)
    end if
end sub

sub onServerAnswer()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if confirmed then apply(m.offered.action, m.offered.text) else say(txt("O servidor não foi conectado."))
end sub

sub onAddonAnswer()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if confirmed then
        say(txt("Procurando o addon…"))
        m.addonTask = startTask("install", { url: m.addonUrl }, "onAddon")
    else
        say(txt("O addon não foi adicionado."))
    end if
end sub

sub onAddon(event as object)
    if not m.closed then say(event.getData().message)
end sub

' ---- Texto pelo celular ou pelo teclado ----

function askTexts(action as string) as object
    if action = "jellyfin" then return { title: txt("Conectar o Jellyfin"), lead: txt("Digite o endereço do servidor e confirme na TV."), label: txt("Endereço do servidor"), example: "192.168.0.10:8096" }
    if action = "emby" then return { title: txt("Conectar o Emby"), lead: txt("Digite o endereço do servidor e confirme na TV."), label: txt("Endereço do servidor"), example: "192.168.0.10:8096" }
    if action = "iptv" then return { title: txt("Adicionar TV ao vivo"), lead: txt("Cole o link da lista M3U ou preencha o servidor, o usuário e a senha do seu provedor. Depois confirme na TV."), label: txt("Link da lista M3U"), example: "https://…/lista.m3u" }
    if action = "tmdb" then return { title: txt("Conectar o TMDB"), lead: txt("Crie uma conta gratuita em themoviedb.org. A chave está em Configurações, API, como Chave da API."), label: txt("Chave da API"), example: txt("32 letras e números") }
    if action = "collections" then return { title: txt("Coleções de um arquivo"), lead: txt("Cole o endereço do arquivo JSON exportado pelo Nuvio e confirme na TV."), label: txt("Endereço do arquivo"), example: "https://…/colecoes.json" }
    if action = "trakt" then return { title: txt("Conectar o Trakt"), lead: txt("Entre em app.trakt.tv/settings/apps/api e crie um aplicativo com qualquer nome. Copie o Client ID dele e cole aqui. Depois confirme na TV."), label: "Client ID", example: txt("letras e números") }
    if action = "simkl" then return { title: txt("Conectar o Simkl"), lead: txt("Entre em simkl.com/settings/developer e crie um aplicativo com qualquer nome. Copie o Client ID dele e cole aqui. Depois confirme na TV."), label: "Client ID", example: txt("64 letras e números") }
    if action = "guide" then return { title: txt("Endereço do guia"), lead: txt("Cole o endereço de um guia XMLTV e confirme na TV. Arquivos .xml.gz também servem."), label: txt("Endereço do guia"), example: "https://…/guia.xml" }
    if action = "premiumize" then return { title: txt("Conectar o Premiumize"), lead: txt("A chave está em premiumize.me, na página Account, como API key."), label: txt("Chave (API key)"), example: txt("letras e números") }
    return { title: txt("Notas do MDBList"), lead: txt("Crie uma conta gratuita em mdblist.com. A chave está em Preferences, API Access."), label: txt("Chave (API Key)"), example: txt("letras e números") }
end function

sub ask(action as string)
    endLogin()
    m.asking = action
    texts = askTexts(action)
    texts.login = action = "iptv"
    if m.pair = invalid then
        m.pair = m.top.createChild("PairTask")
        m.pair.pin = m.phonePin.text
        m.pair.observeField("address", "onAddress")
        m.pair.observeField("submitted", "onSubmitted")
        m.pair.observeField("pin", "onNewPin")
        m.pair.observeField("state", "onPairState")
        m.pair.setFields(texts)
        m.pair.control = "run"
    else
        m.pair.setFields(texts)
    end if
    m.phoneTitle.text = texts.title
    m.phone.visible = true
    showSide()
    glide(m.phone, "opacity", 0.0, 1.0, 0.35)
    say(texts.title + txt(" pelo celular, ao lado, ou aperte OK de novo para digitar."))
end sub

sub endAsk()
    m.asking = ""
    m.phone.visible = false
    showSide()
end sub

sub onAddress()
    m.phoneAddress.text = m.pair.address.Replace("http://", "")
    m.phonePaper.visible = paintQr(m.phonePaper, m.pair.address + "/?c=" + m.phonePin.text, 9)
end sub

' Alguém errou demais tentando adivinhar: a escuta trocou o código.
sub onNewPin()
    m.phonePin.text = m.pair.pin
    if m.pair.address <> "" then onAddress()
end sub

sub onPairState()
    if m.pair.state = "stop" and m.pair.address = "" then m.phoneAddress.text = txt("Indisponível agora.")
end sub

' O pedido vem da rede: quem está na TV confirma.
sub onSubmitted()
    if m.asking = "" then return
    m.offered = { action: m.asking, text: m.pair.submitted.Trim() }
    ' No Xtream o texto traz a senha: mostra só o servidor.
    what = hostOf(m.offered.text.Split(" ")[0])
    if what = "" and m.offered.action = "iptv" then what = m.offered.text.Split(" ")[0]
    if what = "" then what = m.offered.text
    if m.offered.action = "mdblist" or m.offered.action = "premiumize" or m.offered.action = "tmdb" then what = txt("chave terminada em ") + Right(m.offered.text, 4)
    if historyName(m.offered.action) <> "" then what = txt("chaves do ") + historyName(m.offered.action)
    showDialog(askTexts(m.offered.action).title + "?", txt("Enviado pelo celular: ") + what, [txt("Cancelar"), txt("Confirmar")], "onOffered")
end sub

sub onOffered()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if confirmed then apply(m.offered.action, m.offered.text)
end sub

sub typeText(action as string)
    if action = "iptv" then
        showDialog(txt("Adicionar TV ao vivo"), txt("Escolha o que o seu provedor mandou."), [txt("Link da lista M3U"), txt("Servidor, usuário e senha"), txt("Cancelar")], "onWay")
        return
    end if
    typeOne(action)
end sub

sub onWay()
    chosen = m.top.getScene().dialog.buttonSelected
    closeDialog()
    if chosen = 0 then
        soon("typeList")
    else if chosen = 1 then
        m.boxes = []
        soon("typeBox")
    end if
end sub

' Um diálogo só abre depois que o anterior terminou de fechar.
sub soon(name as string)
    m.nextDialog = m.top.createChild("Timer")
    m.nextDialog.duration = 0.3
    m.nextDialog.observeField("fire", name)
    m.nextDialog.control = "start"
end sub

sub typeList()
    if not m.closed then typeOne("iptv")
end sub

' Servidor, usuário e senha, um teclado para cada.
sub typeBox()
    if m.closed then return
    names = [txt("Servidor"), txt("Usuário"), txt("Senha")]
    helps = [txt("Como o provedor mandou, por exemplo http://servidor:8080."), txt("O que o provedor deu."), txt("A que o provedor deu.")]
    at = m.boxes.count()
    keyboard(names[at], helps[at] + txt(" O teclado do app Roku no celular também escreve aqui."), "onBox")
end sub

sub onBox()
    text = typed()
    if text = invalid then return
    if text <> "" then m.boxes.push(text)
    if m.boxes.count() < 3 then
        soon("typeBox")
    else
        apply("iptv", loginText(m.boxes[0], m.boxes[1], m.boxes[2]))
    end if
end sub

sub typeOne(action as string)
    texts = askTexts(action)
    keyboard(texts.title, texts.lead.Replace(txt(" e confirme na TV"), "").Replace(txt(" Depois confirme na TV."), "") + txt(" O teclado do app Roku no celular também escreve aqui."), "onTyped")
end sub

sub keyboard(title as string, message as string, onButton as string, secret = false as boolean)
    dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    dialog.title = title
    dialog.message = [message]
    dialog.buttons = [txt("Continuar"), txt("Cancelar")]
    if secret then dialog.textEditBox.secureMode = true
    dialog.observeField("buttonSelected", onButton)
    m.top.getScene().dialog = dialog
end sub

' Texto do teclado; invalid quando a pessoa cancela.
function typed() as dynamic
    dialog = m.top.getScene().dialog
    text = invalid
    if dialog.buttonSelected = 0 then text = dialog.text.Trim()
    closeDialog()
    return text
end function

sub onTyped()
    action = m.asking
    text = typed()
    if text <> invalid and text <> "" and action <> "" then apply(action, text)
end sub

sub apply(action as string, text as string)
    endAsk()
    if historyName(action) <> "" then
        askCode(action, text)
    else if action = "jellyfin" or action = "emby" then
        say(txt("Procurando o servidor…"))
        m.wanted = action
        m.startTask = startTask("serverStart", { kind: action, address: text }, "onEntry")
    else if action = "mdblist" then
        say(txt("Conferindo a chave…"))
        m.keyTask = startTask("mdblistKey", { key: text }, "onMdblist")
    else if action = "premiumize" then
        say(txt("Conferindo a chave no Premiumize…"))
        m.keyTask = startTask("debridKey", { key: text }, "onDebridState")
    else if action = "tmdb" then
        say(txt("Conferindo a chave…"))
        m.keyTask = startTask("tmdbKey", { key: text }, "onTmdb")
    else if action = "collections" then
        say(txt("Lendo o arquivo…"))
        m.collectionsUrl = text
        m.keyTask = startTask("collectionsImport", { url: text }, "onCollections")
    else if action = "guide" then
        if not CreateObject("roRegex", "^https?://[^/\s]+/\S+$", "i").IsMatch(text) then
            say(txt("Esse endereço não parece um guia. Ele começa com http:// ou https://."))
            return
        end if
        ' O segundo endereço entra ao lado do primeiro; com os dois ocupados, troca o segundo.
        place = "iptvGuide"
        first = toText(storeRead("iptvGuide", ""))
        if first <> "" and first <> text then place = "iptvGuide2"
        storeWrite(place, text)
        build()
        say(txt("Lendo o guia. Pode levar um minuto…"))
        m.guideTask = startTask("guideLoad", {}, "onGuide")
    else
        state = addIptv(text)
        if state = "ok" then
            build()
            say(txt("Carregando os canais…"))
            m.listTask = startTask("channels", { lists: true }, "onChannels")
        else if state = "many" then
            say(txt("São no máximo 5 listas. Remova uma antes."))
        else if state = "full" then
            say(txt("A memória do app na Roku está cheia. Remova um addon e tente de novo."))
        else
            say(txt("Esse endereço não parece uma lista. Ele começa com http:// ou https://."))
        end if
    end if
end sub

sub onTmdb(event as object)
    if m.closed then return
    build()
    state = event.getData().state
    if state = "active" then
        say(txt("Tudo certo. As pastas que usam o TMDB já abrem."))
    else if state = "denied" then
        say(txt("O TMDB recusou essa chave. Use a Chave da API, com 32 letras e números."))
    else if state = "full" then
        say(txt("A memória do app na Roku está cheia. Remova um addon e tente de novo."))
    else
        say(txt("O TMDB não respondeu. Confira a internet da TV e tente de novo."))
    end if
end sub

sub onCollections(event as object)
    if m.closed then return
    result = event.getData()
    if not result.ok then
        say(txt("Não achei coleções nesse endereço. Ele precisa abrir direto o arquivo JSON."))
        return
    end if
    storeWrite("collectionsUrl", m.collectionsUrl)
    build()
    say(txt("Pronto: ") + result.count.toStr() + txt(" coleções no Início."))
end sub

sub onGuide(event as object)
    if m.closed then return
    result = event.getData()
    if result.programs > 0 then
        say(txt("Pronto: ") + result.programs.toStr() + txt(" programas para os seus canais."))
    else if result.failed > 0 then
        say(txt("O guia não respondeu ou não é um arquivo XMLTV. Confira o endereço."))
    else
        say(txt("O guia abriu, mas não tem os seus canais."))
    end if
end sub

sub onChannels(event as object)
    if m.closed then return
    result = event.getData()
    if result.failed > 0 then
        say(txt("Foi salvo, mas não respondeu. Confira o endereço e, no Xtream, o usuário e a senha."))
    else
        say(txt("Pronto: ") + result.list.count().toStr() + txt(" canais em TV ao vivo, no menu do Início."))
    end if
end sub

sub onMdblist(event as object)
    if m.closed then return
    build()
    state = event.getData().state
    if state = "active" then
        say(txt("Tudo certo. As notas aparecem na página de cada filme e série."))
    else if state = "denied" then
        say(txt("O MDBList recusou essa chave. Confira e tente de novo."))
    else if state = "full" then
        say(txt("A memória do app na Roku está cheia. Remova um addon e tente de novo."))
    else
        say(txt("O MDBList não respondeu. Confira a internet da TV e tente de novo."))
    end if
end sub

' ---- Código aprovado no celular ----

sub onEntry(event as object)
    if m.closed then return
    entry = event.getData()
    if entry.state <> "ok" then
        m.wanted = ""
        if entry.state = "address" then
            say(txt("Esse endereço não parece certo. Exemplo: 192.168.0.10:8096"))
        else if entry.state = "keys" then
            say(txt("O site não aceitou essas chaves. Confira se copiou tudo e tente de novo."))
        else if entry.state = "full" then
            say(txt("A memória do app na Roku está cheia. Remova um addon e tente de novo."))
        else
            say(txt("Sem resposta. Confira o endereço, a rede da TV e se o serviço está no ar."))
        end if
        return
    end if
    ' A pessoa desistiu ou pediu outro serviço enquanto a resposta vinha.
    if m.wanted <> entry.service then return
    m.entry = entry
    if entry.quick = false then
        askUser()
        return
    end if
    m.entryClock = CreateObject("roTimespan")
    name = debridName(entry.service)
    if name = "" then name = historyName(entry.service)
    if name = "" then name = serverName(entry.service)
    m.loginTitle.text = txt("Entrar no ") + name
    m.loginLead.text = txt("Aponte a câmera do celular e aprove esta TV na sua conta.")
    m.loginPage.text = txt("Ou abra ") + entry.page.Replace("https://", "") + txt(" e digite o código acima.")
    ' No Real-Debrid o QR abre a página, mas o código ainda é digitado.
    if entry.link = entry.page then m.loginPage.text = txt("Digite este código na página que abrir: ") + entry.page.Replace("https://", "")
    if entry.service = "jellyfin" then
        ' O nome vem do servidor, que pode dizer qualquer coisa. O endereço é o que a TV usa.
        m.loginTitle.text = hostOf(entry.url)
        m.loginLead.text = txt("No Jellyfin do celular ou do computador, abra Conexão rápida e digite:")
        m.loginPage.text = txt("Prefere usuário e senha? Aperte OK de novo.")
    end if
    m.loginPaper.visible = paintQr(m.loginPaper, entry.link, 9)
    m.loginCode.text = entry.code
    m.login.visible = true
    showSide()
    glide(m.login, "opacity", 0.0, 1.0, 0.35)
    say(txt("Aguardando a sua aprovação…"))
    announce(txt("Código ") + entry.code)
    m.poll.duration = 5
    if entry.interval > 5 then m.poll.duration = entry.interval
    m.poll.control = "start"
end sub

sub onPollTime()
    if m.entry = invalid then return
    if m.entryClock.TotalSeconds() > m.entry.life then
        endLogin()
        say(txt("O código venceu. Escolha o serviço de novo para receber outro."))
        return
    end if
    action = m.entry.service + "Poll"
    if debridName(m.entry.service) <> "" then action = "debridPoll"
    if historyName(m.entry.service) <> "" then action = "historyPoll"
    if serverName(m.entry.service) <> "" then action = "serverPoll"
    m.pollTask = startTask(action, m.entry, "onPolled")
end sub

sub onPolled(event as object)
    if m.entry = invalid then return
    status = event.getData().status
    if status = "pending" or status = "slow" then
        if status = "slow" then m.poll.duration = m.poll.duration + 5
        m.poll.control = "start"
        return
    end if
    onLogged(status)
end sub

sub onLogged(status as string)
    service = m.entry.service
    endLogin()
    build()
    if status = "approved" and debridName(service) <> "" then
        say(txt("Conta conectada. Conferindo a assinatura…"))
        m.checkTask = startTask("debridCheck", {}, "onDebridState")
    else if status = "approved" then
        done = historyName(service) + txt(" conectado. O que você terminar de ver neste perfil vai para o seu histórico.")
        if serverName(service) <> "" then done = serverName(service) + txt(" conectado. Os títulos dele já aparecem no Início, em Explorar e nas fontes.")
        say(done)
    else if status = "full" then
        say(txt("A memória do app na Roku está cheia. Remova um addon e tente de novo."))
    else if status = "keys" then
        say(txt("O site não aceitou essas chaves. Confira se copiou tudo e tente de novo."))
    else if status = "denied" then
        say(txt("O servidor recusou. Confira o usuário e a senha."))
    else if status = "offline" then
        say(txt("O servidor não respondeu. Tente de novo."))
    else
        say(txt("O código venceu ou foi recusado. Escolha o serviço de novo para receber outro."))
    end if
end sub

sub endLogin()
    m.entry = invalid
    m.wanted = ""
    m.poll.control = "stop"
    m.login.visible = false
    showSide()
    publish()
end sub

' ---- Usuário e senha do Jellyfin e do Emby ----

sub askUser()
    m.poll.control = "stop"
    m.loginEntry = m.entry
    say(txt("Falta o usuário e a senha do servidor. Digite na TV."))
    keyboard(txt("Usuário do ") + serverName(m.entry.service), txt("O mesmo que você usa no servidor ") + hostOf(m.entry.url) + " (" + m.entry.server + ").", "onUser")
    watchKeyboard()
end sub

' Voltar fecha o teclado sem apertar botão nenhum: a espera pelo código recomeça de onde parou.
sub watchKeyboard()
    m.typing = true
    m.top.getScene().dialog.observeField("wasClosed", "onKeyboardClosed")
end sub

sub onKeyboardClosed()
    if m.closed or not m.typing = true then return
    m.typing = false
    if m.entry <> invalid and m.entry.quick = true then
        say(txt("Aguardando a sua aprovação…"))
        m.poll.control = "start"
    else
        endLogin()
        say(txt("Conexão cancelada."))
    end if
end sub

sub onUser()
    m.typing = false
    user = typed()
    if user = invalid or user = "" then
        endLogin()
        say(txt("Conexão cancelada."))
        return
    end if
    m.user = user
    m.nextDialog = m.top.createChild("Timer")
    m.nextDialog.duration = 0.3
    m.nextDialog.observeField("fire", "askPassword")
    m.nextDialog.control = "start"
end sub

' O segundo teclado espera o primeiro terminar de fechar.
sub askPassword()
    keyboard(txt("Senha de ") + m.user, txt("Deixe em branco se o usuário não tiver senha."), "onPassword", true)
    watchKeyboard()
end sub

sub onPassword()
    m.typing = false
    password = typed()
    m.login.visible = false
    if password = invalid then
        endLogin()
        say(txt("Conexão cancelada."))
        return
    end if
    m.entry = m.loginEntry
    say(txt("Entrando…"))
    params = {}
    params.append(m.loginEntry)
    params.append({ user: m.user, password: password })
    m.loginTask = startTask("serverLogin", params, "onPassed")
end sub

sub onPassed(event as object)
    if m.closed or m.entry = invalid then return
    onLogged(event.getData().status)
end sub

' ---- Desligar ----

sub onServer()
    chosen = m.top.getScene().dialog.buttonSelected
    closeDialog()
    if chosen = 0 then
        say(txt("Falando com o servidor…"))
        m.checkTask = startTask("serverCheck", { kind: m.picked.server }, "onServerState")
    else if chosen = 1 then
        m.leaveTask = startTask("serverLeave", { kind: m.picked.server }, "onLeft")
        m.leaveTask.observeField("state", "onLeft")
        say(serverName(m.picked.server) + txt(" desconectado desta TV."))
    end if
end sub

sub onLeft()
    if not m.closed then build()
end sub

sub onServerState(event as object)
    if m.closed then return
    state = event.getData().state
    if state = "active" then
        say(txt("Tudo certo: o servidor respondeu."))
    else if state = "denied" then
        say(txt("O servidor recusou o acesso. Desconecte e entre de novo."))
    else
        say(txt("O servidor não respondeu. Confira se ele está ligado e na mesma rede."))
    end if
end sub

sub onDebrid()
    chosen = m.top.getScene().dialog.buttonSelected
    closeDialog()
    name = debridName(m.picked.service)
    if chosen = 0 then
        say(txt("Falando com o ") + name + "…")
        m.checkTask = startTask("debridCheck", {}, "onDebridState")
    else if chosen = 1 then
        storeDelete("debrid")
        build()
        say(name + txt(" desconectado desta TV. Para tirar o acesso de vez, use também o site do serviço."))
    else if chosen = 2 then
        go("CloudView")
    end if
end sub

sub onDebridState(event as object)
    if m.closed then return
    build()
    state = event.getData().state
    if state = "active" then
        say(txt("Tudo certo: a assinatura está ativa e os torrents já aparecem nas fontes."))
    else if state = "free" then
        say(txt("A conta entrou, mas está sem assinatura. O serviço deve recusar os vídeos."))
    else if state = "denied" then
        say(txt("O serviço recusou o acesso. Confira a chave ou conecte de novo."))
    else if state = "full" then
        say(txt("A memória do app na Roku está cheia. Remova um addon e tente de novo."))
    else
        say(txt("O serviço não respondeu. Confira a internet da TV e tente de novo."))
    end if
end sub

sub onRemoveList()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if not confirmed then return
    storeWrite("iptv", withoutUrl(iptvLists(), m.picked.url))
    build()
    say(txt("Lista removida."))
end sub

sub onHistoryOff()
    chosen = m.top.getScene().dialog.buttonSelected
    closeDialog()
    if chosen <> 1 and chosen <> 2 then return
    m.leaveTask = startTask("historyLeave", { site: m.picked.site, dropKeys: chosen = 2 }, "onLeft")
    m.leaveTask.observeField("state", "onLeft")
    say(historyName(m.picked.site) + txt(" desconectado deste perfil."))
end sub

sub onMdblistOff()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if not confirmed then return
    storeDelete("mdblist")
    build()
    say(txt("MDBList desconectado desta TV."))
end sub

sub onTmdbOff()
    if forget("tmdbKey") then say(txt("Chave do TMDB apagada desta TV."))
end sub

sub onCollectionsOff()
    if forget("collectionsUrl") then say(txt("Coleções do arquivo removidas."))
end sub

sub onGuideOff()
    key = m.picked.key
    if not forget(key) then return
    second = toText(storeRead("iptvGuide2", ""))
    if key = "iptvGuide" and second <> "" then
        storeWrite("iptvGuide", second)
        storeDelete("iptvGuide2")
        build()
        say(txt("O segundo guia virou o primeiro."))
    else
        say(txt("Guia removido."))
    end if
end sub

' Depois do diálogo: apaga o que foi guardado, se a pessoa confirmou.
function forget(key as string) as boolean
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if not confirmed then return false
    storeDelete(key)
    build()
    return true
end function

' Voltar cancela o que está em andamento; a tela só fecha no próximo.
function onKeyEvent(key as string, press as boolean) as boolean
    if not press or key <> "back" then return false
    if m.asking = "" and m.entry = invalid and m.wanted = "" then return false
    endAsk()
    endLogin()
    say(txt("Conexão cancelada."))
    return true
end function
