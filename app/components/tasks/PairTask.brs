' Mini servidor HTTP, ativo só com a tela Addons ou Serviços (porta 8099, com código), Torrents ou Serviços (porta 11481) aberta.
sub init()
    m.top.functionName = "serve"
end sub

sub serve()
    port = CreateObject("roMessagePort")
    m.top.observeField("stop", port)
    server = listenOn(m.top.port, port)
    ' A tela anterior pode levar um instante para soltar a porta.
    for i = 1 to 10
        if server <> invalid or m.top.stop then exit for
        sleep(300)
        server = listenOn(m.top.port, port)
    end for
    if server = invalid then return
    addresses = CreateObject("roDeviceInfo").GetIPAddrs()
    for each name in addresses
        m.top.address = "http://" + addresses[name] + ":" + m.top.port.toStr()
    end for
    clients = {}
    ' Códigos errados por aparelho: um não tira a vez do outro.
    failures = { all: 0 }
    while true
        event = wait(1000, port)
        if type(event) = "roSGNodeEvent" then exit while
        ' Quem conecta e não termina o pedido em 10 segundos perde a vez.
        for each key in clients.Keys()
            if clients[key].clock.TotalSeconds() >= 10 then
                clients[key].socket.Close()
                clients.Delete(key)
            end if
        end for
        if type(event) = "roSocketEvent" then
            id = event.getSocketID()
            if id = server.GetID() then
                if server.IsReadable() then
                    socket = server.Accept()
                    from = ""
                    if socket <> invalid then from = peerOf(socket)
                    if socket <> invalid and (clients.count() >= 16 or countFrom(clients, from) >= 6) then
                        socket.Close()
                    else if socket <> invalid then
                        socket.SetMessagePort(port)
                        socket.NotifyReadable(true)
                        clients[socket.GetID().toStr()] = { socket: socket, from: from, data: "", clock: CreateObject("roTimespan") }
                    end if
                end if
            else if clients[id.toStr()] <> invalid then
                client = clients[id.toStr()]
                chunk = ""
                if client.socket.IsReadable() then chunk = client.socket.ReceiveStr(4096)
                client.data = client.data + chunk
                finished = chunk = "" or Len(client.data) > 16384
                if not finished and requestComplete(client.data) then
                    wrong = respond(client, failures)
                    failures[client.from] = toInt(failures[client.from]) + wrong
                    failures.all = failures.all + wrong
                    if guessedTooMuch(failures) then m.top.pin = (99999 + Rnd(900000)).toStr()
                    finished = true
                end if
                if finished then
                    client.socket.Close()
                    clients.Delete(id.toStr())
                end if
            end if
        end if
    end while
    for each key in clients
        clients[key].socket.Close()
    end for
    server.Close()
end sub

function listenOn(number as integer, port as object) as dynamic
    server = CreateObject("roStreamSocket")
    address = CreateObject("roSocketAddress")
    address.SetPort(number)
    server.SetMessagePort(port)
    server.SetReuseAddr(true)
    server.SetAddress(address)
    server.NotifyReadable(true)
    server.Listen(4)
    if server.eOK() then return server
    server.Close()
    return invalid
end function

' O IP de quem conectou; a porta muda a cada conexão.
function peerOf(socket as object) as string
    address = socket.GetReceivedFromAddress()
    if address = invalid then return "?"
    return address.GetAddress().Split(":")[0]
end function

function countFrom(clients as object, from as string) as integer
    count = 0
    for each key in clients
        if clients[key].from = from then count = count + 1
    end for
    return count
end function

' Dez erros encerram as tentativas do aparelho até a tela abrir de novo. Os outros continuam: ninguém fecha a
' página para a casa toda.
function mayTry(failures as object, from as string) as boolean
    return toInt(failures[from]) < 10
end function

' Muitos erros somados são alguém tentando adivinhar por vários endereços: o código da TV muda e a conta recomeça.
function guessedTooMuch(failures as object) as boolean
    if failures.all < 40 then return false
    failures.all = 0
    return true
end function

function requestComplete(data as string) as boolean
    split = Instr(1, data, Chr(13) + Chr(10) + Chr(13) + Chr(10))
    if split = 0 then return false
    found = CreateObject("roRegex", "\ncontent-length:\s*(\d+)", "i").Match(headOf(data))
    if found.count() < 2 then return true
    return Len(data) - split - 3 >= found[1].toInt()
end function

' Devolve 1 quando o código estava errado.
function respond(client as object, failures as object) as integer
    path = requestPath(client.data)
    body = Mid(client.data, Instr(1, client.data, Chr(13) + Chr(10) + Chr(13) + Chr(10)) + 4)
    if m.top.desk then
        attendDesk(client, path, body)
        return 0
    end if
    if m.top.port = 11481 then
        ' O servidor entrega endereço e chave. A proteção é a confirmação na TV.
        offer = invalid
        form = formFields(body)
        if path = "/parear" and hasPrefix(client.data, "POST ") and not fromPage(client.data) then offer = torrentOffer({ address: form.server, token: form.token, name: form.name })
        status = "404 Not Found"
        if offer <> invalid then status = "200 OK"
        reply(client.socket, status, "text/plain", CreateObject("roByteArray"))
        if offer <> invalid then m.top.offer = offer
        return 0
    end if
    if path = "/text.ttf" or path = "/display.ttf" then
        font = CreateObject("roByteArray")
        font.ReadFile("pkg:/fonts" + path)
        reply(client.socket, "200 OK", "font/ttf", font)
        return 0
    else if path <> "/" then
        reply(client.socket, "404 Not Found", "text/plain", CreateObject("roByteArray"))
        return 0
    end if
    page = { titulo: m.top.title, texto: m.top.lead, rotulo: m.top.label, exemplo: m.top.example, aviso: "", tipo: "", idioma: metaLanguage(), codigo: codeFromQuery(client.data), endereco: "", jeitos: "", servidor: "", usuario: "" }
    if m.top.login then page.jeitos = "link"
    wrong = 0
    if hasPrefix(client.data, "POST ") then
        ' Um site aberto no celular não pode gastar as tentativas dele.
        if fromElsewhere(client.data) then
            reply(client.socket, "403 Forbidden", "text/plain", CreateObject("roByteArray"))
            return 0
        end if
        form = formFields(body)
        page.endereco = toText(form.url).Trim()
        byLogin = m.top.login and form.jeito = "acesso"
        if byLogin then
            page.jeitos = "acesso"
            page.servidor = toText(form.servidor).Trim()
            page.usuario = toText(form.usuario).Trim()
            page.endereco = loginText(page.servidor, page.usuario, toText(form.senha))
        end if
        if not mayTry(failures, client.from) then
            page.aviso = txt("Muitas tentativas. Feche a tela na TV e abra de novo.")
        else if toText(form.pin).Trim() <> m.top.pin then
            page.aviso = txt("Código incorreto. Confira o número na TV.")
            wrong = 1
        else
            page.codigo = m.top.pin
            if page.endereco = "" then
                page.aviso = txt("Preencha o campo antes de enviar.")
                if byLogin then page.aviso = txt("Preencha todos os campos antes de enviar.")
            else
                m.top.submitted = page.endereco
                page.servidor = ""
                page.usuario = ""
                page.aviso = txt("Enviado. Agora confirme na TV.")
                page.tipo = "certo"
            end if
        end if
    end if
    if page.tipo = "certo" or page.jeitos = "acesso" then page.endereco = ""
    text = ReadAsciiFile("pkg:/web/addon.html")
    ' Os textos fixos da página, antes de entrar o que a pessoa escreveu.
    while true
        found = CreateObject("roRegex", "\[\[(.+?)\]\]", "").Match(text)
        if found.count() < 2 then exit while
        text = text.Replace(found[0], escapeHtml(txt(found[1])))
    end while
    for each name in page
        text = text.Replace("{{" + name + "}}", escapeHtml(page[name]))
    end for
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(text)
    reply(client.socket, "200 OK", "text/html; charset=utf-8", bytes)
    return wrong
end function

' O Varanda Servidor configura os serviços por aqui. A chave é dele, e só vale depois do sim na TV e vinda do mesmo
' endereço: ela viaja sem criptografia, e outro aparelho da rede pode tê-la lido.
sub attendDesk(client as object, path as string, body as string)
    key = deskKey(client.data)
    if path <> "/servicos" or key = "" or fromPage(client.data) then
        reply(client.socket, "404 Not Found", "text/plain", CreateObject("roByteArray"))
        return
    end if
    form = formFields(body)
    posted = hasPrefix(client.data, "POST ")
    status = "200 OK"
    answer = ""
    door = deskDoor(key + " " + client.from, m.top.allowed, m.top.waiting)
    if posted and toText(form.action) = "entrar" then
        if door = "ask" then m.top.knock = { key: key, from: client.from, name: deskName(form.name) }
        ' Há uma pergunta de outro aparelho na tela: melhor dizer que não deu do que deixá-lo esperando.
        if door = "busy" then status = "409 Conflict"
    else if door <> "open" then
        status = "401 Unauthorized"
        if door = "wait" then answer = "wait=1"
    else if posted then
        order = deskOrder(form)
        if order = invalid then status = "400 Bad Request" else m.top.order = order
    else
        answer = m.top.board
    end if
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(answer)
    reply(client.socket, status, "application/x-www-form-urlencoded", bytes)
end sub

sub reply(socket as object, status as string, kind as string, bytes as object)
    crlf = Chr(13) + Chr(10)
    socket.SendStr("HTTP/1.1 " + status + crlf + "Content-Type: " + kind + crlf + "Content-Length: " + bytes.count().toStr() + crlf + "Connection: close" + crlf + crlf)
    sent = 0
    tries = 0
    while sent < bytes.count() and tries < 50
        count = socket.Send(bytes, sent, bytes.count() - sent)
        if count > 0 then
            sent = sent + count
            tries = 0
        else
            tries = tries + 1
            sleep(20)
        end if
    end while
end sub
