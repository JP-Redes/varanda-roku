' Protocolo de addons. As regras de URL e de compatibilidade seguem as do NuvioTV (GPLv3).

function canonicalAddonUrl(raw as string) as string
    url = raw.trim()
    if hasPrefix(url, "stremio://") then url = "https://" + Mid(url, 11)
    if url <> "" and Instr(1, url, "://") = 0 then url = "https://" + url
    parts = splitQuery(url)
    path = trimSlash(parts.path)
    suffix = "/manifest.json"
    if LCase(Right(path, Len(suffix))) = suffix then path = trimSlash(Left(path, Len(path) - Len(suffix)))
    return path + parts.query
end function

function trimSlash(text as string) as string
    while Right(text, 1) = "/"
        text = Left(text, Len(text) - 1)
    end while
    return text
end function

function splitQuery(url as string) as object
    at = Instr(1, url, "?")
    if at = 0 then return { path: url, query: "" }
    return { path: Left(url, at - 1), query: Mid(url, at) }
end function

function addonUrl(base as string, path as string) as string
    parts = splitQuery(base)
    return trimSlash(parts.path) + "/" + path + ".json" + parts.query
end function

function resourceUrl(base as string, resource as string, kind as string, id as string, extra = "" as string) as string
    path = resource + "/" + kind.EncodeUriComponent() + "/" + id.EncodeUriComponent()
    if extra <> "" then path = path + "/" + extra
    return addonUrl(base, path)
end function

' Só o servidor, em minúsculas, sem usuário nem porta.
function hostOf(url as string) as string
    at = Instr(1, url, "://")
    if at = 0 then return ""
    host = CreateObject("roRegex", "[/?#\\]", "").Split(Mid(url, at + 3))[0]
    if host = invalid then return ""
    parts = host.Split("@")
    host = LCase(parts[parts.count() - 1])
    if Left(host, 1) = "[" then return host.Split("]")[0] + "]"
    return host.Split(":")[0]
end function

' O servidor de um endereço http(s); "" quando ele está escrito de um jeito que a Roku entende e esta conta
' não: %31, barra invertida, espaço, acento. A TV abre "http://%31%32%37.0.0.1" como 127.0.0.1.
function plainHost(url as string) as string
    found = CreateObject("roRegex", "^https?://([^/?#]+)", "i").Match(url)
    if found.count() < 2 or CreateObject("roRegex", "[\\\s]", "").IsMatch(found[1]) then return ""
    parts = found[1].Split("@")
    host = CreateObject("roRegex", ":\d*$", "").Replace(LCase(parts[parts.count() - 1]), "")
    if CreateObject("roRegex", "^\[[0-9a-f:.]+\]$", "").IsMatch(host) then return host
    if Right(host, 1) = "." then host = Left(host, Len(host) - 1)
    if CreateObject("roRegex", "^[a-z0-9_-]+(\.[a-z0-9_-]+)*$", "").IsMatch(host) then return host
    return ""
end function

' "web" para um servidor da internet, "home" para um aparelho da casa ou a própria TV, "" quando não dá para saber.
' Um nome da internet que aponta para dentro da casa não é percebido aqui.
function placeOf(url as string) as string
    host = plainHost(url)
    if host = "" then return ""
    if Left(host, 1) = "[" then
        if CreateObject("roRegex", "^\[(::1\]|f[cd][0-9a-f]{2}:|fe[89ab][0-9a-f]:)", "").IsMatch(host) then return "home"
        return ""
    end if
    labels = host.Split(".")
    ' Terminado em número, é um IP: só vale escrito da forma comum. "127.1" e "0177.0.0.1" também são a própria TV.
    if CreateObject("roRegex", "^(\d+|0x[0-9a-f]*)$", "").IsMatch(labels[labels.count() - 1]) then
        if not CreateObject("roRegex", "^((0|[1-9]\d{0,2})\.){3}(0|[1-9]\d{0,2})$", "").IsMatch(host) then return ""
        a = labels[0].toInt()
        b = labels[1].toInt()
        if a > 223 or b > 255 or labels[2].toInt() > 255 or labels[3].toInt() > 255 then return ""
        if a = 10 or a = 127 or (a = 192 and b = 168) or (a = 172 and b >= 16 and b <= 31) or (a = 169 and b = 254) or (a = 100 and b >= 64 and b <= 127) then return "home"
        if a = 0 or (a = 192 and b = 0) or (a = 198 and (b = 18 or b = 19)) then return ""
        return "web"
    end if
    if labels.count() = 1 or CreateObject("roRegex", "\.(local|localhost|localdomain|lan|home|internal|intranet|home\.arpa)$", "").IsMatch(host) then return "home"
    return "web"
end function

' Tudo o que não é claramente da internet.
function isLocalUrl(url as string) as boolean
    return placeOf(url) <> "web"
end function

' Um addon da internet não pode mandar a TV chamar aparelhos da casa; um addon da própria rede pode.
function allowedFrom(base as string, url as string) as boolean
    return placeOf(url) = "web" or placeOf(base) = "home"
end function

' Capa, logo ou fundo que a TV pode pedir; "" se não puder. Uma lista repete o mesmo servidor em milhares de
' itens: a resposta de cada um fica guardada.
function imageFrom(base as string, value as dynamic) as string
    url = toText(value)
    if not hasPrefix(url, "http") then return ""
    slash = Instr(9, url, "/")
    if slash = 0 then slash = Len(url) + 1
    key = base + " " + Left(url, slash - 1)
    if m.imageHosts = invalid or m.imageHosts.count() > 200 then m.imageHosts = {}
    if m.imageHosts[key] = invalid then m.imageHosts[key] = allowedFrom(base, url)
    if m.imageHosts[key] then return url
    return ""
end function

' Os endereços do logo de um addon, separados por espaço. Alguns apontam para um domínio que não abre em toda rede:
' o segundo é o mesmo arquivo no servidor do próprio addon.
function logoFrom(base as string, value as dynamic) as string
    logo = imageFrom(base, toText(value).Replace(" ", "%20"))
    if logo = "" then return ""
    parts = logo.Split("/")
    own = base.Split("/")
    if parts.count() < 4 or own.count() < 3 or LCase(parts[2]) = LCase(own[2]) then return logo
    parts[0] = own[0]
    parts[2] = own[2]
    return logo + " " + parts.Join("/")
end function

' O que a pessoa lê antes de aceitar um addon enviado pela rede.
function addonNotice(url as string) as string
    text = hostOf(url)
    if hasPrefix(url, "http://") and placeOf(url) <> "home" then text = text + Chr(10) + txt("Este endereço não usa https: alguém no caminho pode ver ou trocar o que o addon envia.")
    return text
end function

' A Roku manda os cabeçalhos do vídeo também a quem hospeda as legendas. Se eles trazem uma chave, só ficam
' as legendas do mesmo servidor do vídeo.
function safeTracks(tracks as object, headers as dynamic, url as string) as object
    secret = false
    if isMap(headers) then
        for each name in headers
            if CreateObject("roRegex", "^(authorization|cookie|x-)", "i").IsMatch(name) then secret = true
        end for
    end if
    if not secret then return tracks
    kept = []
    for each track in tracks
        if hostOf(track.TrackName) = hostOf(url) then kept.push(track)
    end for
    return kept
end function

' Cabeçalhos que um addon pode pedir para o vídeo. Quebras de linha criariam cabeçalhos extras.
function safeHeaders(wanted as dynamic) as object
    out = {}
    if not isMap(wanted) then return out
    allowed = CreateObject("roRegex", "^(user-agent|referer|origin|authorization|cookie|accept|accept-language|x-[a-z0-9-]+|sec-[a-z0-9-]+)$", "i")
    control = CreateObject("roRegex", "[\x00-\x1f\x7f]", "")
    for each name in wanted
        text = toText(wanted[name])
        if text <> "" and allowed.IsMatch(name) and not control.IsMatch(text) then out[name] = text
    end for
    return out
end function

function slimManifest(url as string, json as dynamic) as dynamic
    if not isMap(json) or toText(json.id) = "" or toText(json.name) = "" then return invalid
    catalogs = []
    for each entry in asList(json.catalogs)
        if isMap(entry) and toText(entry.id) <> "" and toText(entry.type) <> "" then catalogs.push(slimCatalog(entry))
    end for
    return {
        url: url, id: toText(json.id), name: plainText(toText(json.name)), description: plainText(toText(json.description)), logo: logoFrom(url, json.logo)
        resources: asList(json.resources), types: asList(json.types), idPrefixes: asList(json.idPrefixes)
        catalogs: catalogs
    }
end function

function slimCatalog(entry as object) as object
    supported = {}
    required = {}
    for each extra in asList(entry.extra)
        if isMap(extra) then
            supported[LCase(toText(extra.name))] = true
            if isTrue(extra.isRequired) then required[LCase(toText(extra.name))] = true
        else if isText(extra) then
            supported[LCase(extra)] = true
        end if
    end for
    for each name in asList(entry.extraSupported)
        supported[LCase(toText(name))] = true
    end for
    for each name in asList(entry.extraRequired)
        required[LCase(toText(name))] = true
    end for
    return {
        id: toText(entry.id), type: toText(entry.type), name: plainText(toText(entry.name, toText(entry.id)))
        canSearch: supported.search = true or required.search = true
        canSkip: supported.skip = true
        needsExtra: required.count() > 0
        needsOther: required.count() > 1 or (required.count() = 1 and required.search <> true)
        hidden: isFalse(entry.showInHome)
        genres: genreOptions(entry)
        needsGenre: required.genre = true
        needsOtherThanGenre: required.count() > 1
    }
end function

' Os gêneros que o catálogo aceita, para a tela Explorar.
function genreOptions(entry as object) as object
    found = asList(entry.genres)
    for each extra in asList(entry.extra)
        if isMap(extra) and LCase(toText(extra.name)) = "genre" and asList(extra.options).count() > 0 then found = asList(extra.options)
    end for
    list = []
    for each option in found
        if toText(option) <> "" and list.count() < 40 then list.push(toText(option))
    end for
    return list
end function

' Um recurso pode ser "stream" ou {name, types, idPrefixes}; os campos do recurso têm prioridade.
function addonSupports(manifest as object, resource as string, kind as string, id as string) as boolean
    for each entry in manifest.resources
        types = manifest.types
        prefixes = manifest.idPrefixes
        name = ""
        if isMap(entry) then
            name = toText(entry.name)
            if asList(entry.types).count() > 0 then types = asList(entry.types)
            if asList(entry.idPrefixes).count() > 0 then prefixes = asList(entry.idPrefixes)
        else
            name = toText(entry)
        end if
        if name = resource and matchesType(types, kind) and matchesPrefix(prefixes, id) then return true
    end for
    return false
end function

function matchesType(types as object, kind as string) as boolean
    if types.count() = 0 then return true
    for each entry in types
        if LCase(toText(entry)) = LCase(kind) then return true
    end for
    return false
end function

function matchesPrefix(prefixes as object, id as string) as boolean
    if prefixes.count() = 0 then return true
    for each entry in prefixes
        if hasPrefix(id, toText(entry)) then return true
    end for
    return false
end function

' Gêneros do catálogo público, em inglês, e o nome em português.
function genreTable() as object
    return {
        "action & adventure": "Ação e aventura", "sci-fi & fantasy": "Ficção e fantasia", "war & politics": "Guerra e política", "kids": "Infantil", "soap": "Novela", "talk": "Entrevistas", "reality": "Reality", "news": "Notícias"
        "action": "Ação", "adventure": "Aventura", "animation": "Animação", "comedy": "Comédia", "crime": "Crime", "documentary": "Documentário", "drama": "Drama", "family": "Família", "fantasy": "Fantasia", "history": "História"
        "horror": "Terror", "mystery": "Mistério", "romance": "Romance", "sci-fi": "Ficção científica", "sport": "Esporte", "thriller": "Suspense", "war": "Guerra", "western": "Faroeste", "biography": "Biografia"
    }
end function

function genreName(name as string) as string
    names = genreTable()
    ' O addon pode mandar o gênero em português com o app em outro idioma.
    key = genreKey(name)
    if key <> "" then return txt(names[key])
    return name
end function

' O caminho inverso: alguns addons já mandam o gênero em português.
function genreKey(name as string) as string
    names = genreTable()
    if names[LCase(name)] <> invalid then return LCase(name)
    for each key in names
        if LCase(names[key]) = LCase(name) then return key
    end for
    return ""
end function

' Só diz não quando todos os gêneros do título são conhecidos e nenhum é o pedido.
function fitsGenre(meta as dynamic, genre as string) as boolean
    if not isMap(meta) then return false
    wanted = genreKey(genre)
    genres = asList(meta.genres)
    if genres.count() = 0 then genres = asList(meta.genre)
    if wanted = "" or genres.count() = 0 then return true
    for each entry in genres
        key = genreKey(toText(entry))
        if key = "" or key = wanted then return true
    end for
    return false
end function

function typeLabel(kind as string) as string
    labels = { movie: "Filmes", series: "Séries", channel: "Canais", tv: "TV ao vivo", anime: "Anime", collection: "Coleções" }
    if labels[LCase(kind)] <> invalid then return txt(labels[LCase(kind)])
    return kind
end function

' base: de quem veio, para conferir os endereços das imagens.
function slimMeta(json as object, fallbackType as string, base = "" as string) as dynamic
    if not isMap(json) or toText(json.id) = "" then return invalid
    genres = asList(json.genres)
    if genres.count() = 0 then genres = asList(json.genre)
    keys = []
    for each genre in genres
        key = genreKey(toText(genre))
        if key <> "" and keys.count() < 3 then keys.push(key)
    end for
    return {
        id: toText(json.id), type: toText(json.type, fallbackType), name: plainText(toText(json.name, txt("Sem título")))
        poster: imageFrom(base, json.poster), logo: imageFrom(base, json.logo), background: imageFrom(base, json.background), description: plainText(toText(json.description))
        year: toText(json.releaseInfo, toText(json.year)), rating: toText(json.imdbRating)
        genres: joinText(genres, ", ", 3), runtime: toText(json.runtime), cast: joinText(json.cast, ", ", 4), keys: keys
    }
end function

function metaLine(meta as object) as string
    parts = []
    if toText(meta.year) <> "" then parts.push(meta.year)
    if toText(meta.runtime) <> "" then parts.push(meta.runtime)
    if toText(meta.genres) <> "" then parts.push(meta.genres)
    return joinText(parts, "     ")
end function

function metaNode(meta as object) as object
    node = CreateObject("roSGNode", "ContentNode")
    node.title = meta.name
    node.hdPosterUrl = meta.poster
    node.addFields({ data: meta, progress: 0.0 })
    return node
end function

' ---- Escolha de fontes ----

' "4K", "1080p"… lido do nome da fonte; "" quando ela não diz.
function qualityOf(text as string) as string
    for each pair in [["2160p?|\b4k\b|\buhd\b", "4K"], ["1440p", "1440p"], ["1080[pi]?|\bfhd\b", "1080p"], ["720p?", "720p"], ["\b(576|480|360)p", "480p"]]
        if CreateObject("roRegex", pair[0], "i").IsMatch(text) then return pair[1]
    end for
    return ""
end function

function qualityRank(quality as string) as integer
    order = ["480p", "720p", "1080p", "1440p", "4K"]
    for i = 0 to order.count() - 1
        if order[i] = quality then return i
    end for
    return 1
end function

' Quanto uma fonte combina com o que a pessoa prefere; maior é melhor. want: { quality, voice, last }.
' voice: "" para tanto faz, "own" para o idioma do app e "original". last: a fonte usada da última vez neste título.
function streamScore(stream as object, want as object) as integer
    score = 0
    rank = qualityRank(stream.quality)
    limit = 99
    if toText(want.quality) <> "" then limit = qualityRank(want.quality)
    ' Acima do limite pesa contra: a pessoa pediu menos dados ou a internet não acompanha.
    if rank > limit then score = score - 30 - rank else score = score + rank * 10
    text = LCase(stream.name + " " + stream.detail + " " + stream.filename)
    if CreateObject("roRegex", "\b(hd)?cam(rip)?\b|\bhd-?ts\b|telesync|telecine|\bhdtc\b", "").IsMatch(text) then score = score - 200
    own = speaksOwn(text)
    if want.voice = "own" and own then score = score + 80
    if want.voice = "original" and own and not CreateObject("roRegex", "\b(dual|multi)\b", "").IsMatch(text) then score = score - 80
    if stream.torrent = invalid or stream.ready = true then score = score + 25
    last = want.last
    if isMap(last) and stream.addon = toText(last.addon) then
        score = score + 5
        if stream.name = toText(last.name) then score = score + 30
        if stream.bingeGroup <> "" and stream.bingeGroup = toText(last.group) then score = score + 100
    end if
    return score
end function

' O nome da fonte diz que há áudio no idioma do app.
function speaksOwn(text as string) as boolean
    words = {
        pt: "dublad|\bdub\b|\bdual\b|pt-?br|portugu[eê]s|\bpor\b|\bbr\b|nacional", en: "english|\beng?\b", es: "latino|castellano|espa[nñ]ol|spanish|\bspa\b|\besp\b"
        fr: "french|fran[cç]ais|\bvff?\b|\bvfq\b|\bvf2\b", de: "german|deutsch|\bger\b", it: "italian|\bita\b", nl: "dutch|nederlands|\bnld?\b"
        pl: "polish|polski|lektor|dubbing|\bpl(dub)?\b", ro: "romanian|rom[aâ]n|dublat|\brum?\b|\bro\b", cs: "czech|[cč]esk|dabing|\bcze?\b", hu: "hungarian|magyar|szinkron|\bhun?\b"
    }
    return CreateObject("roRegex", words[appLanguage()], "").IsMatch(text)
end function

' O formato pelo fim do endereço; "" quando ele não diz.
function formatFromName(name as string) as string
    path = LCase(splitQuery(name).path)
    for each pair in [["m3u8", "hls"], ["mpd", "dash"], ["mkv", "mkv"], ["webm", "mkv"], ["mp4", "mp4"], ["m4v", "mp4"], ["mov", "mp4"], ["ism/manifest", "ism"]]
        if Right(path, Len(pair[0])) = pair[0] then return pair[1]
    end for
    return ""
end function

' A melhor fonte sem aviso; invalid se todas têm. No empate vale a ordem dos addons.
function bestStream(streams as object, want as object) as dynamic
    best = invalid
    highest = 0
    for each stream in streams
        if stream.warning = "" then
            score = streamScore(stream, want)
            if best = invalid or score > highest then
                best = stream
                highest = score
            end if
        end if
    end for
    return best
end function

function streamKey(stream as object) as string
    if stream.torrent <> invalid then return stream.torrent.hash + ":" + stream.torrent.file.toStr()
    return stream.url
end function

' A próxima a tentar quando uma fonte falha: a de qualidade mais próxima, sem subir se der, e só entre
' as que a TV deve tocar. Depois de um link direto, torrent fica por último.
function nextStream(streams as object, tried as object, failed as object) as dynamic
    best = invalid
    lowest = 100000
    wanted = qualityRank(failed.quality)
    for each stream in streams
        if stream.warning = "" and tried[streamKey(stream)] <> true then
            gap = qualityRank(stream.quality) - wanted
            cost = Abs(gap) * 10
            if gap > 0 then cost = cost + 5
            if stream.torrent <> invalid and stream.ready <> true then
                if failed.torrent = invalid then cost = cost + 100 else cost = cost + 3
            end if
            if cost < lowest then
                lowest = cost
                best = stream
            end if
        end if
    end for
    return best
end function

' ---- Torrents ----

' O servidor conectado: { address, token, name }, ou invalid.
function torrentServer() as dynamic
    server = storeRead("torrentServer", invalid)
    if not isMap(server) then return invalid
    return torrentOffer(server)
end function

' Confere o que chegou pela rede: endereço de casa e chave no formato certo.
function torrentOffer(raw as object) as dynamic
    address = torrentAddress(toText(raw.address))
    token = toText(raw.token)
    if address = "" or not CreateObject("roRegex", "^[0-9a-f]{32}$", "").IsMatch(token) then return invalid
    return { address: address, token: token, name: Left(plainText(toText(raw.name, txt("Servidor"))), 40) }
end function

' Endereço do servidor de torrents, sempre dentro da rede de casa; "" se não servir.
function torrentAddress(raw as string) as string
    found = CreateObject("roRegex", "^http://([a-z0-9][a-z0-9.-]*:\d{1,5})$", "i").Match(raw.Trim())
    if found.count() < 2 then return ""
    url = "http://" + LCase(found[1])
    if placeOf(url) <> "home" then return ""
    return url
end function

function isTorrent(entry as dynamic) as boolean
    if not isMap(entry) or toText(entry.url) <> "" then return false
    return CreateObject("roRegex", "^[0-9a-f]{40}$", "i").IsMatch(toText(entry.infoHash))
end function

' O que o servidor precisa para abrir. Sem o número do arquivo, -1 pede o maior vídeo.
function slimTorrent(entry as object) as object
    trackers = []
    for each source in asList(entry.sources)
        text = toText(source)
        if hasPrefix(text, "tracker:") and trackers.count() < 20 then trackers.push(Mid(text, 9))
    end for
    return { hash: LCase(toText(entry.infoHash)), file: toInt(entry.fileIdx, -1), trackers: trackers }
end function

' resume: de onde a pessoa vai assistir, de 0 a 1.
' about: { title, art }, para o servidor mostrar o que está tocando.
function torrentForm(stream as object, resume as float, about = {} as object) as string
    torrent = stream.torrent
    body = "hash=" + torrent.hash + "&file=" + torrent.file.toStr() + "&name=" + toText(stream.filename).EncodeUriComponent()
    if resume > 0 and resume < 1 then body = body + "&resume=" + Str(resume).Trim()
    if toText(about.title) <> "" then body = body + "&title=" + about.title.EncodeUriComponent()
    if toText(about.art) <> "" then body = body + "&art=" + about.art.EncodeUriComponent()
    for each tracker in torrent.trackers
        body = body + "&tr=" + tracker.EncodeUriComponent()
    end for
    return body
end function

' O Início mostra os dois primeiros catálogos de filmes e de séries, e os de outros tipos (canais, animes…).
function inSection(section as string, kind as string, counts as object) as boolean
    if section <> "home" then return section = kind
    if kind <> "movie" and kind <> "series" then return true
    counts[kind] = toInt(counts[kind]) + 1
    return counts[kind] <= 2
end function
