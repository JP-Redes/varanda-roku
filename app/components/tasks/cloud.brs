' Conta Nuvio: login por código e sincronização. Somente em Task.
' O endereço e a chave pública vêm da descoberta que o próprio serviço publica.

function cloudServer() as dynamic
    if m.server <> invalid then return m.server
    json = getJson("https://api.nuvio.tv/.well-known/nuvio", 10000)
    if not isMap(json) or json.service <> "nuvio" then return invalid
    if not hasPrefix(toText(json.backend_url), "https://") or toText(json.publishable_key) = "" then return invalid
    m.server = { url: trimSlash(json.backend_url), key: json.publishable_key }
    return m.server
end function

' body invalid = GET. Devolve {code, json}.
function cloudRequest(path as string, body as dynamic, token = "" as string) as object
    server = cloudServer()
    if server = invalid then return { code: 0, json: invalid }
    port = CreateObject("roMessagePort")
    transfer = newTransfer(server.url + path, port)
    transfer.RetainBodyOnError(true)
    transfer.AddHeader("apikey", server.key)
    transfer.AddHeader("Content-Type", "application/json")
    if token <> "" then transfer.AddHeader("Authorization", "Bearer " + token)
    if body = invalid then
        started = transfer.AsyncGetToString()
    else
        started = transfer.AsyncPostFromString(FormatJson(body))
    end if
    if not started then return { code: 0, json: invalid }
    event = wait(20000, port)
    if type(event) <> "roUrlEvent" then
        transfer.AsyncCancel()
        return { code: 0, json: invalid }
    end if
    text = event.GetString()
    json = invalid
    if text <> "" then json = ParseJson(text, "i")
    return { code: event.GetResponseCode(), json: json }
end function

function requestOk(result as object) as boolean
    return result.code >= 200 and result.code < 300
end function

function startLogin() as object
    nonce = CreateObject("roDeviceInfo").GetRandomUUID()
    result = cloudRequest("/rest/v1/rpc/start_tv_login_session", {
        p_device_nonce: nonce, p_redirect_base_url: "https://nuvio.tv/tv-login", p_device_name: "Varanda (Roku)"
    })
    rows = asList(result.json)
    print "[conta] inicio http="; result.code
    if not requestOk(result) or rows.count() = 0 then return { ok: false }
    return { ok: true, code: toText(rows[0].code), url: toText(rows[0].web_url), nonce: nonce, interval: toInt(rows[0].poll_interval_seconds, 3) }
end function

function pollLogin(params as object) as object
    result = cloudRequest("/rest/v1/rpc/poll_tv_login_session", { p_code: params.code, p_device_nonce: params.nonce })
    rows = asList(result.json)
    if not requestOk(result) or rows.count() = 0 then
        print "[conta] consulta http="; result.code
        return { status: "pending" }
    end if
    status = LCase(toText(rows[0].status))
    print "[conta] situacao="; status
    if status <> "approved" then return { status: status }
    exchange = cloudRequest("/functions/v1/tv-logins-exchange", { code: params.code, device_nonce: params.nonce })
    print "[conta] troca http="; exchange.code
    if not requestOk(exchange) or not openSession(exchange.json) then return { status: "failed" }
    ' O que já existia nesta TV entra na conta, com a data em que aconteceu.
    newer = remoteTimes()
    for each entry in loadProgress()
        if toInt(newer[entry.meta.id]) < toInt(entry.at) or newer[entry.meta.id] = invalid then queueProgress(entry)
    end for
    for each entry in storeRead("library", [])
        queueLibrary(entry.meta, true, toInt(entry.at))
    end for
    return { status: "approved" }
end function

' Quando a conta já viu cada título: o progresso antigo da TV não pode passar por cima do mais novo.
function remoteTimes() as object
    times = {}
    result = rpc("sync_pull_watch_progress", { p_profile_id: toInt(storeRead("session", {}).profile, 1), p_limit: 200 })
    for each entry in asList(result.json)
        if isMap(entry) then
            id = toText(entry.content_id)
            at = remoteSeconds(entry.last_watched)
            if id <> "" and at > toInt(times[id]) then times[id] = at
        end if
    end for
    return times
end function

' Login novo. Se os dados que ficaram na TV são de outra pessoa, eles saem antes.
function openSession(json as dynamic) as boolean
    if not isMap(json) or toText(json.access_token) = "" or toText(json.refresh_token) = "" then return false
    owner = storeRead("owner", {})
    known = toText(owner.id) <> ""
    if known and owner.id <> tokenOwner(json.access_token) then
        print "[conta] outra pessoa entrou: dados anteriores apagados"
        clearAccount()
        clearHistory()
        clearCache()
        known = false
    end if
    old = {}
    if known then old = { profile: toInt(owner.profile, 1), usesPrimary: isTrue(owner.usesPrimary) }
    if not storeWrite("session", sessionFrom(json, old)) then return false
    storeDelete("owner")
    return true
end function

function sessionFrom(json as object, old as object) as object
    email = toText(old.email)
    if isMap(json.user) and toText(json.user.email) <> "" then email = toText(json.user.email)
    return {
        access: json.access_token, refresh: json.refresh_token, email: email
        until: nowSeconds() + toInt(json.expires_in, 3600), profile: toInt(old.profile, 1), usesPrimary: isTrue(old.usesPrimary)
    }
end function

' Id da pessoa dentro do token (JWT). Sem ele, um valor que não coincide com ninguém.
function tokenOwner(token as string) as string
    parts = token.Split(".")
    if parts.count() < 2 then return "?"
    text = parts[1].Replace("-", "+").Replace("_", "/")
    while Len(text) mod 4 <> 0
        text = text + "="
    end while
    bytes = CreateObject("roByteArray")
    bytes.FromBase64String(text)
    json = ParseJson(bytes.ToAsciiString(), "i")
    if not isMap(json) then return "?"
    return toText(json.sub, "?")
end function

' Token válido ou "". Só apaga a sessão quando o servidor a recusa, nunca por falha de rede.
' Entre o pedido e a resposta a pessoa pode ter saído, ou outra Task pode ter renovado antes.
function accessToken(force = false as boolean) as string
    session = storeRead("session", invalid)
    if session = invalid then return ""
    if not force and session.until > nowSeconds() + 120 then return session.access
    result = cloudRequest("/auth/v1/token?grant_type=refresh_token", { refresh_token: session.refresh })
    current = storeRead("session", invalid)
    if current = invalid then return ""
    if current.refresh <> session.refresh then return current.access
    if requestOk(result) and isMap(result.json) and toText(result.json.access_token) <> "" and toText(result.json.refresh_token) <> "" then
        storeWrite("session", sessionFrom(result.json, current))
        return result.json.access_token
    end if
    if result.code = 400 or result.code = 401 or result.code = 403 then
        ' A recusa pode ser de um código que outra Task acabou de trocar: dá tempo de ela gravar o novo.
        for i = 1 to 6
            sleep(250)
            current = storeRead("session", invalid)
            if current = invalid then return ""
            if current.refresh <> session.refresh then return current.access
        end for
        ' Os dados ficam na TV, marcados com o dono, para não irem parar na conta de outra pessoa.
        storeWrite("owner", { id: tokenOwner(session.access), profile: toInt(current.profile, 1), usesPrimary: isTrue(current.usesPrimary) })
        storeDelete("session")
    end if
    return ""
end function

' Saída: envia o que falta, encerra a sessão no servidor e limpa a TV. force sai mesmo sem conseguir enviar.
function leaveAccount(force as boolean) as object
    if not force and not pushOutbox() then return { ok: false }
    token = accessToken()
    if token <> "" then
        result = cloudRequest("/auth/v1/logout?scope=local", {}, token)
        print "[conta] saida http="; result.code
    end if
    clearAccount()
    clearCache()
    m.global.manifests = {}
    return { ok: true }
end function

function cloudCall(path as string, body as dynamic) as object
    token = accessToken()
    if token = "" then return { code: 0, json: invalid }
    result = cloudRequest(path, body, token)
    if result.code = 401 then
        token = accessToken(true)
        if token <> "" then result = cloudRequest(path, body, token)
    end if
    if not requestOk(result) then print "[conta] falha http="; result.code; txt(" em "); splitQuery(path).path
    return result
end function

function rpc(name as string, params as object) as object
    return cloudCall("/rest/v1/rpc/" + name, params)
end function

' ---- Perfis ----

function avatarCatalog() as object
    result = rpc("get_avatar_catalog", {})
    list = []
    server = cloudServer()
    if server = invalid or not requestOk(result) then return list
    for each entry in asList(result.json)
        path = toText(entry.storage_path)
        if not hasPrefix(path, "https://") then path = server.url + "/storage/v1/object/public/avatars/" + path
        list.push({ id: toText(entry.id), name: toText(entry.display_name), uri: path, group: toText(entry.category), order: toInt(entry.sort_order) })
    end for
    list.SortBy("order")
    return list
end function

' Perfis com PIN, {"2": true}; invalid quando a conta não respondeu.
function profileLocks() as dynamic
    result = rpc("sync_pull_profile_locks", {})
    if not requestOk(result) then return invalid
    locks = {}
    for each entry in asList(result.json)
        locks[toInt(entry.profile_index).toStr()] = isTrue(entry.pin_enabled)
    end for
    return locks
end function

function fetchProfiles() as object
    result = rpc("sync_pull_profiles", {})
    if not requestOk(result) then return { ok: false, list: [] }
    locks = profileLocks()
    if locks = invalid then return { ok: false, list: [] }
    avatars = invalid
    list = []
    for each entry in asList(result.json)
        index = toInt(entry.profile_index, 1)
        uri = toText(entry.avatar_url)
        avatarId = toText(entry.avatar_id)
        if uri = "" and avatarId <> "" then
            if avatars = invalid then
                avatars = {}
                for each avatar in avatarCatalog()
                    avatars[avatar.id] = avatar.uri
                end for
            end if
            uri = toText(avatars[avatarId])
        end if
        list.push({
            id: index, name: toText(entry.name, txt("Perfil ") + index.toStr()), locked: locks[index.toStr()] = true, usesPrimary: entry.uses_primary_addons = true
            color: toText(entry.avatar_color_hex, "#1E88E5"), avatarId: avatarId, uri: uri
        })
    end for
    if list.count() = 0 then list.push({ id: 1, name: txt("Principal"), locked: false, usesPrimary: false, color: "#1E88E5", avatarId: "", uri: "" })
    list.SortBy("id")
    storeWrite("profiles", list)
    return { ok: true, list: list }
end function

' O servidor recebe sempre a lista inteira: parte da versão atual da conta e
' muda só o perfil editado, mantendo os campos que este app não usa.
function saveProfile(params as object) as object
    result = rpc("sync_pull_profiles", {})
    if not requestOk(result) then return { ok: false, message: txt("A conta não respondeu. Tente de novo.") }
    ' Lê os addons a copiar antes de criar o perfil: se não der, nada muda na conta.
    copied = invalid
    if toInt(params.importFrom) > 0 then
        copied = addonsToCopy(params.importFrom, asList(result.json))
        if not copied.ok then return copied
    end if
    list = []
    used = {}
    for each entry in asList(result.json)
        copy = {}
        for each field in ["profile_index", "name", "avatar_color_hex", "uses_primary_addons", "uses_primary_plugins", "avatar_id", "avatar_url", "profile_background_id", "profile_background_url"]
            copy[field] = entry[field]
        end for
        list.push(copy)
        used[toInt(entry.profile_index).toStr()] = copy
    end for
    if list.count() = 0 then
        first = { profile_index: 1, name: txt("Principal"), avatar_color_hex: "#1E88E5", uses_primary_addons: false, uses_primary_plugins: false }
        list.push(first)
        used["1"] = first
    end if
    target = invalid
    if params.id > 0 then
        target = used[params.id.toStr()]
        if target = invalid then return { ok: false, message: txt("Este perfil não existe mais na conta.") }
    else
        free = 0
        for index = 6 to 2 step -1
            if used[index.toStr()] = invalid then free = index
        end for
        if free = 0 then return { ok: false, message: txt("A conta já tem 6 perfis, o máximo do Nuvio.") }
        target = { profile_index: free, uses_primary_plugins: false }
        list.push(target)
    end if
    target.name = params.name
    target.uses_primary_addons = params.usesPrimary and toInt(target.profile_index) <> 1
    if params.changedAvatar then
        target.avatar_id = invalid
        target.avatar_url = invalid
        if params.avatarId <> "" then target.avatar_id = params.avatarId
        target.avatar_color_hex = params.color
    end if
    if copied <> invalid then target.uses_primary_addons = false
    if params.dryRun = true then
        print "[perfis] ensaio, nada enviado: "; FormatJson(list)
        if copied <> invalid then print "[perfis] ensaio, addons a copiar="; copied.rows.count(); " so desta TV="; copied.own.count()
        return { ok: true }
    end if
    sent = rpc("sync_push_profiles", { p_client_max_profiles: 6, p_profiles: list, p_origin_client_id: clientId() })
    print "[perfis] envio http="; sent.code; " perfis="; list.count()
    if not requestOk(sent) then return { ok: false, message: txt("A conta recusou a alteração. Nada mudou.") }
    fetchProfiles()
    index = toInt(target.profile_index)
    ' O número pode ter sido de um perfil apagado: não herda os addons dele.
    if params.id <= 0 then saveOwn(index.toStr(), [])
    if copied <> invalid and not pasteAddons(index, copied) then
        ' Devolve o número do perfil: salvar de novo repete só a cópia, sem criar outro.
        return { ok: false, id: index, message: txt("O perfil foi criado, mas os addons não foram copiados. Salve de novo para tentar outra vez.") }
    end if
    return { ok: true }
end function

function addonRows(profile as integer) as object
    owner = rpc("get_sync_owner", {})
    if not requestOk(owner) or toText(owner.json) = "" then return { ok: false, rows: [] }
    result = cloudCall("/rest/v1/addons?select=url,name,enabled,sort_order&order=sort_order&user_id=eq." + toText(owner.json).EncodeUriComponent() + "&profile_id=eq." + profile.toStr(), invalid)
    return { ok: requestOk(result), rows: asList(result.json) }
end function

' Addons do perfil de origem: os da conta e os que só existem nesta TV.
function addonsToCopy(source as integer, profiles as object) as object
    from = source
    for each entry in profiles
        if toInt(entry.profile_index) = source and source <> 1 and isTrue(entry.uses_primary_addons) then from = 1
    end for
    found = addonRows(from)
    if not found.ok then return { ok: false, message: txt("Não consegui ler os addons do outro perfil. Nada mudou. Tente de novo.") }
    rows = copyRows(found.rows)
    own = ownAddons(source.toStr())
    if rows.count() = 0 and own.count() = 0 then return { ok: false, message: txt("Esse perfil não tem addons para copiar. Escolha outro.") }
    return { ok: true, rows: rows, own: own }
end function

' Mesma ordem, nome e situação (ligado ou desligado) do perfil de origem.
function copyRows(rows as object) as object
    out = []
    for each entry in rows
        if isMap(entry) and toText(entry.url) <> "" then
            row = { url: toText(entry.url), sort_order: out.count(), enabled: not isFalse(entry.enabled) }
            if toText(entry.name) <> "" then row.name = toText(entry.name)
            out.push(row)
        end if
    end for
    return out
end function

function pasteAddons(profile as integer, copied as object) as boolean
    if copied.rows.count() > 0 then
        sent = rpc("sync_push_addons", { p_addons: copied.rows, p_profile_id: profile, p_origin_client_id: clientId() })
        print "[perfis] addons copiados="; copied.rows.count(); " http="; sent.code
        if not requestOk(sent) then return false
    end if
    if copied.own.count() = 0 then return true
    return saveOwn(profile.toStr(), copied.own)
end function

' "ok", "wrong" ou "offline"
function unlockProfile(id as integer, pin as string) as string
    result = rpc("verify_profile_pin", { p_profile_id: id, p_pin: pin })
    if result.code <= 0 or result.code >= 500 then return "offline"
    reply = result.json
    if isArray(reply) then reply = reply[0]
    if requestOk(result) and isMap(reply) and isTrue(reply.unlocked) then return "ok"
    return "wrong"
end function

function chooseProfile(params as object) as object
    session = storeRead("session", invalid)
    if session = invalid then return { ok: false, reason: "session" }
    switched = toInt(session.profile, 1) <> params.id
    if not params.locked and not params.checked then
        ' A lista na tela ainda é a guardada: o PIN pode ter sido criado depois, em outro aparelho.
        locks = profileLocks()
        if locks <> invalid and locks[params.id.toStr()] = true then return { ok: false, reason: "locked" }
        ' Sem internet, só o perfil que já estava em uso abre.
        if locks = invalid and switched then return { ok: false, reason: "offline" }
    end if
    if params.locked then
        answer = unlockProfile(params.id, params.pin)
        if answer <> "ok" then return { ok: false, reason: answer }
    end if
    ownMap()
    if switched then
        ' Envia o que falta do perfil atual antes de trocar os dados locais.
        if not pushOutbox() then return { ok: false, reason: "unsent" }
        clearLocal()
    end if
    ' As consultas acima podem ter renovado a sessão.
    session = storeRead("session", invalid)
    if session = invalid then return { ok: false, reason: "session" }
    session.profile = params.id
    session.usesPrimary = params.usesPrimary
    if not storeWrite("session", session) then return { ok: false, reason: "memory" }
    adoptOwn(params.id.toStr())
    return { ok: true, switched: switched }
end function

' ---- Envio ----

' false quando ainda resta algo a enviar.
function pushOutbox() as boolean
    list = queueList()
    if list.count() = 0 then return true
    profile = toInt(storeRead("session", {}).profile, 1)
    calls = [
        { kind: "progress", name: "sync_push_watch_progress", field: "p_entries" }
        { kind: "watched", name: "sync_push_watched_items", field: "p_items" }
        { kind: "libraryAdd", name: "sync_push_library_items", field: "p_items" }
        { kind: "libraryDel", name: "sync_delete_library_items", field: "p_keys" }
        { kind: "progressDel", name: "sync_delete_watch_progress", field: "p_keys" }
    ]
    allSent = true
    for each request in calls
        group = []
        for each entry in list
            if entry.item.kind = request.kind then group.push(entry)
        end for
        if group.count() > 0 then
            code = pushGroup(request, group, profile)
            if isRefusal(code) and group.count() > 1 then
                ' Um item ruim derruba o lote: envia um a um para os bons passarem.
                for each entry in group
                    single = pushGroup(request, [entry], profile)
                    if isRefusal(single) then queueRefused(entry)
                    if single <= 0 then return false
                    if single < 200 or single >= 300 then allSent = false
                end for
            else
                if isRefusal(code) then queueRefused(group[0])
                ' Sem resposta: insistir nos outros grupos só faria a pessoa esperar.
                if code <= 0 then return false
                if code < 200 or code >= 300 then allSent = false
            end if
        end if
    end for
    return allSent
end function

function pushGroup(request as object, group as object, profile as integer) as integer
    body = { p_profile_id: profile, p_origin_client_id: clientId() }
    rows = []
    for each entry in group
        rows.push(remoteForm(entry.item))
    end for
    body[request.field] = rows
    result = rpc(request.name, body)
    print "[conta] envio "; request.kind; " itens="; rows.count(); " http="; result.code
    if requestOk(result) then
        for each entry in group
            queueForget(entry)
        end for
    end if
    return result.code
end function

' O servidor entendeu e não aceita o conteúdo. Sessão, limite de uso e queda do serviço não contam.
function isRefusal(code as integer) as boolean
    return code = 400 or code = 409 or code = 413 or code = 422
end function

function clientId() as string
    id = toText(storeRead("client", ""))
    if id = "" then
        id = "varanda-" + CreateObject("roDeviceInfo").GetRandomUUID()
        storeWrite("client", id)
    end if
    return id
end function

function millis(seconds as dynamic) as longinteger
    return toInt(seconds) * 1000&
end function

function remoteForm(item as object) as dynamic
    if item.kind = "progressDel" then return item.key
    meta = item.meta
    out = {}
    out.content_id = meta.id
    out.content_type = meta.type
    if item.kind = "libraryDel" then return out
    if item.kind = "libraryAdd" then
        out.append({ name: meta.name, poster: meta.poster, poster_shape: "POSTER", background: invalid, description: invalid, release_info: meta.year
            imdb_rating: invalid, genres: [], addon_base_url: invalid, added_at: millis(item.at), status: invalid, status_updated_at: invalid })
        return out
    end if
    episode = toInt(item.video.episode) > 0
    if item.kind = "watched" then
        out.append({ title: meta.name, season: invalid, episode: invalid, watched_at: millis(item.at) })
    else
        out.append({ video_id: item.video.id, position: millis(item.position), duration: millis(item.duration), last_watched: millis(item.at), progress_key: progressKey(meta.id, item.video) })
    end if
    if episode then
        out.season = toInt(item.video.season)
        out.episode = toInt(item.video.episode)
    end if
    return out
end function

' ---- Recebimento ----

' Alguém quer trocar de perfil ou sair: a sincronização para no próximo passo seguro.
function onHold() as boolean
    return m.global.syncHold = true
end function

function syncAll() as object
    session = storeRead("session", invalid)
    if session = invalid then return { ok: false, signedIn: false }
    pushed = pushOutbox()
    ok = not onHold() and pullAddons()
    if pushed and not onHold() then
        ok = pullLibrary() and ok
        if not onHold() then pullCollections()
        ok = not onHold() and pullWatched() and ok
        ok = not onHold() and pullProgress() and ok
    end if
    return { ok: ok and pushed and not onHold(), signedIn: storeRead("session", invalid) <> invalid }
end function

function pullAddons() as boolean
    session = storeRead("session", {})
    profile = toInt(session.profile, 1)
    if isTrue(session.usesPrimary) then profile = 1
    found = addonRows(profile)
    if not found.ok then return false
    remote = []
    known = {}
    for each entry in found.rows
        url = canonicalAddonUrl(toText(entry.url))
        known[LCase(url)] = true
        if url <> "" and not isFalse(entry.enabled) then remote.push(url)
    end for
    print "[conta] addons recebidos="; remote.count()
    if known.count() = 0 then return true
    ' Mantém os addons adicionados só nesta TV; os padrão dão lugar aos da conta.
    for each url in ownAddons()
        if known[LCase(url)] = invalid then remote.push(url)
    end for
    return storeWrite("addons", remote)
end function

function pullLibrary() as boolean
    result = rpc("sync_pull_library", { p_profile_id: toInt(storeRead("session", {}).profile, 1), p_limit: 500, p_offset: 0 })
    if not requestOk(result) then return false
    list = []
    for each entry in asList(result.json)
        list.push({ meta: { id: toText(entry.content_id), type: toText(entry.content_type), name: toText(entry.name, txt("Sem título")), poster: toText(entry.poster), year: toText(entry.release_info) }, at: remoteSeconds(entry.added_at) })
    end for
    print "[conta] biblioteca recebida="; list.count()
    return storeWrite("library", keepPending(list, storeRead("library", []), "l:", 40))
end function

function pullWatched() as boolean
    all = {}
    mine = storeRead("watched", {})
    for each id in mine
        if isPrivateId(id) then all[id] = mine[id]
    end for
    total = 0
    for page = 1 to 6
        result = rpc("sync_pull_watched_items", { p_profile_id: toInt(storeRead("session", {}).profile, 1), p_page: page, p_page_size: 500 })
        if not requestOk(result) then return false
        rows = asList(result.json)
        total = total + rows.count()
        for each entry in rows
            if toInt(entry.episode) > 0 then
                id = toText(entry.content_id)
                all[id] = addMark(toText(all[id]), entry, remoteSeconds(entry.watched_at))
            end if
        end for
        if rows.count() < 500 then exit for
    end for
    ' O que foi visto nesta TV e ainda não chegou à conta.
    for each entry in queueList()
        if entry.item.kind = "watched" and toInt(entry.item.video.episode) > 0 then all[entry.item.meta.id] = addMark(toText(all[entry.item.meta.id]), entry.item.video, entry.at)
    end for
    print "[conta] vistos recebidos="; total
    return storeWrite("watched", trimWatched(all, 8000))
end function

function pullProgress() as boolean
    result = rpc("sync_pull_watch_progress", { p_profile_id: toInt(storeRead("session", {}).profile, 1), p_limit: 200 })
    if not requestOk(result) then return false
    latest = {}
    for each entry in asList(result.json)
        id = toText(entry.content_id)
        at = remoteSeconds(entry.last_watched)
        if id <> "" and (latest[id] = invalid or latest[id].at < at) then latest[id] = {
            id: id, type: toText(entry.content_type, "movie"), at: at, position: remoteSeconds(entry.position), duration: remoteSeconds(entry.duration)
            video: { id: toText(entry.video_id, id), season: toInt(entry.season), episode: toInt(entry.episode), title: "" }
        }
    end for
    open = []
    for each id in latest
        entry = latest[id]
        if entry.position > 0 and (entry.duration <= 0 or entry.position < entry.duration * 0.9) then open.push(entry)
    end for
    open.SortBy("at", "r")
    known = {}
    for each entry in storeRead("library", [])
        known[entry.meta.id] = entry.meta
    end for
    for each entry in loadProgress()
        known[entry.meta.id] = entry.meta
    end for
    list = []
    for each entry in firstOf(open, 24)
        if onHold() then return false
        meta = known[entry.id]
        if meta = invalid then
            ' A conta guarda só o id; nome e pôster vêm do addon de metadados.
            detail = fetchDetail({ id: entry.id, type: entry.type, name: "", poster: "", year: "" })
            if detail.ok then meta = compactMeta(detail.meta)
        end if
        if meta <> invalid then list.push({ meta: meta, video: entry.video, position: entry.position, duration: entry.duration, at: entry.at })
    end for
    print "[conta] assistindo recebidos="; list.count()
    return storeWrite("progress", keepPending(list, loadProgress(), "p:", 24))
end function

function remoteSeconds(value as dynamic) as integer
    if value = invalid or isText(value) then return 0
    return Int(value / 1000)
end function
