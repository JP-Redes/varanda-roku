' Serviços pagos que baixam o torrent nos servidores deles e devolvem um link direto (debrid).

function debridServices() as object
    return ["realdebrid", "torbox", "premiumize"]
end function

function debridName(service as string) as string
    names = { realdebrid: "Real-Debrid", torbox: "TorBox", premiumize: "Premiumize" }
    return toText(names[service])
end function

' A conta conectada: { service, token } e, no Real-Debrid, { refresh, id, secret, until }. invalid sem conta.
function debridAccount() as dynamic
    account = storeRead("debrid", invalid)
    if not isMap(account) or toText(account.token) = "" or debridName(toText(account.service)) = "" then return invalid
    return account
end function

function baseName(path as string) as string
    parts = path.Split("/")
    return LCase(parts[parts.count() - 1].Trim())
end function

function isVideoName(name as string) as boolean
    if CreateObject("roRegex", "(^|[^a-z])sample([^a-z]|$)", "i").IsMatch(name) then return false
    return CreateObject("roRegex", "\.(mkv|mp4|m4v|mov|avi|ts|webm|wmv|mpe?g|m2ts)$", "i").IsMatch(name)
end function

' S01E02 ou 1x02 no nome do arquivo; zeros quando não há.
function episodeInName(name as string) as object
    found = CreateObject("roRegex", "(?:^|[^a-z0-9])s(\d{1,2})[ ._-]*e(\d{1,3})(?:[^0-9]|$)", "i").Match(name)
    if found.count() < 3 then found = CreateObject("roRegex", "(?:^|[^a-z0-9])(\d{1,2})x(\d{2,3})(?:[^0-9]|$)", "i").Match(name)
    if found.count() < 3 then return { season: 0, episode: 0 }
    return { season: found[1].toInt(), episode: found[2].toInt() }
end function

' ---- Arquivos guardados no serviço ----

function savedId(service as string, item as string) as string
    return "cloud:" + service + ":" + item
end function

' O que o player recebe para tocar um arquivo guardado. Em uma série, os outros episódios do item entram na fila.
function savedParams(service as string, item as object, at as integer) as object
    queue = []
    id = savedId(service, item.id)
    chosen = item.files[at]
    video = invalid
    for each file in item.files
        entry = { id: id + ":" + file.id, season: file.season, episode: file.episode, title: file.name, thumbnail: "", released: "" }
        if file.id = chosen.id then video = entry
        if file.id = chosen.id or (file.episode > 0 and chosen.episode > 0) then queue.push(entry)
    end for
    file = chosen
    stream = {
        url: "", torrent: invalid, name: debridName(service), detail: "", filename: file.name, headers: {}, addon: debridName(service), warning: "", quality: ""
        service: "", ready: false, bingeGroup: "", videoHash: "", videoSize: "", subtitles: [], saved: { service: service, item: item.id, file: file.id, name: file.name }
    }
    meta = { id: id, type: "movie", name: plainText(item.name), poster: "", logo: "", background: "", description: "" }
    return { meta: meta, video: video, queue: queue, stream: stream, subtitles: [], saved: { service: service, item: item } }
end function

' files: [{ id, name, size }]. wanted: { filename, season, episode }.
' Sem certeza do episódio devolve invalid: tocar outro episódio seria pior que avisar.
function pickFile(files as object, wanted as object) as dynamic
    name = baseName(toText(wanted.filename))
    videos = []
    for each file in files
        if name <> "" and baseName(file.name) = name then return file
        if isVideoName(file.name) then videos.push(file)
    end for
    if videos.count() = 0 then return invalid
    if videos.count() > 1 and toInt(wanted.episode) > 0 then
        season = toInt(wanted.season).toStr()
        episode = toInt(wanted.episode).toStr()
        found = onlyMatch(videos, "(^|[^a-z0-9])(s0*" + season + "[ ._-]*e0*" + episode + "|" + season + "x0*" + episode + ")([^0-9]|$)")
        ' Animes costumam trazer só o número do episódio.
        if found = invalid then found = onlyMatch(videos, "(^|[^a-z0-9.])0*" + episode + "([^a-z0-9.]|\.[a-z]|v\d|$)")
        return found
    end if
    best = videos[0]
    for each file in videos
        if file.size > best.size then best = file
    end for
    return best
end function

function onlyMatch(files as object, pattern as string) as dynamic
    found = invalid
    rule = CreateObject("roRegex", pattern, "i")
    for each file in files
        if rule.IsMatch(baseName(file.name)) then
            if found <> invalid then return invalid
            found = file
        end if
    end for
    return found
end function

function magnetOf(torrent as object) as string
    link = "magnet:?xt=urn:btih:" + torrent.hash
    for each tracker in torrent.trackers
        link = link + "&tr=" + tracker.EncodeUriComponent()
    end for
    return link
end function

' ---- Servidor da pessoa: Jellyfin, Emby ou Plex ----
' Entra no app como um addon a mais, com um endereço interno: "jellyfin:", "emby:" ou "plex:".

function serverKinds() as object
    return ["jellyfin", "emby", "plex"]
end function

function serverName(kind as string) as string
    names = { jellyfin: "Jellyfin", emby: "Emby", plex: "Plex" }
    return toText(names[kind])
end function

' O começo do código dos títulos que só existem no servidor. Sempre três letras.
function serverMark(kind as string) as string
    marks = { jellyfin: "jf:", emby: "eb:", plex: "px:" }
    return toText(marks[kind])
end function

' { kind, url, token, user, name, server }; invalid sem conta.
function serverAccount(kind as string) as dynamic
    account = storeRead(kind, invalid)
    if not isMap(account) or toText(account.url) = "" or toText(account.token) = "" or toText(account.user) = "" then return invalid
    account.kind = kind
    return account
end function

function serverAccounts() as object
    list = []
    for each kind in serverKinds()
        if serverAccount(kind) <> invalid then list.push(serverAccount(kind))
    end for
    return list
end function

' A conta por trás de um endereço interno.
function serverOf(base as string) as dynamic
    if not isPersonal(base) then return invalid
    return serverAccount(Left(base, Len(base) - 1))
end function

' Aceita "192.168.0.10", "servidor.local:8096" ou o endereço completo. "" se não servir.
function serverAddress(raw as string) as string
    text = trimSlash(splitQuery(raw.Trim()).path.Split("#")[0])
    if text = "" then return ""
    if Instr(1, text, "://") = 0 then
        local = isLocalUrl("http://" + text)
        if local then text = "http://" + text else text = "https://" + text
        if local and not CreateObject("roRegex", "://[^/]+:\d+(/|$)", "").IsMatch(text) then text = CreateObject("roRegex", "^(http://[^/]+)", "").Replace(text, "\1:8096")
    end if
    if not CreateObject("roRegex", "^https?://[^/\s@]+(/[^\s]*)?$", "i").IsMatch(text) then return ""
    ' Quem copia do navegador traz junto a página aberta.
    return trimSlash(CreateObject("roRegex", "/web(/.*)?$", "i").Replace(text, ""))
end function

' ---- TV ao vivo ----

' Endereços das listas M3U e dos painéis Xtream. Podem trazer usuário e senha: a tela mostra só o servidor.
function iptvLists() as object
    return asList(storeRead("iptv", []))
end function

' Painel Xtream de um endereço get.php: { base, user, pass }; invalid se for uma lista comum.
function xtreamOf(url as string) as dynamic
    found = CreateObject("roRegex", "^(https?://[^/\s]+)/get\.php\?", "i").Match(url)
    if found.count() < 2 then return invalid
    form = formFields(Mid(splitQuery(url).query, 2))
    user = toText(form.username)
    pass = toText(form.password)
    if user = "" or pass = "" then return invalid
    return { base: found[1], user: user, pass: pass }
end function

function panelUrl(panel as object, action as string, extra = "" as string) as string
    return panel.base + "/player_api.php?username=" + panel.user.EncodeUriComponent() + "&password=" + panel.pass.EncodeUriComponent() + "&action=" + action + extra
end function

' O painel e o número do canal, a partir do endereço dele; invalid se o canal não vem de um painel.
function panelOf(url as string) as dynamic
    found = CreateObject("roRegex", "^(https?://[^/]+)/live/([^/]+)/([^/]+)/(\d+)\.m3u8$", "i").Match(liveUrl(url))
    if found.count() < 5 then return invalid
    return { base: found[1], user: found[2].DecodeUriComponent(), pass: found[3].DecodeUriComponent(), stream: found[4] }
end function

' Uma lista M3U, ou "servidor usuário senha" de um painel Xtream.
function addIptv(raw as string) as string
    url = raw.Trim()
    parts = CreateObject("roRegex", "\s+", "").Split(url)
    if parts.count() = 3 then
        base = trimSlash(parts[0])
        if Instr(1, base, "://") = 0 then base = "http://" + base
        url = CreateObject("roRegex", "/(player_api|get|xmltv)\.php.*$", "i").Replace(base, "") + "/get.php?username=" + parts[1].EncodeUriComponent() + "&password=" + parts[2].EncodeUriComponent() + "&type=m3u_plus&output=m3u8"
    end if
    if Instr(1, url, "://") = 0 and url <> "" then url = "http://" + url
    if not CreateObject("roRegex", "^https?://[^/\s]+/\S+$", "i").IsMatch(url) then return "invalid"
    list = withoutUrl(iptvLists(), url)
    if list.count() >= 5 then return "many"
    list.push(url)
    if not storeWrite("iptv", list) then return "full"
    return "ok"
end function

' As três caixas do provedor no formato que addIptv lê; vazio se faltar alguma.
function loginText(server as string, user as string, password as string) as string
    if server.Trim() = "" or user.Trim() = "" or password.Trim() = "" then return ""
    return server.Trim() + " " + user.Trim() + " " + password.Trim()
end function

' O que o guia precisa saber de um canal.
function guideChannel(channel as object) as object
    return { url: channel.url, name: toText(channel.given, channel.name), guide: toText(channel.guide), addon: channel.addon }
end function

' O endereço de uma lista pode trazer usuário e senha: o nome mostra só o servidor.
function listName(url as string) as string
    if xtreamOf(url) <> invalid then return txt("Provedor ") + hostOf(url)
    return txt("Lista de ") + hostOf(url)
end function

' Junta uma fonte de canais às outras. Duas com o mesmo nome ganham um número.
sub addSource(result as object, name as string, icon as string, list as object, failed as boolean)
    title = name
    copy = 1
    again = true
    while again
        again = false
        for each source in result.sources
            if source.name = title then again = true
        end for
        if again then
            copy = copy + 1
            title = name + " " + copy.toStr()
        end if
    end while
    at = result.sources.count()
    for each channel in list
        channel.source = at
    end for
    result.sources.push({ name: title, icon: icon, count: list.count(), failed: failed })
    result.list.append(list)
end sub

function channelKey(channel as object) as string
    return toText(channel.given, channel.name) + "|" + channel.group
end function

' Devolve true quando o canal passa a ser favorito.
function toggleFavorite(channel as object) as boolean
    key = channelKey(channel)
    kept = []
    for each entry in asList(storeRead("iptvFavorites", []))
        if entry <> key then kept.push(entry)
    end for
    added = kept.count() = asList(storeRead("iptvFavorites", [])).count()
    if added then kept.push(key)
    while kept.count() > 60
        kept.shift()
    end while
    storeWrite("iptvFavorites", kept)
    return added
end function

' Painéis de IPTV entregam por padrão um formato que a Roku não toca; o mesmo canal existe em HLS.
function liveUrl(url as string) as string
    found = CreateObject("roRegex", "^(https?://[^/]+)/(live/)?([^/?]+)/([^/?]+)/(\d+)(\.ts)?$", "i").Match(url)
    if found.count() < 6 then return url
    return found[1] + "/live/" + found[3] + "/" + found[4] + "/" + found[5] + ".m3u8"
end function

' As listas públicas trazem os grupos em inglês.
function groupLabel(name as string) as string
    names = { auto: "Carros", business: "Negócios", classic: "Clássicos", cooking: "Culinária", culture: "Cultura", education: "Educação", entertainment: "Variedades", general: "Geral", legislative: "Legislativo", lifestyle: "Estilo de vida", movies: "Filmes", music: "Música", outdoor: "Ar livre", relax: "Relaxar", religious: "Religioso", science: "Ciência", series: "Séries", shop: "Compras", sports: "Esportes", travel: "Viagem", undefined: "Outros", weather: "Tempo" }
    if names[LCase(name)] <> invalid then return txt(names[LCase(name)])
    return genreName(name)
end function

' "21:00 às 22:00  Jornal     Depois: Novela". Vazio sem programa no ar.
function programLine(list as dynamic, now as integer) as string
    list = asList(list)
    for i = 0 to list.count() - 1
        if list[i].start <= now and list[i].stop > now then
            text = clockOf(list[i].start) + txt(" às ") + clockOf(list[i].stop) + "  " + list[i].title
            ' Alguns guias repetem o mesmo programa.
            for j = i + 1 to list.count() - 1
                if list[j].start >= list[i].stop then return text + txt("     Depois: ") + list[j].title
            end for
            return text
        end if
    end for
    return ""
end function

' O que o player precisa para abrir o canal "at" da lista.
function liveParams(channels as object, at as integer) as object
    channel = channels[at]
    url = liveUrl(channel.url)
    format = "hls"
    path = LCase(splitQuery(url).path)
    if Right(path, 4) = ".mpd" then format = "dash"
    if Right(path, 4) = ".mp4" then format = "mp4"
    if Right(path, 4) = ".mkv" then format = "mkv"
    headers = {}
    if toText(channel.agent) <> "" then headers["User-Agent"] = channel.agent
    if toText(channel.referer) <> "" then headers["Referer"] = channel.referer
    stream = {
        url: url, torrent: invalid, name: channel.name, detail: "", filename: "", headers: safeHeaders(headers), addon: txt("TV ao vivo"), warning: "", quality: ""
        service: "", ready: false, bingeGroup: "", videoHash: "", videoSize: "", subtitles: [], format: format
    }
    ' O addon diz o endereço do vídeo na hora de abrir.
    if isMap(channel.addon) then
        stream.url = ""
        stream.channel = channel.addon
    end if
    meta = { id: "live:" + channelKey(channel), type: "tv", name: channel.name, poster: "", logo: channel.logo, background: "", description: "" }
    return { live: true, meta: meta, video: { id: meta.id, season: 0, episode: 0, title: groupLabel(channel.group) }, queue: [], channels: channels, at: at, stream: stream, subtitles: [] }
end function

' ---- Simkl e Trakt ----
' Uma conta por perfil, para o que uma pessoa vê não entrar no histórico de outra.

function historySites() as object
    return ["simkl", "trakt"]
end function

function historyName(site as string) as string
    names = { simkl: "Simkl", trakt: "Trakt" }
    return toText(names[site])
end function

' As chaves que a pessoa criou no site: { id, secret }. Valem para todos os perfis desta TV. invalid sem elas.
function appKeys(site as string) as dynamic
    all = storeRead("appKeys", {})
    if not isMap(all) or not isMap(all[site]) then return invalid
    return all[site]
end function

' Trocar ou apagar as chaves encerra as contas que entraram com elas.
function saveAppKeys(site as string, keys as dynamic) as boolean
    all = storeRead("appKeys", {})
    if not isMap(all) then all = {}
    all.Delete(site)
    if keys <> invalid then all[site] = keys
    storeDelete(site)
    storeDelete(site + "Queue")
    return storeWrite("appKeys", all)
end function

' O texto enviado traz o Client ID. Um aplicativo antigo do Trakt tem também o Client Secret, depois dele.
function readAppKeys(site as string, text as string) as dynamic
    found = []
    ' As duas chaves têm 64 letras e números: coladas sem espaço, ainda dá para separar.
    plain = CreateObject("roRegex", "[^0-9a-zA-Z_-]+", "").ReplaceAll(text, " ").Trim()
    if CreateObject("roRegex", "^[0-9a-f]{128}$", "i").IsMatch(plain) then plain = Left(plain, 64) + " " + Mid(plain, 65)
    for each part in plain.Split(" ")
        if Len(part) >= 32 and Len(part) <= 128 then found.push(part)
    end for
    if found.count() = 0 then return invalid
    if site = "trakt" and found.count() > 1 then return { id: found[0], secret: found[1] }
    return { id: found[0], secret: "" }
end function

function historyAccounts(site as string) as object
    all = storeRead(site, {})
    if not isMap(all) then return {}
    return all
end function

function historyAccount(site as string, slot = "" as string) as dynamic
    if slot = "" then slot = ownSlot()
    account = historyAccounts(site)[slot]
    if not isMap(account) or toText(account.token) = "" or appKeys(site) = invalid then return invalid
    return account
end function

function historyQueue(site as string) as object
    return asList(storeRead(site + "Queue", []))
end function

function saveHistory(site as string, account as dynamic, slot = "" as string) as boolean
    if slot = "" then slot = ownSlot()
    all = historyAccounts(site)
    all.Delete(slot)
    if account <> invalid then
        all[slot] = account
    else
        kept = []
        for each entry in historyQueue(site)
            if entry.slot <> slot then kept.push(entry)
        end for
        storeWrite(site + "Queue", kept)
    end if
    return storeWrite(site, all)
end function

' O que os sites entendem: IMDb nos dois; Kitsu e MyAnimeList só no Simkl. invalid quando não há como identificar.
function historyEntry(site as string, meta as object, video as object, at as integer) as dynamic
    who = titleCode(site, meta)
    if who = invalid then return invalid
    entry = { type: meta.type, season: toInt(video.season), episode: toInt(video.episode), at: at, site: who.site, id: who.id }
    if meta.type <> "movie" and entry.episode <= 0 then return invalid
    return entry
end function

' { site, id }: o código do título em um catálogo que o site conhece; invalid sem ele.
function titleCode(site as string, meta as object) as dynamic
    id = toText(meta.id)
    if CreateObject("roRegex", "^tt\d+$", "").IsMatch(id) then return { site: "imdb", id: id }
    parts = id.Split(":")
    if site <> "simkl" or parts.count() < 2 or (parts[0] <> "kitsu" and parts[0] <> "mal") or toInt(parts[1]) <= 0 then return invalid
    return { site: parts[0], id: parts[1] }
end function

' Os sites conectados neste perfil que aceitam uma nota para o título.
function scoreSites(meta as object) as object
    list = []
    for each site in historySites()
        if historyAccount(site) <> invalid and titleCode(site, meta) <> invalid and (meta.type = "movie" or meta.type = "series") then list.push(site)
    end for
    return list
end function

' O aviso de "assistindo agora". stage: "start", "pause" ou "done", que é o visto até o fim. invalid sem ninguém para avisar.
function watchingNotice(stage as string, meta as object, video as object, position as integer, duration as integer) as dynamic
    if duration <= 0 then return invalid
    useful = false
    for each site in historySites()
        if historyAccount(site) <> invalid and historyEntry(site, meta, video, 0) <> invalid then useful = true
    end for
    if not useful then return invalid
    progress = Int(position * 100.0 / duration)
    if progress > 100 then progress = 100
    return { stage: stage, slot: ownSlot(), meta: { id: meta.id, type: meta.type }, video: { id: video.id, season: toInt(video.season), episode: toInt(video.episode) }, progress: progress }
end function

' O filme ou o episódio acabou, no player ou porque a pessoa disse. following: o próximo episódio, ou invalid.
sub finishTitle(meta as object, video as object, following as dynamic, position as integer, duration as integer)
    episode = episodeCode(video) <> ""
    if episode then markWatched(meta.id, video)
    dropProgress(meta.id)
    if episode and not hasPrefix(meta.id, "cloud:") then noteUpNext(meta, following)
    ' A conta precisa da posição final e do registro de visto.
    if duration > 0 then queueProgress({ meta: compactMeta(meta), video: compactVideo(video), position: position, duration: duration })
    enqueue("w:" + meta.id + ":" + video.id, { kind: "watched", meta: compactMeta(meta), video: compactVideo(video) })
    if queueHistory(meta, video) then m.global.historyRequest = true
    m.global.syncRequest = "push"
end sub

' Devolve true quando há algo a enviar.
function queueHistory(meta as object, video as object) as boolean
    queued = false
    for each site in historySites()
        entry = invalid
        if historyAccount(site) <> invalid then entry = historyEntry(site, meta, video, nowSeconds())
        if entry <> invalid then
            entry.slot = ownSlot()
            list = historyQueue(site)
            list.push(entry)
            while list.count() > 40
                list.shift()
            end while
            storeWrite(site + "Queue", list)
            queued = true
        end if
    end for
    return queued
end function

' ---- Configurar pelo Varanda Servidor ----

function deskKey(data as string) as string
    found = CreateObject("roRegex", "\nauthorization:\s*bearer ([0-9a-f]{32})\s", "i").Match(headOf(data))
    if found.count() < 2 then return ""
    return found[1]
end function

' Situação de quem chama, pela chave e pelo endereço dele juntos: "open", "wait" (a pergunta dele está na tela),
' "busy" (a de outro está) ou "ask".
function deskDoor(guest as string, allowed as string, waiting as string) as string
    if guest = allowed then return "open"
    if guest = waiting then return "wait"
    if waiting <> "" then return "busy"
    return "ask"
end function

function deskName(raw as dynamic) as string
    return Left(plainText(toText(raw, "Varanda Servidor")), 40)
end function

' Pedido do app: { service, text }. invalid se não for um serviço conhecido ou faltar o texto.
function deskOrder(form as object) as dynamic
    service = toText(form.service)
    text = toText(form.text).Trim()
    withText = service = "addon" or needsText(service)
    if not withText and historyName(service) = "" and service <> "plex" and service <> "realdebrid" and service <> "torbox" then return invalid
    if Len(text) > 2000 or (withText and text = "") then return invalid
    return { service: service, text: text }
end function

' Serviços que pedem um endereço ou uma chave; os outros dão um código para aprovar.
function needsText(action as string) as boolean
    ' No Simkl e no Trakt, só até a TV ter as chaves da pessoa.
    if historyName(action) <> "" then return appKeys(action) = invalid
    return action = "jellyfin" or action = "emby" or action = "iptv" or action = "mdblist" or action = "premiumize" or action = "guide" or action = "tmdb" or action = "collections"
end function

' O que o app mostra: o último aviso da tela, o que está ligado e o código à espera de aprovação.
function deskBoard(note as string, entry as dynamic) as string
    parts = ["note=" + note.EncodeUriComponent()]
    on = []
    for each account in serverAccounts()
        on.push(account.kind)
    end for
    if iptvLists().count() > 0 then on.push("iptv")
    if toText(storeRead("iptvGuide", "")) <> "" then on.push("guide")
    for each site in historySites()
        if historyAccount(site) <> invalid then on.push(site)
    end for
    if toText(storeRead("mdblist", "")) <> "" then on.push("mdblist")
    if toText(storeRead("tmdbKey", "")) <> "" then on.push("tmdb")
    if toText(storeRead("collectionsUrl", "")) <> "" then on.push("collections")
    if debridAccount() <> invalid then on.push(debridAccount().service)
    for each service in on
        parts.push("on=" + service)
    end for
    if entry <> invalid and toText(entry.code) <> "" then
        parts.push("login=" + entry.service)
        parts.push("code=" + entry.code.EncodeUriComponent())
        parts.push("link=" + toText(entry.link).EncodeUriComponent())
    end if
    return parts.join("&")
end function
