' Simkl e Trakt: marcam no histórico da pessoa o que ela terminou de ver. Do Trakt vêm também a lista
' "Quero ver" e as listas usadas nas coleções. As chaves de cada site são criadas pela própria pessoa.
' https://api.simkl.org  https://developer.trakt.tv
' Desde outubro de 2026 o Trakt não dá mais Client Secret: a entrada por código usa só o Client ID. Quem tem um aplicativo
' antigo continua mandando as duas chaves.

function historyUrl(site as string, path as string) as string
    if site = "trakt" and hasPrefix(path, "/oauth/") then return "https://auth.trakt.tv" + path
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

function siteHeaders(site as string) as object
    if site = "trakt" then return traktHeaders()
    return { "User-Agent": "Varanda/" + CreateObject("roAppInfo").GetVersion() }
end function

' Um pedido na conta do perfil, com o acesso renovado se o site recusar o atual. code 0 sem conta ou sem rede.
function askSite(site as string, slot as string, method as string, path as string, body = invalid as dynamic, extra = "" as string) as object
    text = ""
    kind = ""
    if body <> invalid then
        text = FormatJson(body)
        kind = "application/json"
    end if
    reply = { code: 0, json: invalid }
    for each force in [false, true]
        token = historyToken(site, slot, force)
        if token = "" then return reply
        reply = sendRequest(method, historyUrl(site, path) + extra, token, text, kind, 15000, siteHeaders(site))
        if reply.code <> 401 then return reply
    end for
    return reply
end function

' ---- Assistindo agora ----
' Só começo e pausa: um "parou" com 80% ou mais marcaria como visto, e isso o app já faz pelo histórico, aos 90%.
' https://api.simkl.org/guides/scrobble

sub tellWatching(notices as object)
    for each notice in notices
        if notice.paused = true then dropTraktPause(notice)
        for each site in historySites()
            path = watchingPath(site, notice.stage)
            body = watchingBody(site, notice)
            if path <> "" and body <> invalid and historyAccount(site, notice.slot) <> invalid then
                extra = ""
                if site = "simkl" then extra = "&min_progress=90"
                reply = askSite(site, notice.slot, "POST", path, body, extra)
                if reply.code = 400 and notice.stage <> "start" and Instr(1, FormatJson(reply.json), "RATE_LIMIT") > 0 then
                    ' O Simkl recusa dois avisos em 20 segundos, e sem este o título ficaria como "assistindo agora".
                    sleep(21000)
                    reply = askSite(site, notice.slot, "POST", path, body, extra)
                end if
                print "["; site; "] assistindo="; notice.stage; " "; notice.progress; "% http="; reply.code
            end if
        end for
    end for
end sub

' Apaga do Trakt o ponto em que o vídeo parou.
sub dropTraktPause(notice as object)
    entry = historyEntry("trakt", notice.meta, notice.video, 0)
    if entry = invalid or historyAccount("trakt", notice.slot) = invalid then return
    kind = "episodes"
    if entry.type = "movie" then kind = "movies"
    reply = askSite("trakt", notice.slot, "GET", "/sync/playback/" + kind + "?page=1&limit=100")
    for each pause in asList(reply.json)
        if isMap(pause) and pausedHere(pause, entry) then
            gone = askSite("trakt", notice.slot, "DELETE", "/sync/playback/" + toText(pause.id))
            print "[trakt] pausa apagada http="; gone.code
        end if
    end for
end sub

function pausedHere(pause as object, entry as object) as boolean
    title = pause.movie
    if entry.type <> "movie" then title = pause.show
    if not isMap(title) or not isMap(title.ids) or toText(title.ids.imdb) <> entry.id then return false
    if entry.type = "movie" then return true
    return isMap(pause.episode) and toInt(pause.episode.season) = entry.season and toInt(pause.episode.number) = entry.episode
end function

' Visto até o fim: o Simkl retira o aviso a pedido; no Trakt ele vence sozinho.
function watchingPath(site as string, stage as string) as string
    if stage = "start" or stage = "pause" then return "/scrobble/" + stage
    if site = "simkl" then return "/scrobble/cancel"
    return ""
end function

function watchingBody(site as string, notice as object) as dynamic
    entry = historyEntry(site, notice.meta, notice.video, 0)
    if entry = invalid then return invalid
    ids = {}
    ids[entry.site] = entry.id
    ' Os sites ignoram uma pausa em 0%.
    progress = notice.progress
    if notice.stage = "pause" and progress < 1 then progress = 1
    body = { progress: progress }
    if entry.type = "movie" then
        body.movie = { ids: ids }
    else if entry.site = "imdb" then
        body.show = { ids: ids }
        body.episode = { season: entry.season, number: entry.episode }
    else
        ' No Kitsu e no MyAnimeList cada temporada é um título.
        body.anime = { ids: ids }
        body.episode = { season: 1, number: entry.episode }
    end if
    return body
end function

' ---- Notas da pessoa ----

' A nota de 1 a 10 dada ao título; 0 sem nota. ok false: nenhum site respondeu.
function myScore(meta as object) as object
    result = { ok: false, score: 0 }
    for each site in scoreSites(meta)
        scores = siteScores(site, meta.type)
        if scores <> invalid then
            result.ok = true
            if result.score = 0 then result.score = toInt(scores[scoreKey(site, meta)])
        end if
    end for
    return result
end function

function scoreKey(site as string, meta as object) as string
    who = titleCode(site, meta)
    return who.site + ":" + who.id
end function

function scoresKey(site as string, kind as string) as string
    return "notas1|" + site + "|" + kind + "|" + ownSlot()
end function

' { código do título: nota }, lido de novo depois de seis horas. invalid sem resposta.
function siteScores(site as string, kind as string) as dynamic
    saved = cacheRead(scoresKey(site, kind))
    if saved <> invalid and cacheAge(saved) < 21600 then return saved.value
    scores = {}
    if site = "trakt" then
        ok = readTraktScores(kind, scores)
    else
        ok = readSimklScores(kind, scores)
    end if
    if ok then
        cacheWrite(scoresKey(site, kind), scores, 2592000)
        return scores
    end if
    if saved <> invalid then return saved.value
    return invalid
end function

function readTraktScores(kind as string, scores as object) as boolean
    path = "/sync/ratings/shows"
    if kind = "movie" then path = "/sync/ratings/movies"
    for page = 1 to 10
        reply = askSite("trakt", ownSlot(), "GET", path + "?limit=250&page=" + page.toStr())
        if reply.code <> 200 or not isArray(reply.json) then return page > 1
        before = scores.count()
        addScores(reply.json, scores)
        ' O site pode dar menos do que o pedido por página, ou a lista inteira de uma vez.
        if reply.json.count() < 50 or scores.count() = before then exit for
    end for
    return true
end function

function readSimklScores(kind as string, scores as object) as boolean
    parts = ["shows", "anime"]
    if kind = "movie" then parts = ["movies", "anime"]
    for each part in parts
        reply = askSite("simkl", ownSlot(), "GET", "/sync/ratings/" + part + "/1,2,3,4,5,6,7,8,9,10")
        if reply.code <> 200 then return false
        if isMap(reply.json) then
            for each group in reply.json
                addScores(asList(reply.json[group]), scores)
            end for
        end if
    end for
    return true
end function

sub addScores(list as object, scores as object)
    for each entry in list
        if isMap(entry) then
            title = invalid
            for each part in ["movie", "show", "anime"]
                if isMap(entry[part]) then title = entry[part]
            end for
            score = toInt(entry.rating, toInt(entry.user_rating))
            if title <> invalid and isMap(title.ids) and score > 0 then
                for each name in ["imdb", "kitsu", "mal"]
                    code = toText(title.ids[name])
                    if code <> "" then scores[name + ":" + code] = score
                end for
            end if
        end if
    end for
end sub

' score 0 retira a nota. failed: os nomes dos sites que não aceitaram.
function saveScore(meta as object, score as integer) as object
    result = { score: score, saved: 0, failed: [] }
    for each site in scoreSites(meta)
        who = titleCode(site, meta)
        title = { ids: {} }
        title.ids[who.site] = who.id
        path = "/sync/ratings/remove"
        if score > 0 then
            path = "/sync/ratings"
            title.rating = score
        end if
        body = {}
        group = "shows"
        if meta.type = "movie" then group = "movies"
        body[group] = [title]
        reply = askSite(site, ownSlot(), "POST", path, body)
        ok = reply.code >= 200 and reply.code < 300
        ' O site responde que deu certo mesmo sem conhecer o título.
        if ok and score > 0 and isMap(reply.json) and isMap(reply.json.not_found) and asList(reply.json.not_found[group]).count() > 0 then ok = false
        print "["; site; "] nota http="; reply.code; " aceita="; ok
        if ok then
            result.saved = result.saved + 1
            saved = cacheRead(scoresKey(site, meta.type))
            if saved <> invalid then
                scores = saved.value
                scores.Delete(scoreKey(site, meta))
                if score > 0 then scores[scoreKey(site, meta)] = score
                cacheWrite(scoresKey(site, meta.type), scores, 2592000)
            end if
        else
            result.failed.push(historyName(site))
        end if
    end for
    return result
end function

' Identificação do aplicativo nos pedidos de entrada do Trakt.
function traktClient(fields as object) as object
    keys = appKeys("trakt")
    fields.client_id = keys.id
    if toText(keys.secret) <> "" then fields.client_secret = keys.secret
    return fields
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
        if site = "trakt" then page = "https://auth.trakt.tv/activate"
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
        reply = askHistory(site, "/oauth/device/token", traktClient({ code: entry.secret }))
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
    ' O acesso dos dois sites dura uma semana.
    margin = 86400
    if not force and toInt(account.until) - margin > nowSeconds() then return account.token
    fields = { grant_type: "refresh_token", refresh_token: toText(account.refresh) }
    path = "/oauth2/token"
    if site = "trakt" then
        fields = traktClient(fields)
        if fields.client_secret <> invalid then fields.redirect_uri = "urn:ietf:wg:oauth:2.0:oob"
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
            askHistory(site, "/oauth/revoke", traktClient({ token: account.token }))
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
        reply = askSite(site, slot, "POST", "/sync/history", historyBody(site, groups[slot]))
        print "["; site; "] enviados="; groups[slot].count(); " http="; reply.code
        ' Pedido que o serviço nunca vai aceitar também sai da fila.
        if (reply.code >= 200 and reply.code < 300) or reply.code = 400 or reply.code = 420 or reply.code = 422 then forgetHistory(site, groups[slot])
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
