' Servidor Plex da própria pessoa: entrada por código em plex.tv/link, catálogos, fontes, reprodução e ponto do vídeo.
' https://developer.plex.tv/pms

function plexHeaders(token as string) as object
    headers = {
        "X-Plex-Product": "Varanda", "X-Plex-Version": CreateObject("roAppInfo").GetVersion(), "X-Plex-Client-Identifier": clientId()
        "X-Plex-Platform": "Roku", "X-Plex-Device": "Roku", "X-Plex-Device-Name": "Roku"
    }
    if token <> "" then headers["X-Plex-Token"] = token
    return headers
end function

function askPlex(account as object, path as string, timeoutMs = 10000 as integer) as object
    return sendRequest("GET", account.url + path, "", "", "", timeoutMs, plexHeaders(account.token))
end function

' As respostas vêm todas dentro de MediaContainer.
function plexItems(json as dynamic) as dynamic
    if not isMap(json) or not isMap(json.mediaContainer) then return invalid
    return asList(json.mediaContainer.metadata)
end function

' ---- Entrar ----

function startPlex() as object
    reply = sendRequest("POST", "https://plex.tv/api/v2/pins?strong=false", "", "", "", 15000, plexHeaders(""))
    if not isMap(reply.json) or toText(reply.json.code) = "" then return { state: "offline" }
    return { state: "ok", service: "plex", id: toText(reply.json.id), code: toText(reply.json.code), page: "https://plex.tv/link", link: "https://plex.tv/link", interval: 5, life: 840 }
end function

function pollPlex(entry as object) as string
    reply = sendRequest("GET", "https://plex.tv/api/v2/pins/" + entry.id, "", "", "", 15000, plexHeaders(""))
    if reply.code = 0 or reply.code >= 500 then return "pending"
    if not isMap(reply.json) or reply.code = 404 then return "expired"
    token = toText(reply.json.authToken)
    if token = "" then return "pending"
    return findPlex(token)
end function

' Escolhe o servidor da conta que responde daqui: primeiro os da própria pessoa e os endereços da rede de casa.
function findPlex(owner as string) as string
    reply = sendRequest("GET", "https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=1", "", "", "", 15000, plexHeaders(owner))
    if reply.code = 401 or reply.code = 403 then return "denied"
    if not isArray(reply.json) then return "offline"
    for each place in plexPlaces(reply.json)
        account = { url: trimSlash(place.uri), token: place.token, user: "plex", name: "", server: place.name, owner: owner }
        check = askPlex(account, "/library/sections", 4000)
        if goodCode(check.code) then
            if not storeWrite("plex", account) then return "full"
            return "approved"
        end if
    end for
    return "offline"
end function

function plexPlaces(list as object) as object
    places = []
    for each device in list
        if isMap(device) and Instr(1, toText(device.provides), "server") > 0 then
            for each link in asList(device.connections)
                if isMap(link) and hasPrefix(toText(link.uri), "http") then
                    order = 0
                    if not isTrue(device.owned) then order = 4
                    if not isTrue(link.local) then order = order + 1
                    if isTrue(link.relay) then order = order + 1
                    places.push({ order: order, uri: toText(link.uri), token: toText(device.accessToken), name: plainText(toText(device.name, "Plex")) })
                end if
            end for
        end if
    end for
    places.SortBy("order")
    return firstOf(places, 8)
end function

' O endereço do servidor pode mudar: sem resposta, procura de novo na conta.
function plexState(account as object) as string
    reply = askPlex(account, "/library/sections", 6000)
    if goodCode(reply.code) then return "active"
    if reply.code = 401 or reply.code = 403 then return "denied"
    if findPlex(toText(account.owner)) = "approved" then return "active"
    return "offline"
end function

' ---- Catálogos ----

function plexType(kind as string) as string
    if kind = "movie" then return "1"
    return "2"
end function

function plexJob(account as object, path as string) as object
    return { url: account.url + path, headers: plexHeaders(account.token), timeout: 8000 }
end function

function plexCatalog(account as object, kind as string, id as string, extra as string) as object
    path = "/library/all?includeGuids=1&type=" + plexType(kind)
    if id = "recentes" then path = path + "&sort=addedAt:desc" else path = path + "&sort=titleSort"
    start = "0"
    for each part in extra.Split("&")
        if hasPrefix(part, "search=") then path = path + "&title=" + Mid(part, 8)
        if hasPrefix(part, "skip=") then start = Mid(part, 6)
    end for
    return plexJob(account, path + "&X-Plex-Container-Start=" + start + "&X-Plex-Container-Size=50")
end function

function plexImdb(item as object) as string
    for each guid in asList(item.guid)
        if isMap(guid) and CreateObject("roRegex", "^imdb://tt\d+$", "").IsMatch(toText(guid.id)) then return Mid(toText(guid.id), 8)
    end for
    return ""
end function

function plexPicture(account as object, path as dynamic, width as integer, height as integer) as string
    if toText(path) = "" then return ""
    return account.url + "/photo/:/transcode?width=" + width.toStr() + "&height=" + height.toStr() + "&minSize=1&url=" + toText(path).EncodeUriComponent() + "&X-Plex-Token=" + account.token.EncodeUriComponent()
end function

function plexTitle(item as object, account as object) as object
    id = plexImdb(item)
    if id = "" then id = "px:" + toText(item.ratingKey)
    kind = "movie"
    if toText(item.type) = "show" then kind = "series"
    meta = {
        id: id, type: kind, name: toText(item.title), description: toText(item.summary), year: toText(item.year), genres: [], cast: [], logo: ""
        poster: plexPicture(account, item.thumb, 400, 600), background: plexPicture(account, item.art, 1280, 720)
    }
    for each genre in asList(item.genre)
        if isMap(genre) then meta.genres.push(genreName(toText(genre.tag)))
    end for
    for each person in asList(item.role)
        if isMap(person) then meta.cast.push(toText(person.tag))
    end for
    if item.audienceRating <> invalid and not isText(item.audienceRating) then meta.imdbRating = oneDecimal(item.audienceRating)
    if toInt(item.duration) > 0 then meta.runtime = formatClock(toInt(item.duration) \ 1000)
    return meta
end function

function plexMeta(account as object, id as string) as dynamic
    key = Mid(id, 4).EncodeUriComponent()
    items = plexItems(askPlex(account, "/library/metadata/" + key + "?includeGuids=1").json)
    if items = invalid or items.count() = 0 then return invalid
    meta = plexTitle(items[0], account)
    meta.id = id
    if meta.type = "series" then
        items = plexItems(askPlex(account, "/library/metadata/" + key + "/allLeaves").json)
        if items = invalid then return invalid
        meta.videos = []
        for each item in items
            if toInt(item.index) > 0 then meta.videos.push({ id: "px:" + toText(item.ratingKey), season: toInt(item.parentIndex), episode: toInt(item.index), name: toText(item.title), overview: toText(item.summary), released: toText(item.originallyAvailableAt), thumbnail: plexPicture(account, item.thumb, 600, 338) })
        end for
    end if
    return { meta: meta }
end function

' ---- Fontes ----

function plexIndexJob(account as object, wanted as object) as object
    return plexJob(account, "/library/all?includeGuids=1&type=" + plexType(wanted.kind) + "&X-Plex-Container-Start=0&X-Plex-Container-Size=10000")
end function

function plexIndex(json as object) as object
    index = {}
    for each item in asList(plexItems(json))
        if plexImdb(item) <> "" then index[plexImdb(item)] = toText(item.ratingKey)
    end for
    return index
end function

function plexItemJob(account as object, wanted as object) as object
    path = "/library/metadata/" + wanted.id.EncodeUriComponent()
    if wanted.episode > 0 then path = path + "/allLeaves"
    return plexJob(account, path)
end function

function plexStreams(json as object, wanted as object) as object
    streams = []
    for each item in asList(plexItems(json))
        if wanted.episode <= 0 or (toInt(item.index) = wanted.episode and toInt(item.parentIndex) = wanted.season) then
            files = asList(item.media)
            for i = 0 to files.count() - 1
                if isMap(files[i]) and asList(files[i].part).count() > 0 then streams.push(plexStream(toText(item.ratingKey), files[i], i))
            end for
        end if
    end for
    return streams
end function

function plexStream(item as string, file as object, at as integer) as object
    quality = widthQuality(toInt(file.width))
    facts = [joinText([UCase(toText(file.videoCodec)), UCase(toText(file.audioCodec)), toText(file.audioChannels)], " ")]
    size = sizeText(file.part[0].size)
    if size <> "" then facts.push(size)
    name = toText(file.part[0].file).Replace("\", "/").Split("/").pop()
    stream = serverStream("plex", item, at.toStr())
    stream.append({ name: plainText(toText(name, "Plex")), detail: joinText(facts, "     "), quality: quality })
    return stream
end function

' ---- Reprodução ----

' O que esta Roku toca sem ajuda; o resto o servidor converte para H.264 e AAC.
function plexPlaysAlone(file as object) as boolean
    if not CreateObject("roRegex", "^(mp4|mov|m4v|mkv)$", "i").IsMatch(toText(file.container)) then return false
    device = CreateObject("roDeviceInfo")
    video = LCase(toText(file.videoCodec))
    if video <> "h264" and (Instr(1, " hevc vp9 av1 ", " " + video + " ") = 0 or device.CanDecodeVideo({ Codec: video }).result <> true) then return false
    sound = LCase(toText(file.audioCodec))
    if sound = "" or Instr(1, " aac mp3 flac ", " " + sound + " ") > 0 then return true
    if sound = "dca" then sound = "dts"
    return Instr(1, " ac3 eac3 dts ", " " + sound + " ") > 0 and device.CanDecodeAudio({ Codec: sound }).result = true
end function

function openPlex(account as object, target as object) as object
    reply = askPlex(account, "/library/metadata/" + target.item, 20000)
    if reply.code = 401 or reply.code = 403 then return { problem: refusedText("plex") }
    items = plexItems(reply.json)
    if items = invalid then return { problem: silentText("plex") }
    if items.count() = 0 or asList(items[0].media)[toInt(target.source)] = invalid then return { problem: txt("Este vídeo não está mais no servidor.") }
    file = items[0].media[toInt(target.source)]
    part = file.part[0]
    session = CreateObject("roDeviceInfo").GetRandomUUID()
    opened = { headers: {}, subtitles: [], playing: { kind: "plex", item: target.item, source: toText(target.source), session: session, method: "DirectPlay", duration: toInt(items[0].duration) } }
    secret = "X-Plex-Token=" + account.token.EncodeUriComponent()
    if plexPlaysAlone(file) then
        opened.format = "mp4"
        if LCase(toText(file.container)) = "mkv" then opened.format = "mkv"
        opened.url = account.url + toText(part.key) + "?" + secret
    else
        extra = "add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts&videoCodec=h264&audioCodec=aac)"
        opened.format = "hls"
        opened.url = account.url + "/video/:/transcode/universal/start.m3u8?path=" + ("/library/metadata/" + target.item).EncodeUriComponent() + "&mediaIndex=" + toText(target.source) + "&partIndex=0&protocol=hls&directPlay=0&directStream=1&fastSeek=1&videoResolution=1920x1080&maxVideoBitrate=20000&subtitles=none&session=" + session + "&X-Plex-Session-Identifier=" + session + "&X-Plex-Client-Identifier=" + clientId().EncodeUriComponent() + "&X-Plex-Product=Varanda&X-Plex-Platform=Roku&X-Plex-Client-Profile-Extra=" + extra.EncodeUriComponent() + "&" + secret
        opened.playing.method = "Transcode"
    end if
    for each track in asList(part.stream)
        ' Só as legendas em arquivo separado têm endereço.
        if isMap(track) and toInt(track.streamType) = 3 and toText(track.key) <> "" then opened.subtitles.push({ url: account.url + toText(track.key) + "?" + secret, lang: toText(track.languageCode), source: "Plex" })
    end for
    opened.start = toInt(items[0].viewOffset) \ 1000
    opened.startAt = toInt(items[0].lastViewedAt)
    return opened
end function

sub reportPlex(account as object, params as object)
    states = { start: "playing", progress: "playing", stop: "stopped" }
    state = states[params.stage]
    if params.paused = true and state = "playing" then state = "paused"
    playing = params.playing
    headers = plexHeaders(account.token)
    headers["X-Plex-Session-Identifier"] = playing.session
    path = "/:/timeline?ratingKey=" + playing.item + "&key=" + ("/library/metadata/" + playing.item).EncodeUriComponent() + "&state=" + state + "&time=" + (params.position * 1000).toStr() + "&duration=" + toInt(playing.duration).toStr()
    reply = sendRequest("GET", account.url + path, "", "", "", 8000, headers)
    print "[plex] "; params.stage; " http="; reply.code
    if params.stage = "stop" and playing.method = "Transcode" then askPlex(account, "/video/:/transcode/universal/stop?session=" + playing.session, 5000)
end sub

function plexTrailer(account as object, item as string) as object
    items = plexItems(askPlex(account, "/library/metadata/" + item + "?includeExtras=1").json)
    if items = invalid or items.count() = 0 or not isMap(items[0].extras) then return { url: "", format: "" }
    for each extra in asList(items[0].extras.metadata)
        if isMap(extra) and toText(extra.subtype) = "trailer" and asList(extra.media).count() > 0 then
            key = toText(extra.media[0].part[0].key)
            joint = "?"
            if Instr(1, key, "?") > 0 then joint = "&"
            return { url: account.url + key + joint + "X-Plex-Token=" + account.token.EncodeUriComponent(), format: "mp4" }
        end if
    end for
    return { url: "", format: "" }
end function
