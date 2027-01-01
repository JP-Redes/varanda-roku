' Servidor Jellyfin ou Emby da própria pessoa (os dois nasceram do mesmo projeto e respondem quase igual): catálogos, detalhes, fontes, reprodução e ponto do vídeo.

function jellyfinHeader(token as string) as string
    text = "MediaBrowser Client=" + quoted("Varanda") + ", Device=" + quoted("Roku") + ", DeviceId=" + quoted(clientId()) + ", Version=" + quoted(CreateObject("roAppInfo").GetVersion())
    if token <> "" then text = text + ", Token=" + quoted(token)
    return text
end function

function quoted(text as string) as string
    return Chr(34) + text + Chr(34)
end function

' O Emby lê a chave em cabeçalhos próprios.
function serverHeaders(account as object) as object
    token = toText(account.token)
    if account.kind <> "emby" then return { "Authorization": jellyfinHeader(token) }
    headers = { "X-Emby-Authorization": jellyfinHeader("") }
    if token <> "" then headers["X-Emby-Token"] = token
    return headers
end function

function askJellyfin(method as string, account as object, path as string, body = invalid as dynamic, timeoutMs = 10000 as integer) as object
    text = ""
    if body <> invalid then text = FormatJson(body)
    return sendRequest(method, account.url + path, "", text, "application/json", timeoutMs, serverHeaders(account))
end function

function refusedText(kind as string) as string
    return txt("O servidor recusou o acesso. Conecte de novo em Ajustes, Serviços: ") + serverName(kind) + "."
end function

function silentText(kind as string) as string
    return txt("O seu servidor não respondeu: ") + serverName(kind) + "."
end function

function goodCode(code as integer) as boolean
    return code >= 200 and code < 300
end function

' ---- Entrar ----

' Confere o endereço e pede um código do Quick Connect. quick false: o servidor só aceita usuário e senha.
function startServer(kind as string, raw = "" as string) as object
    if kind = "plex" then return startPlex()
    url = serverAddress(raw)
    if url = "" then return { state: "address" }
    server = { url: url, kind: kind }
    info = askJellyfin("GET", server, "/System/Info/Public")
    if not isMap(info.json) or toText(info.json.version) = "" then return { state: "offline" }
    entry = { state: "ok", service: kind, kind: kind, url: url, server: plainText(toText(info.json.serverName, serverName(kind))), quick: false }
    ' O Emby não tem Conexão rápida.
    if kind = "emby" then return entry
    reply = askJellyfin("POST", server, "/QuickConnect/Initiate")
    if isMap(reply.json) and toText(reply.json.secret) <> "" and toText(reply.json.code) <> "" then
        entry.append({ quick: true, secret: reply.json.secret, code: toText(reply.json.code), page: url, link: url + "/web/#/quickconnect", interval: 5, life: 600 })
    end if
    return entry
end function

function pollServer(entry as object) as string
    if entry.service = "plex" then return pollPlex(entry)
    reply = askJellyfin("GET", entry, "/QuickConnect/Connect?secret=" + entry.secret.EncodeUriComponent())
    if reply.code = 0 or reply.code >= 500 then return "pending"
    if not isMap(reply.json) then return "expired"
    if not isTrue(reply.json.authenticated) then return "pending"
    reply = askJellyfin("POST", entry, "/Users/AuthenticateWithQuickConnect", { "Secret": entry.secret })
    return saveJellyfin(entry, reply)
end function

function loginJellyfin(entry as object, user as string, password as string) as string
    return saveJellyfin(entry, askJellyfin("POST", entry, "/Users/AuthenticateByName", { "Username": user, "Pw": password }))
end function

function saveJellyfin(entry as object, reply as object) as string
    if reply.code = 0 then return "offline"
    if not goodCode(reply.code) or not isMap(reply.json) or not isMap(reply.json.user) or toText(reply.json.accessToken) = "" then return "denied"
    account = { url: entry.url, token: reply.json.accessToken, user: toText(reply.json.user.id), name: plainText(toText(reply.json.user.name)), server: toText(entry.server) }
    if not storeWrite(entry.kind, account) then return "full"
    return "approved"
end function

function serverState(account as dynamic) as string
    if account = invalid then return "denied"
    if account.kind = "plex" then return plexState(account)
    path = "/Users/Me"
    if account.kind = "emby" then path = "/Users/" + account.user
    reply = askJellyfin("GET", account, path)
    if goodCode(reply.code) then return "active"
    if reply.code = 401 or reply.code = 403 then return "denied"
    return "offline"
end function

sub leaveServer(kind as string)
    account = serverAccount(kind)
    storeDelete(kind)
    if account <> invalid and kind <> "plex" then askJellyfin("POST", account, "/Sessions/Logout", invalid, 5000)
end sub

' ---- Catálogos ----

function serverManifest(account as object) as object
    name = serverName(account.kind)
    mark = serverMark(account.kind)
    catalogs = []
    for each kind in ["movie", "series"]
        catalogs.push(serverCatalog("recentes", kind, txt("Novidades do ") + name, false))
        catalogs.push(serverCatalog("tudo", kind, txt("Tudo do ") + name, true))
    end for
    return {
        url: account.kind + ":", id: account.kind, name: name, description: toText(account.server), types: ["movie", "series"], idPrefixes: ["tt", mark]
        resources: ["catalog", "stream", { name: "meta", idPrefixes: [mark] }], catalogs: catalogs
    }
end function

' O catálogo completo fica em Explorar e na busca; o de novidades vira fileira.
function serverCatalog(id as string, kind as string, name as string, whole as boolean) as object
    return { id: id, type: kind, name: name, canSearch: whole, canSkip: true, needsExtra: false, needsOther: false, hidden: whole, genres: [], needsGenre: false, needsOtherThanGenre: false }
end function

' O pedido de um catálogo: { url } nos addons e { url, headers, timeout } no servidor da pessoa.
function catalogRequest(base as string, kind as string, id as string, extra = "" as string) as object
    if not isPersonal(base) then return { url: resourceUrl(base, "catalog", kind, id, extra) }
    account = serverOf(base)
    if account = invalid then return { url: "" }
    if account.kind = "plex" then return plexCatalog(account, kind, id, extra)
    path = "&recursive=true&collapseBoxSetItems=false&enableTotalRecordCount=false&limit=50&fields=" + titleFields() + "&includeItemTypes=" + jellyfinType(kind)
    if id = "recentes" then path = path + "&sortBy=DateCreated&sortOrder=Descending" else path = path + "&sortBy=SortName&sortOrder=Ascending"
    if extra <> "" then path = path + "&" + extra.Replace("search=", "searchTerm=").Replace("skip=", "startIndex=")
    return jellyfinJob(account, "/Items", path)
end function

' O Emby só manda o ano e a nota quando pedidos.
function titleFields() as string
    return "ProviderIds,Overview,Genres,ProductionYear,CommunityRating"
end function

function jellyfinType(kind as string) as string
    if kind = "movie" then return "Movie"
    return "Series"
end function

function jellyfinJob(account as object, path as string, query as string) as object
    return { url: account.url + path + "?userId=" + account.user + query, headers: serverHeaders(account), timeout: 8000 }
end function

' A resposta do servidor no mesmo formato da dos addons.
function catalogJson(json as dynamic, base as string) as dynamic
    if not isPersonal(base) or not isMap(json) or json.metas <> invalid then return json
    account = serverOf(base)
    if account = invalid then return invalid
    metas = []
    if account.kind = "plex" then
        items = plexItems(json)
        if items = invalid then return invalid
        for each item in items
            if isMap(item) and toText(item.ratingKey) <> "" then metas.push(plexTitle(item, account))
        end for
        return { metas: metas }
    end if
    if not isArray(json.items) then return invalid
    for each item in json.items
        if isMap(item) and toText(item.id) <> "" then metas.push(jellyfinTitle(item, account))
    end for
    return { metas: metas }
end function

' Com o código do IMDb, o título é o mesmo dos addons: detalhes em português, outras fontes e progresso na conta.
function jellyfinTitle(item as object, account as object) as object
    id = serverMark(account.kind) + item.id
    if isMap(item.providerIds) and CreateObject("roRegex", "^tt\d+$", "").IsMatch(toText(item.providerIds.imdb)) then id = toText(item.providerIds.imdb)
    kind = "movie"
    if toText(item.type) = "Series" then kind = "series"
    meta = { id: id, type: kind, name: toText(item.name), description: toText(item.overview), year: toText(item.productionYear), genres: [], poster: "", background: "", logo: "" }
    for each genre in asList(item.genres)
        meta.genres.push(genreName(toText(genre)))
    end for
    if item.communityRating <> invalid then meta.imdbRating = oneDecimal(item.communityRating)
    seconds = tickSeconds(item.runTimeTicks)
    if seconds > 0 then meta.runtime = formatClock(seconds)
    picture = account.url + "/Items/" + item.id + "/Images/"
    if isMap(item.imageTags) then
        if toText(item.imageTags.primary) <> "" then meta.poster = picture + "Primary?maxWidth=400&tag=" + item.imageTags.primary
        if toText(item.imageTags.logo) <> "" then meta.logo = picture + "Logo?maxWidth=700&tag=" + item.imageTags.logo
    end if
    if asList(item.backdropImageTags).count() > 0 then meta.background = picture + "Backdrop/0?maxWidth=1280&tag=" + toText(item.backdropImageTags[0])
    cast = []
    for each person in asList(item.people)
        if isMap(person) and toText(person.type) = "Actor" then cast.push(toText(person.name))
    end for
    meta.cast = cast
    return meta
end function

function oneDecimal(value as dynamic) as string
    tenths = Int(value * 10 + 0.5)
    return (tenths \ 10).toStr() + "." + (tenths mod 10).toStr()
end function

' O Jellyfin conta em décimos de microssegundo, que passam do tamanho de um inteiro comum.
function tickSeconds(ticks as dynamic) as integer
    if ticks = invalid or isText(ticks) then return 0
    return Int(ticks / 10000000)
end function

' ---- Detalhes de um título que só existe no servidor ----

function fetchMeta(base as string, kind as string, id as string) as dynamic
    if not isPersonal(base) then return getJson(resourceUrl(base, "meta", kind, id))
    account = serverOf(base)
    if account = invalid then return invalid
    if account.kind = "plex" then return plexMeta(account, id)
    item = Mid(id, 4)
    reply = askJellyfin("GET", account, "/Items?userId=" + account.user + "&fields=" + titleFields() + ",People&ids=" + item.EncodeUriComponent())
    if not isMap(reply.json) or asList(reply.json.items).count() = 0 then return invalid
    meta = jellyfinTitle(reply.json.items[0], account)
    meta.id = id
    if meta.type = "series" then
        reply = askJellyfin("GET", account, "/Shows/" + item.EncodeUriComponent() + "/Episodes?userId=" + account.user + "&fields=Overview,PremiereDate")
        if not isMap(reply.json) then return invalid
        meta.videos = jellyfinEpisodes(reply.json, account)
    end if
    return { meta: meta }
end function

function jellyfinEpisodes(json as object, account as object) as object
    videos = []
    for each item in asList(json.items)
        if isMap(item) and toInt(item.indexNumber) > 0 then
            thumb = ""
            if isMap(item.imageTags) and toText(item.imageTags.primary) <> "" then thumb = account.url + "/Items/" + item.id + "/Images/Primary?maxWidth=600&tag=" + item.imageTags.primary
            videos.push({ id: serverMark(account.kind) + item.id, season: toInt(item.parentIndexNumber), episode: toInt(item.indexNumber), name: toText(item.name), overview: toText(item.overview), released: toText(item.premiereDate), thumbnail: thumb })
        end if
    end for
    return videos
end function

' ---- Fontes ----
' O servidor não procura pelo código do IMDb: o app guarda por 15 minutos um índice { tt…: id }.

function serverSearch(account as object, kind as string, id as string) as dynamic
    if hasPrefix(id, serverMark(account.kind)) then return itemJob(account, { kind: kind, id: Mid(id, 4), season: 0, episode: 0 })
    parts = id.Split(":")
    wanted = { kind: kind, imdb: parts[0], season: 0, episode: 0 }
    if parts.count() >= 3 then
        wanted.season = toInt(parts[1])
        wanted.episode = toInt(parts[2])
    end if
    saved = cacheRead(indexKey(account, kind))
    if saved <> invalid then
        if toText(saved.value[wanted.imdb]) = "" then return invalid
        wanted.id = saved.value[wanted.imdb]
        return itemJob(account, wanted)
    end if
    return indexJob(account, wanted)
end function

function indexJob(account as object, wanted as object) as object
    if account.kind = "plex" then
        job = plexIndexJob(account, wanted)
    else
        job = jellyfinJob(account, "/Items", "&recursive=true&collapseBoxSetItems=false&enableImages=false&enableTotalRecordCount=false&enableUserData=false&limit=15000&fields=ProviderIds&includeItemTypes=Movie,Series")
    end if
    job.append({ server: "index", account: account, wanted: wanted, name: serverName(account.kind) })
    return job
end function

' No Plex, filmes e séries vêm em pedidos separados.
function indexKey(account as object, kind as string) as string
    if account.kind <> "plex" then kind = ""
    return "jfindex|" + account.url + "|" + account.user + "|" + kind
end function

function itemJob(account as object, wanted as object) as object
    if account.kind = "plex" then
        job = plexItemJob(account, wanted)
    else if wanted.episode > 0 then
        job = jellyfinJob(account, "/Shows/" + wanted.id.EncodeUriComponent() + "/Episodes", "&fields=MediaSources&season=" + wanted.season.toStr())
    else
        job = jellyfinJob(account, "/Items", "&fields=MediaSources&ids=" + wanted.id.EncodeUriComponent())
    end if
    job.append({ server: "item", account: account, wanted: wanted, name: serverName(account.kind) })
    return job
end function

sub collectServer(ctx as object, job as object, json as dynamic)
    plex = job.account.kind = "plex"
    if not isMap(json) or (plex and plexItems(json) = invalid) or (not plex and not isArray(json.items)) then
        ctx.top.chunk = { addon: job.name, streams: [], skipped: 0, hidden: 0, torrents: ctx.torrents, failed: true }
        return
    end if
    wanted = job.wanted
    if job.server = "index" then
        index = serverIndex(job.account, json)
        cacheWrite(indexKey(job.account, wanted.kind), index, 900)
        if toText(index[wanted.imdb]) = "" then return
        wanted.id = index[wanted.imdb]
        ' getAll continua enquanto a lista de pedidos crescer.
        ctx.jobs.push(itemJob(job.account, wanted))
        return
    end if
    if plex then streams = plexStreams(json, wanted) else streams = jellyfinStreams(json, wanted, job.account.kind)
    if streams.count() > 0 then ctx.top.chunk = { addon: job.name, streams: streams, skipped: 0, hidden: 0, torrents: ctx.torrents, failed: false }
end sub

function serverIndex(account as object, json as object) as object
    if account.kind = "plex" then return plexIndex(json)
    return jellyfinIndex(json)
end function

' O código do título no servidor; "" se ele não está lá.
function serverItem(account as object, meta as object) as string
    if hasPrefix(meta.id, serverMark(account.kind)) then return Mid(meta.id, 4)
    if not hasPrefix(meta.id, "tt") then return ""
    key = indexKey(account, meta.type)
    saved = cacheRead(key)
    if saved <> invalid then return toText(saved.value[meta.id])
    job = indexJob(account, { kind: meta.type, imdb: meta.id, season: 0, episode: 0 })
    json = sendRequest("GET", job.url, "", "", "", 8000, job.headers).json
    if not isMap(json) then return ""
    index = serverIndex(account, json)
    cacheWrite(key, index, 900)
    return toText(index[meta.id])
end function

function serverTrailer(account as object, meta as object) as object
    none = { url: "", format: "" }
    item = serverItem(account, meta)
    if item = "" then return none
    if account.kind = "plex" then return plexTrailer(account, item)
    path = "/Items/" + item + "/LocalTrailers?userId=" + account.user
    if account.kind = "emby" then path = "/Users/" + account.user + "/Items/" + item + "/LocalTrailers"
    list = asList(askJellyfin("GET", account, path, invalid, 6000).json)
    if list.count() = 0 or not isMap(list[0]) or toText(list[0].id) = "" then return none
    opened = openServer({ kind: account.kind, item: toText(list[0].id), source: "" })
    if opened.problem <> invalid then return none
    return { url: opened.url, format: opened.format }
end function

function jellyfinIndex(json as object) as object
    index = {}
    for each item in json.items
        if isMap(item) and isMap(item.providerIds) and toText(item.providerIds.imdb) <> "" then index[toText(item.providerIds.imdb)] = toText(item.id)
    end for
    return index
end function

function jellyfinStreams(json as object, wanted as object, kind = "jellyfin" as string) as object
    streams = []
    for each item in json.items
        first = toInt(item.indexNumber)
        last = toInt(item.indexNumberEnd, first)
        if wanted.episode <= 0 or (wanted.episode >= first and wanted.episode <= last and toInt(item.parentIndexNumber) = wanted.season) then
            for each source in asList(item.mediaSources)
                if isMap(source) and toText(source.id) <> "" then streams.push(jellyfinStream(toText(item.id), source, kind))
            end for
        end if
    end for
    return streams
end function

function jellyfinStream(item as string, source as object, home as string) as object
    quality = ""
    facts = []
    voices = {}
    for each track in asList(source.mediaStreams)
        kind = toText(track.type)
        if kind = "Video" and quality = "" then
            quality = widthQuality(toInt(track.width))
            facts.push(toText(track.displayTitle))
        else if kind = "Audio" and voices.count() < 3 then
            title = toText(track.displayTitle)
            if voices[title] = invalid then facts.push(title)
            voices[title] = true
        end if
    end for
    size = sizeText(source.size)
    if size <> "" then facts.push(size)
    stream = serverStream(home, item, toText(source.id))
    stream.append({ name: plainText(toText(source.name, serverName(home))), detail: joinText(facts, "     "), quality: quality })
    return stream
end function

function serverStream(kind as string, item as string, source as string) as object
    return {
        url: kind + "://" + item + "/" + source, torrent: invalid, name: serverName(kind), detail: "", filename: "", headers: {}
        addon: serverName(kind), warning: "", quality: "", service: "", ready: false, bingeGroup: kind, videoHash: "", videoSize: "", subtitles: [], server: { kind: kind, item: item, source: source }
    }
end function

function widthQuality(width as integer) as string
    if width >= 3200 then return "4K"
    if width >= 2400 then return "1440p"
    if width >= 1700 then return "1080p"
    if width >= 1100 then return "720p"
    if width > 0 then return "480p"
    return ""
end function

function sizeText(bytes as dynamic) as string
    if bytes = invalid or isText(bytes) then return ""
    megas = Int(bytes / 1000000)
    if megas <= 0 then return ""
    if megas < 1000 then return megas.toStr() + " MB"
    return oneDecimal(megas / 1000).Replace(".", decimalMark()) + " GB"
end function

' ---- Reprodução ----

' O que esta Roku toca sem ajuda. O resto o servidor converte para H.264 e AAC.
function jellyfinProfile() as object
    device = CreateObject("roDeviceInfo")
    videos = "h264"
    for each codec in ["hevc", "vp9", "av1"]
        if device.CanDecodeVideo({ Codec: codec }).result = true then videos = videos + "," + codec
    end for
    sounds = "aac,mp3,flac"
    for each codec in ["ac3", "eac3", "dts"]
        if device.CanDecodeAudio({ Codec: codec }).result = true then sounds = sounds + "," + codec
    end for
    return {
        "MaxStreamingBitrate": 60000000
        "DirectPlayProfiles": [{ "Type": "Video", "Container": "mp4,m4v,mov,mkv", "VideoCodec": videos, "AudioCodec": sounds }]
        "TranscodingProfiles": [{ "Type": "Video", "Container": "ts", "Protocol": "hls", "VideoCodec": "h264", "AudioCodec": "aac", "Context": "Streaming", "MaxAudioChannels": "2" }]
        "CodecProfiles": [{ "Type": "Video", "Codec": "h264", "Conditions": [{ "Condition": "LessThanEqual", "Property": "VideoBitDepth", "Value": "8", "IsRequired": false }] }]
        "SubtitleProfiles": [{ "Format": "srt", "Method": "External" }, { "Format": "vtt", "Method": "External" }]
    }
end function

function openServer(target as object) as object
    account = serverAccount(target.kind)
    if account = invalid then return { problem: txt("Este servidor não está mais conectado a esta TV.") }
    if account.kind = "plex" then return openPlex(account, target)
    ' O Jellyfin trocou o nome do parâmetro; o Emby segue com o antigo.
    keyName = "ApiKey="
    if account.kind = "emby" then keyName = "api_key="
    body = { "UserId": account.user, "DeviceProfile": jellyfinProfile() }
    if target.source <> "" then body["MediaSourceId"] = target.source
    reply = askJellyfin("POST", account, "/Items/" + target.item + "/PlaybackInfo?userId=" + account.user, body, 20000)
    if reply.code = 401 or reply.code = 403 then return { problem: refusedText(account.kind) }
    if not isMap(reply.json) then return { problem: silentText(account.kind) }
    source = invalid
    for each entry in asList(reply.json.mediaSources)
        if isMap(entry) and (source = invalid or toText(entry.id) = target.source) then source = entry
    end for
    if source = invalid then return { problem: txt("O servidor não liberou este vídeo para o seu usuário.") }
    opened = { headers: {}, subtitles: [], playing: { kind: account.kind, item: target.item, source: toText(source.id), session: toText(reply.json.playSessionId), method: "DirectPlay" } }
    if isTrue(source.supportsDirectPlay) then
        ' A chave vai no endereço, e não em um cabeçalho: a Roku repetiria o cabeçalho a quem hospeda as legendas.
        opened.format = "mp4"
        if CreateObject("roRegex", "mkv|webm|matroska", "i").IsMatch(toText(source.container)) then opened.format = "mkv"
        opened.url = account.url + "/Videos/" + target.item + "/stream?static=true&mediaSourceId=" + toText(source.id).EncodeUriComponent() + "&" + keyName + account.token.EncodeUriComponent()
    else if toText(source.transcodingUrl) <> "" then
        opened.format = "hls"
        opened.url = account.url + source.transcodingUrl
        opened.playing.method = "Transcode"
    else
        return { problem: txt("O servidor não consegue converter este vídeo para a Roku. Confira a conversão nas configurações do servidor.") }
    end if
    for each track in asList(source.mediaStreams)
        if toText(track.type) = "Subtitle" and toText(track.deliveryMethod) = "External" and toText(track.deliveryUrl) <> "" then
            link = toText(track.deliveryUrl)
            if Left(link, 1) = "/" then link = account.url + link
            if CreateObject("roRegex", "[?&]api_?key=", "i").IsMatch(link) = false then
                if Instr(1, link, "?") = 0 then link = link + "?" else link = link + "&"
                link = link + keyName + account.token.EncodeUriComponent()
            end if
            if hasPrefix(link, account.url + "/") then opened.subtitles.push({ url: link, lang: toText(track.language), source: serverName(account.kind) })
        end if
    end for
    opened.append(serverPoint(account, target.item))
    return opened
end function

' Onde a pessoa parou em outro aparelho: { start, startAt }, em segundos.
function serverPoint(account as object, item as string) as object
    reply = askJellyfin("GET", account, "/Items?userId=" + account.user + "&ids=" + item, invalid, 5000)
    if not isMap(reply.json) or asList(reply.json.items).count() = 0 or not isMap(reply.json.items[0].userData) then return { start: 0, startAt: 0 }
    data = reply.json.items[0].userData
    clock = CreateObject("roDateTime")
    at = 0
    if toText(data.lastPlayedDate) <> "" then
        clock.FromISO8601String(Left(toText(data.lastPlayedDate), 19) + "Z")
        at = clock.AsSeconds()
    end if
    return { start: tickSeconds(data.playbackPositionTicks), startAt: at }
end function

' stage: start, progress ou stop. O servidor marca como visto e guarda o ponto.
sub reportServer(params as object)
    account = serverAccount(toText(params.playing.kind))
    if account = invalid then return
    if account.kind = "plex" then
        reportPlex(account, params)
        return
    end if
    paths = { start: "/Sessions/Playing", progress: "/Sessions/Playing/Progress", stop: "/Sessions/Playing/Stopped" }
    playing = params.playing
    body = {
        "ItemId": playing.item, "MediaSourceId": playing.source, "PlaySessionId": playing.session, "PlayMethod": playing.method
        "PositionTicks": params.position * 10000000&, "IsPaused": params.paused = true, "CanSeek": true
    }
    reply = askJellyfin("POST", account, paths[params.stage], body, 8000)
    print "[servidor] "; params.stage; " http="; reply.code
end sub
