' Servidor Jellyfin da própria pessoa: catálogos, detalhes, fontes, reprodução e ponto do vídeo.

function jellyfinHeader(token as string) as string
    text = "MediaBrowser Client=" + quoted("Varanda") + ", Device=" + quoted("Roku") + ", DeviceId=" + quoted(clientId()) + ", Version=" + quoted(CreateObject("roAppInfo").GetVersion())
    if token <> "" then text = text + ", Token=" + quoted(token)
    return text
end function

function quoted(text as string) as string
    return Chr(34) + text + Chr(34)
end function

function askJellyfin(method as string, account as object, path as string, body = invalid as dynamic, timeoutMs = 10000 as integer) as object
    text = ""
    if body <> invalid then text = FormatJson(body)
    return sendRequest(method, account.url + path, jellyfinHeader(toText(account.token)), text, "application/json", timeoutMs)
end function

function goodCode(code as integer) as boolean
    return code >= 200 and code < 300
end function

' ---- Entrar ----

' Confere o endereço e pede um código do Quick Connect. quick false: o servidor só aceita usuário e senha.
function startJellyfin(raw as string) as object
    url = jellyfinAddress(raw)
    if url = "" then return { state: "address" }
    server = { url: url }
    info = askJellyfin("GET", server, "/System/Info/Public")
    if not isMap(info.json) or toText(info.json.version) = "" then return { state: "offline" }
    entry = { state: "ok", service: "jellyfin", url: url, server: plainText(toText(info.json.serverName, "Jellyfin")), quick: false }
    reply = askJellyfin("POST", server, "/QuickConnect/Initiate")
    if isMap(reply.json) and toText(reply.json.secret) <> "" and toText(reply.json.code) <> "" then
        entry.append({ quick: true, secret: reply.json.secret, code: toText(reply.json.code), page: url, link: url + "/web/#/quickconnect", interval: 5, life: 600 })
    end if
    return entry
end function

function pollJellyfin(entry as object) as string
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
    if not storeWrite("jellyfin", account) then return "full"
    return "approved"
end function

function jellyfinState(account as dynamic) as string
    if account = invalid then return "denied"
    reply = askJellyfin("GET", account, "/Users/Me")
    if goodCode(reply.code) then return "active"
    if reply.code = 401 or reply.code = 403 then return "denied"
    return "offline"
end function

sub leaveJellyfin()
    account = jellyfinAccount()
    storeDelete("jellyfin")
    if account <> invalid then askJellyfin("POST", account, "/Sessions/Logout", invalid, 5000)
end sub

' ---- Catálogos ----

function jellyfinManifest(account as object) as object
    catalogs = []
    for each kind in ["movie", "series"]
        catalogs.push(jellyfinCatalog("recentes", kind, txt("Novidades do Jellyfin"), false))
        catalogs.push(jellyfinCatalog("tudo", kind, txt("Tudo do Jellyfin"), true))
    end for
    return {
        url: jellyfinBase(), id: "jellyfin", name: "Jellyfin", description: toText(account.server), types: ["movie", "series"], idPrefixes: ["tt", "jf:"]
        resources: ["catalog", "stream", { name: "meta", idPrefixes: ["jf:"] }], catalogs: catalogs
    }
end function

' O catálogo completo fica em Explorar e na busca; o de novidades vira fileira.
function jellyfinCatalog(id as string, kind as string, name as string, whole as boolean) as object
    return { id: id, type: kind, name: name, canSearch: whole, canSkip: true, needsExtra: false, needsOther: false, hidden: whole, genres: [], needsGenre: false, needsOtherThanGenre: false }
end function

' O pedido de um catálogo: { url } nos addons e { url, headers, timeout } no Jellyfin.
function catalogRequest(base as string, kind as string, id as string, extra = "" as string) as object
    if base <> jellyfinBase() then return { url: resourceUrl(base, "catalog", kind, id, extra) }
    path = "&recursive=true&collapseBoxSetItems=false&enableTotalRecordCount=false&limit=50&fields=ProviderIds,Overview,Genres&includeItemTypes=" + jellyfinType(kind)
    if id = "recentes" then path = path + "&sortBy=DateCreated&sortOrder=Descending" else path = path + "&sortBy=SortName&sortOrder=Ascending"
    if extra <> "" then path = path + "&" + extra.Replace("search=", "searchTerm=").Replace("skip=", "startIndex=")
    return jellyfinJob("/Items", path)
end function

function jellyfinType(kind as string) as string
    if kind = "movie" then return "Movie"
    return "Series"
end function

function jellyfinJob(path as string, query as string) as object
    account = jellyfinAccount()
    if account = invalid then return { url: "" }
    return { url: account.url + path + "?userId=" + account.user + query, headers: { "Authorization": jellyfinHeader(account.token) }, timeout: 8000 }
end function

' A resposta do Jellyfin no mesmo formato da dos addons.
function catalogJson(json as dynamic) as dynamic
    if not isMap(json) or json.metas <> invalid or not isArray(json.items) then return json
    account = jellyfinAccount()
    if account = invalid then return invalid
    metas = []
    for each item in json.items
        if isMap(item) and toText(item.id) <> "" then metas.push(jellyfinTitle(item, account.url))
    end for
    return { metas: metas }
end function

' Com o código do IMDb, o título é o mesmo dos addons: detalhes em português, outras fontes e progresso na conta.
function jellyfinTitle(item as object, server as string) as object
    id = "jf:" + item.id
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
    picture = server + "/Items/" + item.id + "/Images/"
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
    if base <> jellyfinBase() then return getJson(resourceUrl(base, "meta", kind, id))
    account = jellyfinAccount()
    if account = invalid then return invalid
    item = Mid(id, 4)
    reply = askJellyfin("GET", account, "/Items?userId=" + account.user + "&fields=ProviderIds,Overview,Genres,People&ids=" + item.EncodeUriComponent())
    if not isMap(reply.json) or asList(reply.json.items).count() = 0 then return invalid
    meta = jellyfinTitle(reply.json.items[0], account.url)
    meta.id = id
    if meta.type = "series" then
        reply = askJellyfin("GET", account, "/Shows/" + item.EncodeUriComponent() + "/Episodes?userId=" + account.user + "&fields=Overview")
        if not isMap(reply.json) then return invalid
        meta.videos = jellyfinEpisodes(reply.json, account.url)
    end if
    return { meta: meta }
end function

function jellyfinEpisodes(json as object, server as string) as object
    videos = []
    for each item in asList(json.items)
        if isMap(item) and toInt(item.indexNumber) > 0 then
            thumb = ""
            if isMap(item.imageTags) and toText(item.imageTags.primary) <> "" then thumb = server + "/Items/" + item.id + "/Images/Primary?maxWidth=600&tag=" + item.imageTags.primary
            videos.push({ id: "jf:" + item.id, season: toInt(item.parentIndexNumber), episode: toInt(item.indexNumber), name: toText(item.name), overview: toText(item.overview), released: toText(item.premiereDate), thumbnail: thumb })
        end if
    end for
    return videos
end function

' ---- Fontes ----
' O servidor não procura pelo código do IMDb: o app guarda por 15 minutos um índice { tt…: id }.

function jellyfinSearch(id as string) as dynamic
    if hasPrefix(id, "jf:") then return itemJob({ id: Mid(id, 4), season: 0, episode: 0 })
    parts = id.Split(":")
    wanted = { imdb: parts[0], season: 0, episode: 0 }
    if parts.count() >= 3 then
        wanted.season = toInt(parts[1])
        wanted.episode = toInt(parts[2])
    end if
    saved = cacheRead(indexKey())
    if saved <> invalid then
        if toText(saved.value[wanted.imdb]) = "" then return invalid
        wanted.id = saved.value[wanted.imdb]
        return itemJob(wanted)
    end if
    job = jellyfinJob("/Items", "&recursive=true&collapseBoxSetItems=false&enableImages=false&enableTotalRecordCount=false&enableUserData=false&limit=15000&fields=ProviderIds&includeItemTypes=Movie,Series")
    job.append({ jellyfin: "index", wanted: wanted, name: "Jellyfin" })
    return job
end function

function indexKey() as string
    account = jellyfinAccount()
    if account = invalid then return "jfindex"
    return "jfindex|" + account.url + "|" + account.user
end function

function itemJob(wanted as object) as object
    if wanted.episode > 0 then
        job = jellyfinJob("/Shows/" + wanted.id.EncodeUriComponent() + "/Episodes", "&fields=MediaSources&season=" + wanted.season.toStr())
    else
        job = jellyfinJob("/Items", "&fields=MediaSources&ids=" + wanted.id.EncodeUriComponent())
    end if
    job.append({ jellyfin: "item", wanted: wanted, name: "Jellyfin" })
    return job
end function

sub collectJellyfin(ctx as object, job as object, json as dynamic)
    if not isMap(json) or not isArray(json.items) then
        ctx.top.chunk = { addon: job.name, streams: [], skipped: 0, hidden: 0, torrents: ctx.torrents, failed: true }
        return
    end if
    wanted = job.wanted
    if job.jellyfin = "index" then
        index = jellyfinIndex(json)
        cacheWrite(indexKey(), index, 900)
        if toText(index[wanted.imdb]) = "" then return
        wanted.id = index[wanted.imdb]
        ' getAll continua enquanto a lista de pedidos crescer.
        ctx.jobs.push(itemJob(wanted))
        return
    end if
    streams = jellyfinStreams(json, wanted)
    if streams.count() > 0 then ctx.top.chunk = { addon: job.name, streams: streams, skipped: 0, hidden: 0, torrents: ctx.torrents, failed: false }
end sub

function jellyfinIndex(json as object) as object
    index = {}
    for each item in json.items
        if isMap(item) and isMap(item.providerIds) and toText(item.providerIds.imdb) <> "" then index[toText(item.providerIds.imdb)] = toText(item.id)
    end for
    return index
end function

function jellyfinStreams(json as object, wanted as object) as object
    streams = []
    for each item in json.items
        first = toInt(item.indexNumber)
        last = toInt(item.indexNumberEnd, first)
        if wanted.episode <= 0 or (wanted.episode >= first and wanted.episode <= last and toInt(item.parentIndexNumber) = wanted.season) then
            for each source in asList(item.mediaSources)
                if isMap(source) and toText(source.id) <> "" then streams.push(jellyfinStream(toText(item.id), source))
            end for
        end if
    end for
    return streams
end function

function jellyfinStream(item as string, source as object) as object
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
    return {
        url: "jellyfin://" + item + "/" + source.id, torrent: invalid, name: plainText(toText(source.name, "Jellyfin")), detail: joinText(facts, "     "), filename: "", headers: {}
        addon: "Jellyfin", warning: "", quality: quality, service: "", ready: false, bingeGroup: "jellyfin", videoHash: "", videoSize: "", subtitles: [], jellyfin: { item: item, source: toText(source.id) }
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

function openJellyfin(target as object) as object
    account = jellyfinAccount()
    if account = invalid then return { problem: txt("O Jellyfin não está mais conectado a esta TV.") }
    body = { "UserId": account.user, "MediaSourceId": target.source, "DeviceProfile": jellyfinProfile() }
    reply = askJellyfin("POST", account, "/Items/" + target.item + "/PlaybackInfo?userId=" + account.user, body, 20000)
    if reply.code = 401 or reply.code = 403 then return { problem: txt("O Jellyfin recusou o acesso. Conecte de novo em Ajustes, Serviços.") }
    if not isMap(reply.json) then return { problem: txt("O servidor Jellyfin não respondeu.") }
    source = invalid
    for each entry in asList(reply.json.mediaSources)
        if isMap(entry) and (source = invalid or toText(entry.id) = target.source) then source = entry
    end for
    if source = invalid then return { problem: txt("O Jellyfin não liberou este vídeo para o seu usuário.") }
    opened = { headers: {}, subtitles: [], playing: { item: target.item, source: toText(source.id), session: toText(reply.json.playSessionId), method: "DirectPlay" } }
    if isTrue(source.supportsDirectPlay) then
        ' A chave vai no endereço, e não em um cabeçalho: a Roku repetiria o cabeçalho a quem hospeda as legendas.
        opened.format = "mp4"
        if CreateObject("roRegex", "mkv|webm|matroska", "i").IsMatch(toText(source.container)) then opened.format = "mkv"
        opened.url = account.url + "/Videos/" + target.item + "/stream?static=true&mediaSourceId=" + toText(source.id).EncodeUriComponent() + "&ApiKey=" + account.token.EncodeUriComponent()
    else if toText(source.transcodingUrl) <> "" then
        opened.format = "hls"
        opened.url = account.url + source.transcodingUrl
        opened.playing.method = "Transcode"
    else
        return { problem: txt("O Jellyfin não consegue converter este vídeo para a Roku. Confira a conversão nas configurações do servidor.") }
    end if
    for each track in asList(source.mediaStreams)
        if toText(track.type) = "Subtitle" and toText(track.deliveryMethod) = "External" and toText(track.deliveryUrl) <> "" then
            link = toText(track.deliveryUrl)
            if Left(link, 1) = "/" then link = account.url + link
            if CreateObject("roRegex", "[?&]api_?key=", "i").IsMatch(link) = false then
                if Instr(1, link, "?") = 0 then link = link + "?" else link = link + "&"
                link = link + "ApiKey=" + account.token.EncodeUriComponent()
            end if
            if hasPrefix(link, account.url + "/") then opened.subtitles.push({ url: link, lang: toText(track.language), source: "Jellyfin" })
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
sub reportJellyfin(params as object)
    account = jellyfinAccount()
    if account = invalid then return
    paths = { start: "/Sessions/Playing", progress: "/Sessions/Playing/Progress", stop: "/Sessions/Playing/Stopped" }
    playing = params.playing
    body = {
        "ItemId": playing.item, "MediaSourceId": playing.source, "PlaySessionId": playing.session, "PlayMethod": playing.method
        "PositionTicks": params.position * 10000000&, "IsPaused": params.paused = true, "CanSeek": true
    }
    reply = askJellyfin("POST", account, paths[params.stage], body, 8000)
    print "[jellyfin] "; params.stage; " http="; reply.code
end sub
