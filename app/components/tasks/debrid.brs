' Real-Debrid, TorBox e Premiumize. Documentação oficial:
' https://api.real-debrid.com  https://api.torbox.app/docs  https://www.premiumize.me/api

function formBody(fields as object) as string
    parts = []
    for each pair in fields
        parts.push(pair[0].EncodeUriComponent() + "=" + pair[1].EncodeUriComponent())
    end for
    return parts.join("&")
end function

function formKind() as string
    return "application/x-www-form-urlencoded"
end function

function answered(reply as object) as boolean
    return reply.code >= 200 and reply.code < 300
end function

' ---- Conexão da conta ----

' O código aberto a apps de código livre está na documentação do Real-Debrid.
function realDebridApp() as string
    return "X245A4XAIBGVM"
end function

function startDebrid(service as string) as object
    if service = "realdebrid" then
        json = sendRequest("GET", "https://api.real-debrid.com/oauth/v2/device/code?new_credentials=yes&client_id=" + realDebridApp()).json
        if not isMap(json) or toText(json.device_code) = "" then return { state: "offline" }
        page = "https://real-debrid.com/device"
        return { state: "ok", service: service, device: toText(json.device_code), code: toText(json.user_code), page: page, link: page, interval: toInt(json.interval, 5), life: toInt(json.expires_in, 600) }
    end if
    json = sendRequest("GET", "https://api.torbox.app/v1/api/user/auth/device/start?app=Varanda").json
    if not isMap(json) or not isMap(json.data) or toText(json.data.device_code) = "" then return { state: "offline" }
    data = json.data
    return { state: "ok", service: service, device: toText(data.device_code), code: toText(data.code), page: "https://tor.box/link", link: "https://torbox.app/oauth/device?app=Varanda&code=" + toText(data.code), interval: toInt(data.interval, 5), life: toInt(data.expires_in, 600) }
end function

' pending, approved, refused (código vencido ou negado) ou full (sem memória na TV).
function pollDebrid(login as object) as string
    if login.service = "realdebrid" then
        reply = sendRequest("GET", "https://api.real-debrid.com/oauth/v2/device/credentials?client_id=" + realDebridApp() + "&code=" + login.device.EncodeUriComponent())
        if not isMap(reply.json) or toText(reply.json.client_secret) = "" then return "pending"
        account = { service: "realdebrid", id: toText(reply.json.client_id), secret: toText(reply.json.client_secret), refresh: login.device }
        account = renewRealDebrid(account)
        if account = invalid then return "refused"
        saved = debridAccount()
        if saved = invalid or saved.token <> account.token then return "full"
        return "approved"
    end if
    reply = sendRequest("POST", "https://api.torbox.app/v1/api/user/auth/device/token", "", FormatJson({ device_code: login.device }), "application/json")
    if isMap(reply.json) and isMap(reply.json.data) and toText(reply.json.data.access_token) <> "" then
        if storeWrite("debrid", { service: "torbox", token: toText(reply.json.data.access_token) }) then return "approved"
        return "full"
    end if
    if isMap(reply.json) and (toText(reply.json.error) = "ITEM_NOT_FOUND" or toText(reply.json.error) = "DEVICE_CODE_USED") then return "refused"
    return "pending"
end function

' No Real-Debrid o mesmo pedido troca o código do aparelho ou a chave de renovação por um acesso novo.
function renewRealDebrid(account as object) as dynamic
    body = formBody([["client_id", account.id], ["client_secret", account.secret], ["code", account.refresh], ["grant_type", "http://oauth.net/grant_type/device/1.0"]])
    reply = sendRequest("POST", "https://api.real-debrid.com/oauth/v2/token", "", body, formKind())
    json = reply.json
    account.renewCode = invalid
    if not isMap(json) or toText(json.access_token) = "" then
        account.renewCode = reply.code
        return invalid
    end if
    account.token = toText(json.access_token)
    account.refresh = toText(json.refresh_token, account.refresh)
    account.until = nowSeconds() + toInt(json.expires_in, 3600)
    storeWrite("debrid", account)
    return account
end function

' O Premiumize pede registro do app para entrar por código; a chave da própria conta não precisa.
function connectPremiumize(key as string) as string
    state = debridState({ service: "premiumize", token: key })
    if state = "denied" or state = "down" then return state
    if not storeWrite("debrid", { service: "premiumize", token: key }) then return "full"
    return state
end function

' active, free (sem assinatura), denied ou down.
function debridState(account as object) as string
    if account.service = "realdebrid" then
        reply = realDebrid(account, "GET", "/user")
        if reply.code = 401 or reply.code = 403 then return "denied"
        if not answered(reply) or not isMap(reply.json) then return "down"
        if toText(reply.json.type) = "premium" then return "active"
        return "free"
    else if account.service = "torbox" then
        reply = sendRequest("GET", "https://api.torbox.app/v1/api/user/me", account.token)
        if isMap(reply.json) and toText(reply.json.error) = "PLAN_RESTRICTED_FEATURE" then return "free"
        if reply.code = 401 then return "denied"
        if not isMap(reply.json) or not isMap(reply.json.data) then return "down"
        if toInt(reply.json.data.plan) > 0 then return "active"
        return "free"
    end if
    json = premiumize(account, "GET", "/account/info", "").json
    if not isMap(json) then return "down"
    if toText(json.code) = "authentication_failed" or toText(json.code) = "permission_denied" then return "denied"
    if toText(json.status) <> "success" then return "down"
    if toInt(json.premium_until) > nowSeconds() then return "active"
    return "free"
end function

function realDebrid(account as object, method as string, path as string, body = "" as string) as object
    if toInt(account.until) - 120 < nowSeconds() then
        if renewRealDebrid(account) = invalid then
            ' Recusado de vez: a pessoa tirou o acesso no site. Sem resposta: só a internet falhou.
            code = toInt(account.renewCode)
            if code >= 400 and code < 500 and code <> 429 then code = 401
            return { code: code, json: invalid }
        end if
    end if
    return sendRequest(method, "https://api.real-debrid.com/rest/1.0" + path, account.token, body, formKind())
end function

function premiumize(account as object, method as string, path as string, body as string) as object
    return sendRequest(method, "https://www.premiumize.me/api" + path, account.token, body, formKind())
end function

' ---- O que já está pronto no serviço ----

' { hash: true } com os prontos, ou invalid quando não dá para saber. O Real-Debrid desligou essa consulta.
function debridReady(account as object, hashes as object) as dynamic
    if hashes.count() = 0 or account.service = "realdebrid" then return invalid
    ready = {}
    if account.service = "torbox" then
        json = sendRequest("POST", "https://api.torbox.app/v1/api/torrents/checkcached?format=list", account.token, FormatJson({ hashes: hashes }), "application/json", 6000).json
        if not isMap(json) or json.success <> true then return invalid
        for each entry in asList(json.data)
            if isMap(entry) then ready[LCase(toText(entry.hash))] = true
        end for
        return ready
    end if
    fields = []
    for each hash in hashes
        fields.push(["items[]", "magnet:?xt=urn:btih:" + hash])
    end for
    json = sendRequest("POST", "https://www.premiumize.me/api/cache/check", account.token, formBody(fields), formKind(), 6000).json
    if not isMap(json) or toText(json.status) <> "success" then return invalid
    list = asList(json.response)
    for i = 0 to hashes.count() - 1
        if i < list.count() and isTrue(list[i]) then ready[hashes[i]] = true
    end for
    return ready
end function

' ---- Abrir um torrent ----

' Devolve { url, name } ou { problem, waiting }. waiting: o serviço segue baixando depois do aviso.
function openDebrid(stream as object, video as object) as object
    account = debridAccount()
    if account = invalid then return { problem: txt("Nenhum serviço conectado. Abra Ajustes e depois Serviços.") }
    wanted = { filename: stream.filename, season: toInt(video.season), episode: toInt(video.episode) }
    debridStatus(txt("Abrindo no ") + debridName(account.service))
    if account.service = "realdebrid" then
        opened = openRealDebrid(account, stream.torrent, wanted)
    else if account.service = "torbox" then
        opened = openTorBox(account, stream.torrent, wanted)
    else
        opened = openPremiumize(account, stream.torrent, wanted)
    end if
    if opened.problem = invalid and (not hasPrefix(opened.url, "https://") or isLocalUrl(opened.url)) then return { problem: txt("O serviço não devolveu um link válido. Tente outra fonte.") }
    return opened
end function

sub debridStatus(text as string)
    m.top.chunk = { status: text, session: "" }
end sub

function wrongFile() as object
    return { problem: txt("Não encontrei o vídeo certo dentro deste torrent. Tente outra fonte.") }
end function

function stillGoing(service as string) as object
    return { problem: txt("O ") + service + txt(" ainda está baixando este vídeo e continua sozinho. Tente esta fonte de novo mais tarde."), waiting: true }
end function

function downloadText(service as string, percent as integer) as string
    if percent > 100 then percent = 100
    return txt("O ") + service + txt(" está baixando: ") + percent.toStr() + "%"
end function

function openRealDebrid(account as object, torrent as object, wanted as object) as object
    reply = realDebrid(account, "GET", "/torrents?limit=100")
    if reply.code <> 200 and reply.code <> 204 then return { problem: realDebridProblem(reply) }
    id = ""
    ' O mesmo torrent pode já estar na conta, com o arquivo certo.
    looked = 0
    for each entry in asList(reply.json)
        if id = "" and looked < 3 and isMap(entry) and LCase(toText(entry.hash)) = torrent.hash and not badState(toText(entry.status)) then
            looked = looked + 1
            info = realDebrid(account, "GET", "/torrents/info/" + toText(entry.id)).json
            file = pickFile(realDebridFiles(info), wanted)
            if file <> invalid and (file.selected or toText(info.status) = "waiting_files_selection") then id = toText(entry.id)
        end if
    end for
    added = false
    if id = "" then
        reply = realDebrid(account, "POST", "/torrents/addMagnet", formBody([["magnet", magnetOf(torrent)]]))
        if not answered(reply) or not isMap(reply.json) or toText(reply.json.id) = "" then return { problem: realDebridProblem(reply) }
        id = toText(reply.json.id)
        added = true
    end if
    path = "/torrents/info/" + id
    clock = CreateObject("roTimespan")
    selected = false
    failures = 0
    while clock.TotalSeconds() < 120
        reply = realDebrid(account, "GET", path)
        info = reply.json
        if not answered(reply) or not isMap(info) then
            failures = failures + 1
            if failures >= 4 then return { problem: realDebridProblem(reply) }
        else
            failures = 0
            state = toText(info.status)
            print "[debrid] "; state; " "; toInt(info.progress); "%"
            if badState(state) then
                if added then realDebrid(account, "DELETE", "/torrents/delete/" + id)
                return { problem: txt("O Real-Debrid não conseguiu baixar este torrent. Tente outra fonte.") }
            else if state = "waiting_files_selection" and not selected then
                file = pickFile(realDebridFiles(info), wanted)
                if file = invalid then
                    if added then realDebrid(account, "DELETE", "/torrents/delete/" + id)
                    return wrongFile()
                end if
                reply = realDebrid(account, "POST", "/torrents/selectFiles/" + id, formBody([["files", file.id]]))
                if not answered(reply) then return { problem: realDebridProblem(reply) }
                selected = true
            else if state = "downloaded" then
                return realDebridLink(account, info, wanted)
            else if state <> "magnet_conversion" then
                debridStatus(downloadText("Real-Debrid", toInt(info.progress)))
            end if
        end if
        sleep(1000)
    end while
    if not selected and added then
        realDebrid(account, "DELETE", "/torrents/delete/" + id)
        return { problem: txt("O Real-Debrid não achou ninguém com este arquivo. Tente outra fonte.") }
    end if
    return stillGoing("Real-Debrid")
end function

function badState(state as string) as boolean
    return state = "magnet_error" or state = "error" or state = "virus" or state = "dead"
end function

function realDebridFiles(info as dynamic) as object
    files = []
    if not isMap(info) then return files
    for each entry in asList(info.files)
        if isMap(entry) then files.push({ id: toText(entry.id), name: toText(entry.path), size: entry.bytes, selected: toInt(entry.selected) = 1 })
    end for
    return files
end function

' Os links seguem a ordem dos arquivos escolhidos.
function realDebridLink(account as object, info as object, wanted as object) as object
    chosen = []
    for each file in realDebridFiles(info)
        if file.selected then chosen.push(file)
    end for
    file = pickFile(chosen, wanted)
    links = asList(info.links)
    if file = invalid or links.count() <> chosen.count() then return wrongFile()
    for i = 0 to chosen.count() - 1
        if chosen[i].id = file.id then link = toText(links[i])
    end for
    reply = realDebrid(account, "POST", "/unrestrict/link", formBody([["link", link]]))
    if not answered(reply) or not isMap(reply.json) or toText(reply.json.download) = "" then return { problem: realDebridProblem(reply) }
    return { url: toText(reply.json.download), name: toText(reply.json.filename) }
end function

function realDebridProblem(reply as object) as string
    code = 0
    if isMap(reply.json) then code = toInt(reply.json.error_code)
    print "[debrid] real-debrid http="; reply.code; " erro="; code
    if reply.code = 401 or code = 8 then return debridDenied("Real-Debrid")
    if code = 20 or code = 9 then return txt("O Real-Debrid recusou: a conta precisa de assinatura ativa.")
    if code = 21 then return txt("O Real-Debrid já está baixando o máximo de torrents da sua conta.")
    if code = 23 or code = 36 or code = 18 then return txt("O limite de uso do Real-Debrid foi atingido por enquanto.")
    if code = 35 then return txt("O Real-Debrid bloqueou este arquivo. Tente outra fonte.")
    if code = 5 or code = 34 or reply.code = 429 then return txt("O Real-Debrid pediu para esperar um pouco. Tente de novo em um minuto.")
    return debridDown("Real-Debrid")
end function

function debridDenied(service as string) as string
    return txt("O ") + service + txt(" não aceita mais esta TV. Abra Ajustes, depois Serviços, e conecte de novo.")
end function

function debridDown(service as string) as string
    return txt("O ") + service + txt(" não respondeu como esperado. Tente de novo ou escolha outra fonte.")
end function

function openTorBox(account as object, torrent as object, wanted as object) as object
    base = "https://api.torbox.app/v1/api/torrents/"
    edge = "varanda" + nowSeconds().toStr()
    crlf = Chr(13) + Chr(10)
    body = ""
    ' seed 3: não compartilhar depois de baixar.
    for each pair in [["magnet", magnetOf(torrent)], ["seed", "3"], ["allow_zip", "false"]]
        body = body + "--" + edge + crlf + "Content-Disposition: form-data; name=" + Chr(34) + pair[0] + Chr(34) + crlf + crlf + pair[1] + crlf
    end for
    body = body + "--" + edge + "--" + crlf
    reply = sendRequest("POST", base + "createtorrent", account.token, body, "multipart/form-data; boundary=" + edge)
    id = ""
    if isMap(reply.json) and isMap(reply.json.data) then
        id = toText(reply.json.data.torrent_id)
        if id = "" and toText(reply.json.data.queued_id) <> "" then return { problem: txt("O TorBox pôs este vídeo na fila da sua conta. Tente esta fonte de novo mais tarde."), waiting: true }
    end if
    if id = "" then
        ' Já estava na conta: a criação é recusada, mas o torrent existe.
        list = sendRequest("GET", base + "mylist?files=false&bypass_cache=true", account.token).json
        if isMap(list) then
            for each entry in asList(list.data)
                if isMap(entry) and LCase(toText(entry.hash)) = torrent.hash then id = toText(entry.id)
            end for
        end if
    end if
    if id = "" then return { problem: torBoxProblem(reply) }
    clock = CreateObject("roTimespan")
    failures = 0
    while clock.TotalSeconds() < 120
        reply = sendRequest("GET", base + "myitem?bypass_cache=true&id=" + id, account.token)
        if not isMap(reply.json) or not isMap(reply.json.data) then
            failures = failures + 1
            if failures >= 4 then return { problem: torBoxProblem(reply) }
        else
            failures = 0
            item = reply.json.data
            print "[debrid] "; toText(item.download_state)
            if isTrue(item.download_present) and asList(item.files).count() > 0 then
                files = []
                for each entry in item.files
                    if isMap(entry) then files.push({ id: toText(entry.id), name: toText(entry.name), size: entry.size })
                end for
                file = pickFile(files, wanted)
                if file = invalid then return wrongFile()
                reply = sendRequest("GET", base + "requestdl?token=" + account.token.EncodeUriComponent() + "&torrent_id=" + id + "&file_id=" + file.id, account.token)
                if not isMap(reply.json) or not isText(reply.json.data) then return { problem: torBoxProblem(reply) }
                return { url: toText(reply.json.data), name: baseName(file.name) }
            end if
            done = 0
            ' De 0 a 1.
            if item.progress <> invalid then done = toInt(item.progress * 100)
            debridStatus(downloadText("TorBox", done))
        end if
        sleep(2000)
    end while
    return stillGoing("TorBox")
end function

function torBoxProblem(reply as object) as string
    code = ""
    if isMap(reply.json) then code = toText(reply.json.error)
    print "[debrid] torbox http="; reply.code; " erro="; code
    if code = "PLAN_RESTRICTED_FEATURE" then return txt("O plano da sua conta TorBox não permite usar outros apps.")
    if reply.code = 401 or code = "BAD_TOKEN" or code = "NO_AUTH" then return debridDenied("TorBox")
    if code = "ACTIVE_LIMIT" or code = "COOLDOWN_LIMIT" or code = "MONTHLY_LIMIT" then return txt("O limite da sua conta TorBox foi atingido por enquanto.")
    if code = "ITEM_NOT_ALLOWED" then return txt("O TorBox bloqueou este arquivo. Tente outra fonte.")
    if code = "DOWNLOAD_TOO_LARGE" then return txt("Este arquivo é maior do que o seu plano do TorBox permite.")
    if reply.code = 429 then return txt("O TorBox pediu para esperar um pouco. Tente de novo em um minuto.")
    return debridDown("TorBox")
end function

function openPremiumize(account as object, torrent as object, wanted as object) as object
    json = premiumize(account, "POST", "/transfer/directdl", formBody([["src", magnetOf(torrent)]])).json
    if not isMap(json) then return { problem: debridDown("Premiumize") }
    if toText(json.status) <> "success" then
        code = toText(json.code)
        print "[debrid] premiumize erro="; code
        if code = "authentication_failed" then return { problem: debridDenied("Premiumize") }
        if code = "permission_denied" then return { problem: txt("O Premiumize recusou: a conta precisa de assinatura ativa.") }
        if code = "account_limit_reached" or code = "service_limit_reached" or code = "rate_limit_reached" then return { problem: txt("O limite de uso do Premiumize foi atingido por enquanto.") }
        return { problem: txt("Este vídeo não está pronto no Premiumize. Tente outra fonte.") }
    end if
    files = []
    for each entry in asList(json.content)
        if isMap(entry) then files.push({ id: toText(entry.link), name: toText(entry.path), size: entry.size })
    end for
    file = pickFile(files, wanted)
    if file = invalid then return wrongFile()
    return { url: file.id, name: baseName(file.name) }
end function
