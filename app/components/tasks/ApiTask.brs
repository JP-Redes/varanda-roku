sub init()
    m.top.functionName = "dispatch"
end sub

sub dispatch()
    action = m.top.action
    params = m.top.params
    if action = "home" then
        runRows("", params.fresh = true, toText(params.section, "home"))
    else if action = "search" then
        runRows(params.query)
    else if action = "catalog" then
        if params.catalog.tmdb <> invalid then
            m.top.result = fetchTmdb(params.catalog, params.skip)
        else if params.catalog.trakt <> invalid then
            m.top.result = fetchTrakt(params.catalog, params.skip)
        else
            m.top.result = fetchItems(params.catalog, params.skip, toText(params.genre))
        end if
    else if action = "clearCache" then
        clearCache()
        m.top.result = { ok: true }
    else if action = "folder" then
        m.top.result = folderSources(params.folder)
    else if action = "collectionsImport" then
        m.top.result = importCollections(params.url)
    else if action = "tmdbKey" then
        m.top.result = connectTmdb(params.key)
    else if action = "detail" then
        runDetail(withImdb(params.meta))
    else if action = "more" then
        runMore(params)
    else if action = "similar" then
        runSimilar(params.meta)
    else if action = "person" then
        m.top.result = { shown: runPerson(params.name) }
    else if action = "explore" then
        m.top.result = { list: loadManifests() }
    else if action = "trailer" then
        m.top.result = { ok: openTrailer(params.id) }
    else if action = "findTrailer" then
        m.top.result = findTrailer(params.meta, params.clip)
    else if action = "titleTrailer" then
        m.top.result = titleTrailer(params.meta)
    else if action = "comments" then
        m.top.result = fetchComments(params.meta)
    else if action = "homeRows" then
        m.top.result = homeChoices()
    else if action = "blur" then
        m.top.result = blurImage(params.uri)
    else if action = "subtitles" then
        m.top.result = { list: fetchSubtitles(params.type, params.id, invalid, 7000) }
    else if action = "cues" then
        m.top.result = { cues: fetchCues(params.url) }
    else if action = "advice" then
        m.top.result = fetchAdvice(params.id, toText(params.age))
    else if action = "segments" then
        m.top.result = fetchSegments(params)
    else if action = "update" then
        m.top.result = checkUpdate(params.force = true)
    else if action = "streams" then
        runStreams(params)
    else if action = "torrentCheck" then
        m.top.result = { state: torrentState(params.server, 4000) }
    else if action = "torrentKeep" then
        keepTorrent(params.id, params.method)
    else if action = "debridStart" then
        m.top.result = startDebrid(params.service)
    else if action = "debridPoll" then
        m.top.result = { status: pollDebrid(params) }
    else if action = "debridKey" then
        m.top.result = { state: connectPremiumize(params.key) }
    else if action = "debridCheck" then
        account = debridAccount()
        state = "denied"
        if account <> invalid then state = debridState(account)
        m.top.result = { state: state }
    else if action = "savedItems" then
        m.top.result = savedItems()
    else if action = "savedFiles" then
        m.top.result = savedFiles(params.item)
    else if action = "serverStart" then
        m.top.result = startServer(params.kind, toText(params.address))
    else if action = "serverPoll" then
        m.top.result = { status: pollServer(params) }
    else if action = "serverLogin" then
        m.top.result = { status: loginJellyfin(params, params.user, params.password) }
    else if action = "serverCheck" then
        m.top.result = { state: serverState(serverAccount(params.kind)) }
    else if action = "serverLeave" then
        leaveServer(params.kind)
    else if action = "serverReport" then
        reportServer(params)
    else if action = "nextUp" then
        m.top.result = nextUp()
    else if action = "outsideProgress" then
        m.top.result = outsideProgress()
    else if action = "outsideLibrary" then
        m.top.result = outsideLibrary()
    else if action = "channels" then
        m.top.result = loadChannels(params.fresh = true, params.lists <> true)
    else if action = "guide" then
        m.top.result = channelGuide(params.channels)
    else if action = "guideLoad" then
        m.top.result = refreshGuide(params.fresh = true)
    else if action = "historyStart" then
        m.top.result = startHistory(params.site, toText(params.keys))
    else if action = "historyPoll" then
        m.top.result = { status: pollHistory(params) }
    else if action = "historyLeave" then
        leaveHistory(params.site, params.dropKeys = true)
    else if action = "historyPush" then
        tellWatching(asList(params.notices))
        pushHistory()
        m.top.result = {}
    else if action = "myScore" then
        m.top.result = myScore(params.meta)
    else if action = "saveScore" then
        m.top.result = saveScore(params.meta, params.score)
    else if action = "mdblistKey" then
        m.top.result = { state: connectMdblist(params.key) }
    else if action = "ratings" then
        m.top.result = fetchRatings(params.type, params.id)
    else if action = "prepare" then
        m.top.result = preparePlayback(params)
    else if action = "manifests" then
        m.top.result = { list: loadManifests(true) }
    else if action = "install" then
        m.top.result = installAddon(params.url)
    else if action = "loginStart" then
        m.top.result = startLogin()
    else if action = "loginPoll" then
        m.top.result = pollLogin(params)
    else if action = "profiles" then
        m.top.result = fetchProfiles()
    else if action = "profile" then
        m.top.result = chooseProfile(params)
    else if action = "profileSave" then
        m.top.result = saveProfile(params)
    else if action = "profilePin" then
        m.top.result = { status: unlockProfile(params.id, params.pin) }
    else if action = "logout" then
        m.top.result = leaveAccount(params.force = true)
    else if action = "avatars" then
        m.top.result = { list: avatarCatalog() }
    else if action = "translate" then
        m.top.result = translateMany(params.list)
    else if action = "push" then
        m.top.result = { ok: pushOutbox() }
    else if action = "sync" then
        m.top.result = syncAll()
    end if
end sub

' ---- Manifests ----

function loadManifests(includeFailed = false as boolean) as object
    urls = loadAddons()
    fromDisk = false
    cache = m.global.manifests
    jobs = []
    for each url in urls
        if cache[url] = invalid then
            saved = invalid
            if not includeFailed then saved = cacheRead("manifest4|" + url)
            if saved <> invalid then
                cache[url] = saved.value
                fromDisk = true
            else
                jobs.push({ url: addonUrl(url, "manifest"), base: url })
            end if
        end if
    end for
    if jobs.count() > 0 or fromDisk then
        getAll(jobs, 12000, storeManifest, cache)
        m.global.manifests = cache
    end if
    list = []
    ' A tela Addons (includeFailed) mostra só os addons.
    if not includeFailed then
        for each account in serverAccounts()
            list.push(serverManifest(account))
        end for
    end if
    for each url in urls
        if cache[url] <> invalid then
            list.push(cache[url])
        else if includeFailed then
            list.push({ url: url, name: txt("Addon sem resposta"), failed: true, description: "", resources: [], catalogs: [] })
        end if
    end for
    return list
end function

sub storeManifest(cache as object, job as object, json as dynamic)
    manifest = slimManifest(job.base, json)
    if manifest = invalid then return
    cache[job.base] = manifest
    cacheWrite("manifest4|" + job.base, manifest, 604800)
end sub

function installAddon(raw as string) as object
    url = canonicalAddonUrl(raw)
    if url = "" then return { ok: false, message: txt("Informe a URL do addon.") }
    manifest = slimManifest(url, getJson(addonUrl(url, "manifest")))
    if manifest = invalid then return { ok: false, message: txt("Não encontrei um manifesto válido nesse endereço.") }
    if not addAddon(url) then return { ok: false, message: txt("A memória do app na Roku está cheia. Remova um addon.") }
    cache = m.global.manifests
    cache[url] = manifest
    m.global.manifests = cache
    return { ok: true, message: manifest.name + txt(" foi adicionado.") }
end function

' ---- Linhas de catálogo (início e busca) ----

' fresh: pede de novo o que falhou na última visita.
' section: "home" (destaques), "movie" ou "series" (tudo daquele tipo).
sub runRows(query as string, fresh = false as boolean, section = "" as string)
    manifests = loadManifests()
    jobs = []
    ctx = { ready: {}, nextOrder: 0, shown: 0, top: m.top, save: query = "", failed: {} }
    fresher = false
    firstTime = false
    if query = "" and section = "home" then
        place = 0
        for each line in homeLines(manifests)
            if line.shown then
                row = invalid
                if line.catalog <> invalid then
                    addRowJob(jobs, line.manifest, line.catalog, "", place)
                else if line.collection <> invalid then
                    row = collectionRow(line.collection)
                else
                    ' A lista do Trakt abre com a cópia da última visita; a nova chega para a próxima.
                    saved = cacheRead(watchlistKey())
                    firstTime = saved = invalid
                    fresher = firstTime or fresh or cacheAge(saved) > 1800
                    row = false
                    if saved <> invalid and asList(saved.value).count() > 0 then row = watchlistRow(saved.value)
                end if
                if row <> invalid then ctx.ready[place.toStr()] = row
                place = place + 1
            end if
        end for
    else
        for each manifest in manifests
            for each catalog in manifest.catalogs
                if query <> "" then
                    if catalog.canSearch and not catalog.needsOther then addRowJob(jobs, manifest, catalog, "search=" + query.EncodeUriComponent(), jobs.count())
                else if not catalog.needsExtra and not catalog.hidden and catalog.type = section then
                    addRowJob(jobs, manifest, catalog, "", jobs.count())
                end if
            end for
        end for
    end if
    flushRows(ctx)
    missing = jobs
    stale = []
    if query = "" then
        ' As fileiras da última visita aparecem na hora; as antigas são renovadas depois, para a próxima.
        missing = []
        for each job in jobs
            saved = cacheRead("row|" + job.url)
            if saved <> invalid and isMap(saved.value) and not fresh then
                ' Falhou há menos de uma hora.
                ctx.failed[job.base] = true
                placeRow(ctx, job, [])
            else if saved = invalid or isMap(saved.value) then
                missing.push(job)
            else
                if cacheAge(saved) > 1800 then stale.push(job)
                placeRow(ctx, job, saved.value)
            end if
        end for
    end if
    getAll(missing, 12000, collectRow, ctx)
    if firstTime then
        items = refreshWatchlist()
        if items.count() > 0 then
            m.top.row = watchlistRow(items)
            ctx.shown = ctx.shown + 1
        end if
    end if
    m.top.result = { addons: manifests.count(), catalogs: jobs.count(), shown: ctx.shown, failed: ctx.failed.count(), missing: missingAddons(manifests, ctx.failed), answered: countAsked(jobs) - ctx.failed.count() }
    if query <> "" then return
    refreshCollections()
    if fresher and not firstTime then refreshWatchlist()
    if stale.count() > 0 then getAll(stale, 12000, refreshRow, ctx)
    renew = []
    for each manifest in manifests
        saved = cacheRead("manifest4|" + manifest.url)
        if not isPersonal(manifest.url) and (saved = invalid or cacheAge(saved) > 43200) then renew.push({ url: addonUrl(manifest.url, "manifest"), base: manifest.url })
    end for
    if renew.count() > 0 then getAll(renew, 12000, storeManifest, {})
end sub

' Addons instalados que não entregaram nem o manifesto. Sem ele não há nome: vale o servidor.
function silentAddons(manifests as object) as object
    known = {}
    for each manifest in manifests
        known[LCase(manifest.url)] = true
    end for
    silent = []
    for each url in loadAddons()
        if known[LCase(url)] = invalid then silent.push(hostOf(url))
    end for
    return silent
end function

' Nomes de quem não respondeu, para a pessoa saber qual addon conferir.
function missingAddons(manifests as object, failed as object) as object
    names = []
    for each manifest in manifests
        if failed[manifest.url] = true then names.push(manifest.name)
    end for
    names.append(silentAddons(manifests))
    return names
end function

' Quantos addons receberam ao menos um pedido.
function countAsked(jobs as object) as integer
    asked = {}
    for each job in jobs
        asked[job.base] = true
    end for
    return asked.count()
end function

sub refreshRow(ctx as object, job as object, json as dynamic)
    saveRow(job, json, itemsFrom(json, job.catalog.type, job.base))
end sub

' Catálogo que falhou fica marcado por pouco tempo, para não segurar as outras fileiras em toda abertura.
sub saveRow(job as object, json as dynamic, items as object)
    key = "row|" + job.url
    if json <> invalid then
        cacheWrite(key, items, 259200)
    else
        saved = cacheRead(key)
        if saved = invalid or isMap(saved.value) then cacheWrite(key, { failed: true }, 3600)
    end if
end sub

' Entrega as linhas na ordem dos addons para não deslocar o foco de quem já está navegando.
sub collectRow(ctx as object, job as object, json as dynamic)
    items = itemsFrom(json, job.catalog.type, job.base)
    if json = invalid then ctx.failed[job.base] = true
    placeRow(ctx, job, items)
    if ctx.save then saveRow(job, json, items)
end sub

sub placeRow(ctx as object, job as object, items as object)
    row = false
    if items.count() > 0 then
        row = CreateObject("roSGNode", "ContentNode")
        row.title = rowName(job.catalog)
        row.addFields({ catalog: { base: job.base, type: job.catalog.type, id: job.catalog.id, paged: job.paged } })
        for each item in items
            row.appendChild(metaNode(item))
        end for
    end if
    ctx.ready[job.order.toStr()] = row
    flushRows(ctx)
end sub

' Entrega o que já pode aparecer: cada fileira espera só as que vêm antes dela.
sub flushRows(ctx as object)
    while ctx.ready[ctx.nextOrder.toStr()] <> invalid
        key = ctx.nextOrder.toStr()
        pending = ctx.ready[key]
        ctx.ready[key] = false
        ctx.nextOrder = ctx.nextOrder + 1
        if type(pending) = "roSGNode" then
            ctx.shown = ctx.shown + 1
            ctx.top.row = pending
        end if
    end while
end sub

sub addRowJob(jobs as object, manifest as object, catalog as object, extra as string, place as integer)
    job = catalogRequest(manifest.url, catalog.type, catalog.id, extra)
    job.append({ order: place, base: manifest.url, catalog: catalog, addonName: manifest.name, paged: extra = "" and catalog.canSkip })
    jobs.push(job)
end sub

function itemsFrom(json as dynamic, kind as string, base = "" as string) as object
    items = []
    ' O servidor da pessoa costuma ficar na rede de casa.
    json = catalogJson(json, base)
    if serverOf(base) <> invalid then base = serverOf(base).url
    if not isMap(json) then return items
    for each entry in asList(json.metas)
        item = slimMeta(entry, kind, base)
        if item <> invalid then items.push(item)
    end for
    return items
end function

sub keepJson(ctx as object, job as object, json as dynamic)
    ctx.json = json
end sub

function fetchItems(catalog as object, skip as integer, genre = "" as string) as object
    extra = []
    if genre <> "" then extra.push("genre=" + genre.EncodeUriComponent())
    if skip > 0 then extra.push("skip=" + skip.toStr())
    ctx = { json: invalid }
    getAll([catalogRequest(catalog.base, catalog.type, catalog.id, joinText(extra, "&"))], 15000, keepJson, ctx)
    json = catalogJson(ctx.json, catalog.base)
    count = 0
    if isMap(json) then
        metas = asList(json.metas)
        count = metas.count()
        ' Alguns addons anunciam gêneros e devolvem a lista geral: confere título a título.
        if genre <> "" then
            kept = []
            for each meta in metas
                if fitsGenre(meta, genre) then kept.push(meta)
            end for
            json.metas = kept
        end if
    end if
    ' count: quantos o addon mandou, para pedir a página seguinte do ponto certo.
    return { ok: json <> invalid, items: itemsFrom(json, catalog.type, catalog.base), count: count }
end function

' ---- Detalhes ----

sub runDetail(meta as object)
    key = detailKey(meta)
    saved = cacheRead(key)
    if saved <> invalid then
        m.top.result = saved.value
        return
    end if
    m.top.result = loadDetail(meta, true)
end sub

function detailKey(meta as object) as string
    return "detail2|" + meta.type + "|" + meta.id + "|" + FormatJson(storeRead("ptTexts", true)) + "|" + FormatJson(loadAddons())
end function

function fetchDetail(meta as object) as object
    saved = cacheRead(detailKey(meta))
    if saved <> invalid then return saved.value
    return loadDetail(meta, false)
end function

' O pedido em português corre junto com o do addon de origem. Na tela de detalhes (early), se a
' tradução demorar mais de 0,8 s, o conteúdo original aparece antes e os textos trocam ao chegar.
function loadDetail(meta as object, early as boolean) as object
    url = portugueseUrl(meta.type, meta.id)
    port = CreateObject("roMessagePort")
    transfer = invalid
    if url <> "" then
        transfer = newTransfer(url, port)
        if not transfer.AsyncGetToString() then transfer = invalid
    end if
    detail = originalDetail(meta)
    if transfer = invalid then detail.full = true
    if transfer <> invalid then
        event = invalid
        if early then
            event = wait(800, port)
            if event = invalid then m.top.result = detail
        end if
        if event = invalid then event = wait(8000, port)
        if type(event) <> "roUrlEvent" then
            transfer.AsyncCancel()
            detail.full = true
            return detail
        end if
        ' full: não vem mais nada depois; a tela já pode pedir elenco e títulos relacionados.
        detail.full = true
        json = parseBody(event)
        if json = invalid then return detail
        detail.meta = withTexts(detail.meta, portugueseTexts(json))
        translateVideos(detail.videos, json)
        addExtras(detail, json.meta)
    end if
    ' Seis horas: episódios novos não demoram a aparecer.
    if detail.ok then cacheWrite(detailKey(meta), detail, 21600)
    return detail
end function

function originalDetail(meta as object) as object
    manifests = loadManifests()
    failed = silentAddons(manifests).count()
    for each manifest in manifests
        if addonSupports(manifest, "meta", meta.type, meta.id) then
            json = fetchMeta(manifest.url, meta.type, meta.id)
            if json = invalid then failed = failed + 1
            if isMap(json) and isMap(json.meta) then
                full = slimMeta(json.meta, meta.type, manifest.url)
                if full <> invalid then
                    if full.poster = "" then full.poster = toText(meta.poster)
                    return { ok: true, failed: 0, meta: full, videos: slimVideos(json.meta.videos, manifest.url), trailer: trailerOf(json.meta), clip: clipOf(json.meta), people: [], group: [], groupName: "" }
                end if
            end if
        end if
    end for
    return { ok: false, failed: failed, meta: meta, videos: [], trailer: "", clip: "", people: [], group: [], groupName: "" }
end function

function slimVideos(list as dynamic, base as string) as object
    videos = []
    for each entry in asList(list)
        if isMap(entry) and toText(entry.id) <> "" then
            episode = toInt(entry.episode, toInt(entry.number))
            season = toInt(entry.season)
            videos.push({
                id: toText(entry.id), season: season, episode: episode
                title: plainText(toText(entry.name, toText(entry.title, txt("Episódio ") + episode.toStr())))
                overview: plainText(toText(entry.overview, toText(entry.description))), thumbnail: imageFrom(base, entry.thumbnail)
                released: toText(entry.released), order: season * 100000 + episode
            })
        end if
    end for
    videos.SortBy("order")
    return videos
end function

' ---- Fontes ----

sub runStreams(params as object)
    jobs = []
    own = []
    manifests = loadManifests()
    for each manifest in manifests
        if isPersonal(manifest.url) then
            job = invalid
            if addonSupports(manifest, "stream", params.type, params.id) then job = serverSearch(serverOf(manifest.url), params.type, params.id)
            if job <> invalid then own.push(job)
        else if addonSupports(manifest, "stream", params.type, params.id) then
            jobs.push({ url: resourceUrl(manifest.url, "stream", params.type, params.id), name: manifest.name, base: manifest.url })
        end if
    end for
    ' off: nenhum configurado; down: configurado, mas não respondeu.
    server = torrentServer()
    torrents = "off"
    if server <> invalid then
        torrents = "down"
        if jobs.count() > 0 and torrentState(server, 1500) = "on" then torrents = "on"
    end if
    own.append(jobs)
    jobs = own
    total = jobs.count()
    ctx = deviceLimits()
    ctx.append({ jobs: jobs, top: m.top, torrents: torrents, debrid: debridAccount() })
    getAll(jobs, 25000, collectStreams, ctx)
    m.top.result = { addons: total, silent: silentAddons(manifests) }
end sub

' O que esta TV decodifica, para avisar das fontes que ela pode não tocar.
function deviceLimits() as object
    device = CreateObject("roDeviceInfo")
    return {
        hevc: device.CanDecodeVideo({ Codec: "hevc" }).result = true
        av1: device.CanDecodeVideo({ Codec: "av1" }).result = true
        dts: device.CanDecodeAudio({ Codec: "dts" }).result = true
    }
end function

sub collectStreams(ctx as object, job as object, json as dynamic)
    if job.server <> invalid then
        collectServer(ctx, job, json)
        return
    end if
    good = []
    doubtful = []
    slow = []
    skipped = 0
    hidden = 0
    if isMap(json) then
        entries = asList(json.streams)
        ready = invalid
        if ctx.debrid <> invalid then ready = debridReady(ctx.debrid, torrentHashes(entries))
        for each entry in entries
            if isTorrent(entry) and ctx.torrents <> "on" and ctx.debrid = invalid then
                hidden = hidden + 1
                stream = invalid
            else
                stream = slimStream(entry, job, ctx)
                if stream = invalid then skipped = skipped + 1
                if stream <> invalid and stream.torrent <> invalid then chooseHelper(stream, ctx, ready)
            end if
            if stream <> invalid then
                if stream.warning <> "" then
                    doubtful.push(stream)
                else if stream.torrent <> invalid and not stream.ready then
                    slow.push(stream)
                else
                    good.push(stream)
                end if
            end if
        end for
    end if
    ' Links diretos começam na hora: vêm antes dos torrents.
    good.append(slow)
    good.append(doubtful)
    ctx.top.chunk = { addon: job.name, streams: good, skipped: skipped, hidden: hidden, torrents: ctx.torrents, failed: json = invalid }
end sub

function torrentHashes(entries as object) as object
    hashes = []
    for each entry in entries
        if isTorrent(entry) and hashes.count() < 100 then hashes.push(LCase(toText(entry.infoHash)))
    end for
    return hashes
end function

' Quem abre este torrent: o serviço da conta ou, quando ele ainda teria de baixar, o servidor da casa.
sub chooseHelper(stream as object, ctx as object, ready as dynamic)
    if ctx.debrid = invalid then
        stream.detail = "Torrent" + Chr(10) + stream.detail
        return
    end if
    service = debridName(ctx.debrid.service)
    note = txt("Torrent pelo ") + service
    if ready <> invalid then
        stream.ready = ready[stream.torrent.hash] = true
        if stream.ready then
            note = txt("Pronto no ") + service
        else if ctx.torrents = "on" then
            stream.detail = "Torrent" + Chr(10) + stream.detail
            return
        else if ctx.debrid.service = "premiumize" then
            stream.warning = txt("Não está pronto no Premiumize")
        else
            note = txt("O ") + service + txt(" ainda precisa baixar")
        end if
    end if
    stream.service = service
    stream.detail = note + Chr(10) + stream.detail
end sub

' Tocam http(s) direto e, com um serviço ou servidor ligado, torrent; usenet, YouTube e links externos são contados e omitidos.
function slimStream(entry as dynamic, job as object, ctx as object) as dynamic
    if not isMap(entry) then return invalid
    url = toText(entry.url)
    torrent = invalid
    if isTorrent(entry) then
        torrent = slimTorrent(entry)
    else if not hasPrefix(url, "http://") and not hasPrefix(url, "https://") or not allowedFrom(job.base, url) then
        return invalid
    end if
    hints = {}
    if isMap(entry.behaviorHints) then hints = entry.behaviorHints
    headers = {}
    if isMap(hints.proxyHeaders) then headers = safeHeaders(hints.proxyHeaders.request)
    name = plainText(toText(entry.name, job.name))
    detail = plainText(toText(entry.title, toText(entry.description)))
    filename = toText(hints.filename)
    if torrent <> invalid then
        headers = {}
    end if
    haystack = LCase(name + " " + detail + " " + filename)
    quality = qualityOf(name + " " + filename)
    if quality = "" then quality = qualityOf(detail)
    warning = ""
    if not ctx.hevc and CreateObject("roRegex", "hevc|[xh]\.?265|2160p|\b4k\b", "").IsMatch(haystack) then warning = txt("HEVC/4K: esta TV pode não tocar")
    if warning = "" and not ctx.av1 and CreateObject("roRegex", "\bav1\b", "").IsMatch(haystack) then warning = txt("AV1: esta TV pode não tocar")
    if warning = "" and not ctx.dts and CreateObject("roRegex", "\bdts\b|dts-?hd|truehd", "").IsMatch(haystack) then warning = txt("DTS/TrueHD: pode ficar sem som")
    subtitles = []
    for each item in asList(entry.subtitles)
        if isMap(item) and toText(item.url) <> "" and allowedFrom(job.base, toText(item.url)) then subtitles.push({ url: toText(item.url), lang: toText(item.lang) })
    end for
    return {
        url: url, torrent: torrent, name: name, detail: detail, filename: filename, headers: headers, addon: job.name, warning: warning, quality: quality
        service: "", ready: false
        bingeGroup: toText(hints.bingeGroup), videoHash: toText(hints.videoHash), videoSize: toText(hints.videoSize), subtitles: subtitles
    }
end function

' ---- Preparação do player ----

function preparePlayback(params as object) as object
    stream = params.stream
    if stream.server <> invalid then
        opened = openServer(stream.server)
        if opened.problem <> invalid then return opened
        opened.subtitles.append(asList(params.subtitles))
        opened.subtitles = pickSubtitles(opened.subtitles)
        return opened
    end if
    if stream.channel <> invalid then return openTvChannel(stream.channel, toInt(params.skip))
    if stream.saved <> invalid then
        opened = openSaved(stream.saved)
        if opened.problem <> invalid then return opened
        stream.url = opened.url
    else if stream.torrent <> invalid then
        if stream.service <> "" then opened = openDebrid(stream, params.video) else opened = waitTorrent(stream, params.resume, params.about)
        if opened.problem <> invalid then return opened
        ' O endereço só existe agora; o nome do arquivo ajuda a achar o formato e a legenda certa.
        stream.url = opened.url
        if stream.filename = "" then stream.filename = opened.name
    end if
    ' A checagem do formato corre enquanto as legendas chegam.
    probe = invalid
    format = toText(stream.format)
    if format = "" then format = formatFromName(stream.url)
    if format = "" then format = formatFromName(stream.filename)
    if format = "" then probe = startProbe(stream)
    clock = CreateObject("roTimespan")
    exact = stream.videoHash <> "" or stream.filename <> ""
    found = []
    if params.subtitles = invalid then
        found = fetchSubtitles(params.type, params.id, stream, 5000)
    else
        ' As legendas gerais já vieram com a lista de fontes; as do arquivo exato têm pouco tempo para chegar.
        if exact then found = fetchSubtitles(params.type, params.id, stream, 2000)
        if found.count() = 0 then found = params.subtitles
    end if
    for each item in stream.subtitles
        found.push({ url: item.url, lang: item.lang, source: stream.addon })
    end for
    if probe <> invalid then format = finishProbe(probe, 4000 - clock.TotalMilliseconds())
    return { url: stream.url, format: format, subtitles: pickSubtitles(found) }
end function

function startProbe(stream as object) as dynamic
    port = CreateObject("roMessagePort")
    transfer = newTransfer(stream.url, port)
    for each name in stream.headers
        transfer.AddHeader(name, toText(stream.headers[name]))
    end for
    if not transfer.AsyncHead() then return invalid
    return { transfer: transfer, port: port }
end function

' other: a resposta quando o servidor não diz o formato.
function finishProbe(probe as object, timeoutMs as integer, other = "mp4" as string) as string
    if timeoutMs < 1 then timeoutMs = 1
    event = wait(timeoutMs, probe.port)
    if type(event) <> "roUrlEvent" then
        probe.transfer.AsyncCancel()
        return other
    end if
    headers = event.GetResponseHeaders()
    kind = LCase(toText(headers["content-type"]))
    disposition = LCase(toText(headers["content-disposition"]))
    if Instr(1, kind, "mpegurl") > 0 then return "hls"
    if Instr(1, kind, "dash+xml") > 0 then return "dash"
    if Instr(1, kind, "matroska") > 0 or Instr(1, kind, "webm") > 0 or Instr(1, disposition, ".mkv") > 0 then return "mkv"
    if Instr(1, kind, "video/mp4") > 0 then return "mp4"
    return other
end function

' stream invalid = legendas gerais do título. Devolve [{url, lang, source}].
function fetchSubtitles(kind as string, id as string, stream as dynamic, timeoutMs as integer) as object
    extra = []
    if stream <> invalid then
        if stream.videoHash <> "" then extra.push("videoHash=" + stream.videoHash.EncodeUriComponent())
        if stream.videoSize <> "" then extra.push("videoSize=" + stream.videoSize.EncodeUriComponent())
        if stream.filename <> "" then extra.push("filename=" + stream.filename.EncodeUriComponent())
    end if
    jobs = []
    public = "https://opensubtitles-v3.strem.io"
    for each manifest in loadManifests()
        if hasPrefix(manifest.url, public) then public = ""
        if addonSupports(manifest, "subtitles", kind, id) then
            jobs.push({ url: resourceUrl(manifest.url, "subtitles", kind, id, joinText(extra, "&")), name: manifest.name, base: manifest.url })
        end if
    end for
    if public <> "" and hasPrefix(id, "tt") and pref("openSubs") = true then
        jobs.push({ url: resourceUrl(public, "subtitles", kind, id, joinText(extra, "&")), name: "OpenSubtitles", base: public })
    end if
    ctx = { found: [] }
    getAll(jobs, timeoutMs, collectSubtitles, ctx)
    return ctx.found
end function

sub collectSubtitles(ctx as object, job as object, json as dynamic)
    if not isMap(json) then return
    for each item in asList(json.subtitles)
        if isMap(item) and hasPrefix(toText(item.url), "http") and allowedFrom(job.base, toText(item.url)) then ctx.found.push({ url: toText(item.url), lang: toText(item.lang), source: job.name })
    end for
end sub

' O menu da Roku fica inutilizável com centenas de faixas: até 4 por idioma, idiomas úteis primeiro.
function pickSubtitles(found as object) as object
    ordered = captionLanguages()
    groups = {}
    for each code in ordered
        groups[code] = []
    end for
    for each item in found
        given = LCase(item.lang)
        lang = langKey(given)
        if groups[lang] <> invalid then
            track = { TrackName: item.url, Language: lang, Description: item.source }
            ' Brasileiro antes de europeu quando o addon diferencia os dois.
            if given = "pob" or given = "pt-br" then
                track.Description = txt("Brasil - ") + item.source
                groups[lang].unshift(track)
            else
                groups[lang].push(track)
            end if
        end if
    end for
    tracks = []
    for each code in ordered
        for i = 0 to groups[code].count() - 1
            if i < 4 then tracks.push(groups[code][i])
        end for
    end for
    return tracks
end function
