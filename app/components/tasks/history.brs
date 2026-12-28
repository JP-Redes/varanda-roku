' Simkl e Trakt: marcam no histórico da pessoa o que ela terminou de ver. Do Trakt vêm também a lista
' "Quero ver" e as listas usadas nas coleções. As chaves de cada site são criadas pela própria pessoa.
' https://api.simkl.org  https://trakt.docs.apiary.io

function historyUrl(site as string, path as string) as string
    if site = "trakt" then return "https://api.trakt.tv" + path
    return "https://api.simkl.com" + path + "?client_id=" + appKeys(site).id + "&app-name=varanda&app-version=" + CreateObject("roAppInfo").GetVersion()
end function

function traktHeaders() as object
    return { "trakt-api-version": "2", "trakt-api-key": appKeys("trakt").id }
end function

' Pedidos de entrada: o Trakt recebe JSON; o Simkl, um formulário.
function askHistory(site as string, path as string, fields as object) as object
    keys = appKeys(site)
    if site = "trakt" then return sendRequest("POST", historyUrl(site, path), "", FormatJson(fields), "application/json", 15000, traktHeaders())
    body = "client_id=" + keys.id
    for each name in fields
        body = body + "&" + name + "=" + fields[name].EncodeUriComponent()
    end for
    return sendRequest("POST", historyUrl(site, path), "", body, "application/x-www-form-urlencoded")
end function

function sendHistory(site as string, token as string, entries as object) as object
    headers = invalid
    if site = "trakt" then headers = traktHeaders()
    return sendRequest("POST", historyUrl(site, "/sync/history"), token, FormatJson(historyBody(site, entries)), "application/json", 15000, headers)
end function

' O site respondeu que as chaves não servem.
function keysRefused(reply as object) as boolean
    if reply.code = 401 or reply.code = 403 or reply.code = 412 then return true
    return isMap(reply.json) and toText(reply.json.error) = "invalid_client"
end function

' keys: o texto que a pessoa acabou de enviar; vazio usa as chaves guardadas.
function startHistory(site as string, keys as string) as object
    if keys <> "" then
        parsed = readAppKeys(site, keys)
        if parsed = invalid then return { state: "keys" }
        ' As chaves mudaram: o acesso de quem entrou com as antigas não vale mais.
        if FormatJson(parsed) <> FormatJson(appKeys(site)) and not saveAppKeys(site, parsed) then return { state: "full" }
    end if
    saved = appKeys(site)
    if saved = invalid then return { state: "keys" }
    if site = "trakt" then
        reply = askHistory(site, "/oauth/device/code", { client_id: saved.id })
    else
        reply = askHistory(site, "/oauth2/device", { scope: "media:read media:write" })
    end if
    if isMap(reply.json) and toText(reply.json.device_code) <> "" then
        json = reply.json
        page = "https://simkl.com/pin"
        if site = "trakt" then page = "https://trakt.tv/activate"
        page = toText(json.verification_uri, toText(json.verification_url, page))
        link = toText(json.verification_uri_complete, page)
        if site = "trakt" then link = page + "/" + toText(json.user_code)
        return { state: "ok", service: site, code: toText(json.user_code), secret: json.device_code, page: page, link: link, interval: toInt(json.interval, 5), life: toInt(json.expires_in, 600) }
    end if
    if keysRefused(reply) or reply.code = 400 or reply.code = 404 then
        saveAppKeys(site, invalid)
        return { state: "keys" }
    end if
    return { state: "offline" }
end function

function pollHistory(entry as object) as string
    site = entry.service
    if appKeys(site) = invalid then return "keys"
    if site = "trakt" then
        reply = askHistory(site, "/oauth/device/token", { code: entry.secret, client_id: appKeys(site).id, client_secret: appKeys(site).secret })
    else
        reply = askHistory(site, "/oauth2/token", { grant_type: "urn:ietf:params:oauth:grant-type:device_code", device_code: entry.secret })
    end if
    account = historyTokens(reply.json, "")
    if account <> invalid then
        if not saveHistory(site, account) then return "full"
        return "approved"
    end if
    if reply.code = 0 or reply.code >= 500 then return "pending"
    if keysRefused(reply) then
        saveAppKeys(site, invalid)
        return "keys"
    end if
    if site = "trakt" then
        ' O Trakt responde só com o número: 400 esperando, 429 rápido demais, 404, 409, 410 e 418 encerram.
        if reply.code = 400 then return "pending"
        if reply.code = 429 then return "slow"
        return "expired"
    end if
    if not isMap(reply.json) then return "expired"
    reason = toText(reply.json.error)
    if reason = "authorization_pending" then return "pending"
    ' Insistir no mesmo ritmo renovaria o bloqueio.
    if reason = "slow_down" then return "slow"
    return "expired"
end function

function historyTokens(json as dynamic, refresh as string) as dynamic
    if not isMap(json) or toText(json.access_token) = "" then return invalid
    return { token: json.access_token, refresh: toText(json.refresh_token, refresh), until: nowSeconds() + toInt(json.expires_in, 604800) }
end function

' Renova antes de vencer. force: o servidor já recusou a chave atual.
function historyToken(site as string, slot as string, force = false as boolean) as string
    account = historyAccount(site, slot)
    if account = invalid then return ""
    ' O acesso do Simkl dura uma semana; o do Trakt, um dia.
    margin = 86400
    if site = "trakt" then margin = 3600
    if not force and toInt(account.until) - margin > nowSeconds() then return account.token
    fields = { grant_type: "refresh_token", refresh_token: toText(account.refresh) }
    path = "/oauth2/token"
    if site = "trakt" then
        fields.append({ client_id: appKeys(site).id, client_secret: appKeys(site).secret, redirect_uri: "urn:ietf:wg:oauth:2.0:oob" })
        path = "/oauth/token"
    end if
    reply = askHistory(site, path, fields)
    renewed = historyTokens(reply.json, toText(account.refresh))
    if renewed <> invalid then
        saveHistory(site, renewed, slot)
        return renewed.token
    end if
    ' O acesso foi retirado no site: a tela de serviços volta a oferecer a conexão.
    if (reply.code = 400 or reply.code = 401) and isMap(reply.json) and toText(reply.json.error) = "invalid_grant" then saveHistory(site, invalid, slot)
    if force then return ""
    return account.token
end function

' dropKeys: apaga também as chaves do app, que valem para todos os perfis.
sub leaveHistory(site as string, dropKeys as boolean)
    account = historyAccount(site)
    if account <> invalid then
        saveHistory(site, invalid)
        if site = "trakt" then
            askHistory(site, "/oauth/revoke", { token: account.token, client_id: appKeys(site).id, client_secret: appKeys(site).secret })
        else
            askHistory(site, "/oauth2/revoke", { token: toText(account.refresh, account.token) })
        end if
    end if
    if dropKeys then saveAppKeys(site, invalid)
end sub

sub pushHistory()
    for each site in historySites()
        pushSite(site)
    end for
end sub

' Envia a fila em um pedido por perfil. O que falhar por rede fica para a próxima.
sub pushSite(site as string)
    groups = {}
    for each entry in historyQueue(site)
        if groups[entry.slot] = invalid then groups[entry.slot] = []
        groups[entry.slot].push(entry)
    end for
    first = true
    for each slot in groups
        if not first then sleep(1100)
        first = false
        token = historyToken(site, slot)
        if token <> "" then
            reply = sendHistory(site, token, groups[slot])
            if reply.code = 401 then
                token = historyToken(site, slot, true)
                if token <> "" then reply = sendHistory(site, token, groups[slot])
            end if
            print "["; site; "] enviados="; groups[slot].count(); " http="; reply.code
            ' Pedido que o serviço nunca vai aceitar também sai da fila.
            if (reply.code >= 200 and reply.code < 300) or reply.code = 400 or reply.code = 420 or reply.code = 422 then forgetHistory(site, groups[slot])
        end if
    end for
end sub

' A tela pode ter acrescentado itens durante o envio: tira só os enviados.
sub forgetHistory(site as string, sent as object)
    gone = {}
    for each entry in sent
        gone[FormatJson(entry)] = true
    end for
    kept = []
    for each entry in historyQueue(site)
        if gone[FormatJson(entry)] <> true then kept.push(entry)
    end for
    storeWrite(site + "Queue", kept)
end sub

function historyBody(site as string, entries as object) as object
    movies = []
    shows = []
    anime = []
    clock = CreateObject("roDateTime")
    for each entry in entries
        ids = {}
        ids[entry.site] = entry.id
        clock.FromSeconds(entry.at)
        at = clock.ToISOString()
        if entry.type = "movie" then
            movies.push({ ids: ids, watched_at: at })
        else if entry.site = "imdb" then
            show = { ids: ids, seasons: [{ number: entry.season, episodes: [{ number: entry.episode, watched_at: at }] }] }
            ' Os addons numeram as temporadas de anime como o TVDB.
            if site = "simkl" then show.use_tvdb_anime_seasons = true
            shows.push(show)
        else
            anime.push({ ids: ids, episodes: [{ number: entry.episode, watched_at: at }] })
        end if
    end for
    body = {}
    if movies.count() > 0 then body.movies = movies
    if shows.count() > 0 then body.shows = shows
    if anime.count() > 0 then body.anime = anime
    return body
end function

' ---- Listas do Trakt ----

function traktRead(path as string, token = "" as string) as dynamic
    if appKeys("trakt") = invalid then return invalid
    reply = sendRequest("GET", historyUrl("trakt", path), token, "", "", 15000, traktHeaders())
    if reply.code <> 200 then
        print "[trakt] lista http="; reply.code
        return invalid
    end if
    return reply.json
end function

function traktItems(json as dynamic, kind = "" as string) as object
    items = []
    for each entry in asList(json)
        item = traktItem(entry)
        if item <> invalid and (kind = "" or item.type = kind) then items.push(item)
    end for
    return items
end function

' Filme ou série de uma lista; episódios, temporadas e pessoas ficam de fora.
function traktItem(entry as dynamic) as dynamic
    if not isMap(entry) then return invalid
    title = entry.movie
    kind = "movie"
    if not isMap(title) then
        if entry.type <> invalid and toText(entry.type) <> "show" then return invalid
        title = entry.show
        kind = "series"
    end if
    if not isMap(title) or not isMap(title.ids) then return invalid
    id = toText(title.ids.imdb)
    poster = ""
    if hasPrefix(id, "tt") then
        poster = "https://images.metahub.space/poster/medium/" + id + "/img"
    else if toInt(title.ids.tmdb) > 0 then
        id = "tmdb:" + toText(title.ids.tmdb)
    else
        return invalid
    end if
    json = { id: id, type: kind, name: title.title, poster: poster, description: title.overview, year: title.year }
    if toInt(title.year) = 0 then json.year = ""
    return slimMeta(json, kind)
end function

' A lista "Quero ver" (watchlist) do perfil, que vira uma fileira no Início.
function watchlistKey() as string
    return "watchlist1|" + ownSlot()
end function

function refreshWatchlist() as object
    token = historyToken("trakt", ownSlot())
    if token = "" then return []
    json = traktRead("/sync/watchlist?extended=full&page=1&limit=60", token)
    if not isArray(json) then return []
    items = traktItems(json)
    cacheWrite(watchlistKey(), items, 2592000)
    return items
end function

function watchlistRow(items as object) as object
    row = CreateObject("roSGNode", "ContentNode")
    row.title = txt("Quero ver, do Trakt")
    for each item in items
        row.appendChild(metaNode(item))
    end for
    return row
end function

' Lista do Trakt usada como fonte de uma pasta de coleção.
function fetchTrakt(source as object, skip as integer) as object
    page = skip \ 50 + 1
    kind = "movie,show"
    if source.type = "movie" then kind = "movie"
    if source.type = "tv" then kind = "show"
    json = traktRead("/lists/" + source.trakt.EncodeUriComponent() + "/items/" + kind + "?extended=full&limit=50&page=" + page.toStr())
    if not isArray(json) then return { ok: false, items: [], count: 0 }
    return { ok: true, items: traktItems(json), count: json.count() }
end function
