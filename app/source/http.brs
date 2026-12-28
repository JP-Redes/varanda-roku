' Uso exclusivo em threads de Task (roUrlTransfer não existe na render thread).
function newTransfer(url as string, port as object) as object
    transfer = CreateObject("roUrlTransfer")
    transfer.SetMessagePort(port)
    transfer.SetUrl(url)
    transfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    transfer.EnableEncodings(true)
    transfer.AddHeader("Accept", "application/json, */*")
    return transfer
end function

' Acima disto a resposta não é interpretada: o JSON aberto ocuparia muitas vezes esse tamanho na memória.
function maxBody() as integer
    return 8000000
end function

function parseBody(event as object) as dynamic
    if event.GetResponseCode() <> 200 then return invalid
    body = event.GetString()
    if body = "" or Len(body) > maxBody() then return invalid
    return ParseJson(body, "i")
end function

function getJson(url as string, timeoutMs = 15000 as integer) as dynamic
    port = CreateObject("roMessagePort")
    transfer = newTransfer(url, port)
    if not transfer.AsyncGetToString() then return invalid
    event = wait(timeoutMs, port)
    if type(event) = "roUrlEvent" then return parseBody(event)
    transfer.AsyncCancel()
    return invalid
end function

' Baixa para um arquivo. A Roku só mostra o arquivo depois de pronto, então o tamanho é perguntado ao servidor
' ao mesmo tempo, com HEAD, e o pedido é cancelado acima do limite. Quem não informa o tamanho só tem o prazo.
function downloadTo(url as string, path as string, timeoutMs as integer, limit as integer) as boolean
    port = CreateObject("roMessagePort")
    transfer = newTransfer(url, port)
    if not transfer.AsyncGetToFile(path) then return false
    probe = newTransfer(url, port)
    probe.AsyncHead()
    clock = CreateObject("roTimespan")
    while clock.TotalMilliseconds() < timeoutMs
        event = wait(timeoutMs - clock.TotalMilliseconds() + 1, port)
        if type(event) = "roUrlEvent" then
            if event.GetSourceIdentity() = transfer.GetIdentity() then
                probe.AsyncCancel()
                return event.GetResponseCode() = 200
            end if
            if event.GetResponseCode() = 200 and announcedSize(event.GetResponseHeaders()) > limit then
                print "[rede] arquivo acima do limite: "; announcedSize(event.GetResponseHeaders())
                exit while
            end if
        end if
    end while
    transfer.AsyncCancel()
    probe.AsyncCancel()
    return false
end function

' O tamanho informado, em bytes; 0 sem ele.
function announcedSize(headers as dynamic) as double
    if not isMap(headers) then return 0
    for each name in headers
        ' Número com muitos dígitos não cabe em um inteiro da Roku.
        if LCase(name) = "content-length" then return Val(toText(headers[name]))
    end for
    return 0
end function

' Um arquivo por download: duas Tasks podem baixar ao mesmo tempo.
function freshPath(prefix as string) as string
    return prefix + CreateObject("roDeviceInfo").GetRandomUUID()
end function

' O Jellyfin usa um cabeçalho próprio, que já vem inteiro e com espaços; os outros serviços, só a chave.
function authorization(token as string) as string
    if Instr(1, token, " ") > 0 then return token
    return "Bearer " + token
end function

' Pedido com método, chave e corpo. token e body vazios não são enviados. Devolve { code, json }; code 0 = sem resposta.
function sendRequest(method as string, url as string, token = "" as string, body = "" as string, kind = "" as string, timeoutMs = 15000 as integer, headers = invalid as dynamic) as object
    port = CreateObject("roMessagePort")
    transfer = newTransfer(url, port)
    transfer.RetainBodyOnError(true)
    if headers <> invalid then
        for each name in headers
            transfer.AddHeader(name, headers[name])
        end for
    end if
    if token <> "" then transfer.AddHeader("Authorization", authorization(token))
    if method = "GET" then
        started = transfer.AsyncGetToString()
    else
        if kind <> "" then transfer.AddHeader("Content-Type", kind)
        transfer.SetRequest(method)
        started = transfer.AsyncPostFromString(body)
    end if
    if not started then return { code: 0, json: invalid }
    event = wait(timeoutMs, port)
    if type(event) <> "roUrlEvent" then
        transfer.AsyncCancel()
        return { code: 0, json: invalid }
    end if
    text = event.GetString()
    json = invalid
    if text <> "" and Len(text) <= maxBody() then json = ParseJson(text, "i")
    return { code: event.GetResponseCode(), json: json }
end function

' Executa jobs [{url, headers, timeout, ...}] em paralelo e chama onDone(ctx, job, json) para cada um,
' na ordem de chegada. json é invalid em caso de falha ou tempo esgotado.
sub getAll(jobs as object, timeoutMs as integer, onDone as function, ctx as object)
    maxActive = 6
    port = CreateObject("roMessagePort")
    active = {}
    nextIndex = 0
    clock = CreateObject("roTimespan")
    while nextIndex < jobs.count() or active.count() > 0
        while nextIndex < jobs.count() and active.count() < maxActive
            job = jobs[nextIndex]
            nextIndex = nextIndex + 1
            transfer = newTransfer(job.url, port)
            if job.headers <> invalid then
                for each name in job.headers
                    transfer.AddHeader(name, job.headers[name])
                end for
            end if
            if transfer.AsyncGetToString() then
                active[transfer.GetIdentity().toStr()] = { transfer: transfer, job: job, started: clock.TotalMilliseconds() }
            else
                onDone(ctx, job, invalid)
            end if
        end while
        event = wait(500, port)
        if type(event) = "roUrlEvent" then
            key = event.GetSourceIdentity().toStr()
            entry = active[key]
            if entry <> invalid then
                active.Delete(key)
                onDone(ctx, entry.job, parseBody(event))
            end if
        end if
        for each key in active.Keys()
            entry = active[key]
            limit = timeoutMs
            if entry.job.timeout <> invalid then limit = entry.job.timeout
            if clock.TotalMilliseconds() - entry.started > limit then
                entry.transfer.AsyncCancel()
                active.Delete(key)
                onDone(ctx, entry.job, invalid)
            end if
        end for
    end while
end sub
