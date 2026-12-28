' Torrents pelo Varanda Servidor, na rede de casa: ele baixa e entrega o vídeo por HTTP.
' O protocolo está descrito em PROTOCOLO.md, no projeto do servidor.

function askServer(server as object, method as string, path as string, body as string, timeoutMs as integer) as object
    return sendRequest(method, server.address + path, server.token, body, "application/x-www-form-urlencoded", timeoutMs)
end function

' on: responde e aceita esta TV; denied: responde, mas a TV foi desconectada nele; down: não respondeu.
function torrentState(server as object, timeoutMs as integer) as string
    json = askServer(server, "GET", "/v1/ola", "", timeoutMs).json
    if not isMap(json) or toText(json.app) <> "varanda-servidor" or toInt(json.protocol) <> 1 then return "down"
    if json.paired = true then return "on"
    return "denied"
end function

' Abre o torrent no servidor e espera o começo chegar. Devolve { url, name } ou { problem }.
function waitTorrent(stream as object, resume as float, about as object) as object
    server = torrentServer()
    if server = invalid then return { problem: txt("Nenhum servidor conectado. Abra Ajustes e depois Torrents.") }
    opened = askServer(server, "POST", "/v1/sessions", torrentForm(stream, resume, about), 8000)
    if opened.code = 401 then return { problem: txt("O servidor desconectou esta TV. Abra Ajustes, depois Torrents, e conecte de novo.") }
    if not isMap(opened.json) or toText(opened.json.id) = "" then return { problem: serverGone() }
    json = opened.json
    id = toText(json.id)
    clock = CreateObject("roTimespan")
    silent = 0
    while clock.TotalSeconds() < 120
        state = toText(json.state)
        print "[torrent] "; state; " "; toInt(json.percent); "% conexoes="; toInt(json.peers)
        m.top.chunk = { status: torrentStatus(json), session: id }
        if state = "ready" then return { url: server.address + toText(json.stream), name: toText(json.name) }
        if state = "error" then return { problem: torrentProblem(toText(json.error)) }
        sleep(700)
        answer = askServer(server, "GET", "/v1/sessions/" + id, "", 5000)
        if answer.code = 404 then return { problem: txt("O servidor encerrou este vídeo, porque outro foi aberto nele ou alguém o parou.") }
        if isMap(answer.json) and toText(answer.json.id) = id then
            silent = 0
            json = answer.json
        else
            silent = silent + 1
            if silent >= 4 then return { problem: serverGone() }
        end if
    end while
    if toText(json.state) = "searching" then return { problem: txt("Ninguém que tem este arquivo respondeu em 2 minutos. Tente outra fonte, de preferência com mais pessoas compartilhando.") }
    return { problem: txt("O começo do vídeo não chegou em 2 minutos. Tente outra fonte, de preferência com mais pessoas compartilhando.") }
end function

function serverGone() as string
    return txt("O servidor de torrents não respondeu. Confira se ele está aberto, na mesma rede da TV.")
end function

function torrentProblem(code as string) as string
    if code = "disk" then return txt("Falta espaço no aparelho do servidor para guardar o vídeo.")
    if code = "empty" then return txt("Este torrent não tem vídeo. Tente outra fonte.")
    return txt("O servidor não aceita este tipo de torrent. Tente outra fonte.")
end function

function torrentStatus(json as object) as string
    if toText(json.state) = "searching" then return txt("Procurando quem tem o arquivo")
    peers = toInt(json.peers)
    count = peers.toStr() + txt(" conexões")
    if peers = 1 then count = txt("1 conexão")
    return txt("Baixando o começo do vídeo: ") + toInt(json.percent).toStr() + "%     " + count
end function

' Mantém o vídeo aberto no servidor durante uma pausa longa, ou o encerra e apaga.
sub keepTorrent(id as string, method as string)
    server = torrentServer()
    if server <> invalid then askServer(server, method, "/v1/sessions/" + id, "", 5000)
end sub
