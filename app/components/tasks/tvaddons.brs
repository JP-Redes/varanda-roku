' Canais ao vivo que vêm dos addons. Entram na TV ao vivo junto com os das listas, no mesmo formato, com o campo
' addon: { base, type, id, guide }. O endereço do vídeo só é pedido na hora de abrir: costuma durar pouco.

function isTvType(kind as string) as boolean
    kind = LCase(kind)
    return kind = "tv" or kind = "live" or kind = "iptv"
end function

' Os pedidos que trazem os canais de um addon. Um catálogo que só abre por gênero vira um pedido por gênero.
function tvJobs(manifest as object) as object
    jobs = []
    for each catalog in manifest.catalogs
        if isTvType(catalog.type) then
            if not catalog.needsExtra then
                jobs.push(tvJob(manifest, catalog, ""))
            else if catalog.needsGenre and not catalog.needsOtherThanGenre then
                for each genre in catalog.genres
                    jobs.push(tvJob(manifest, catalog, genre))
                end for
            end if
        end if
    end for
    return jobs
end function

function tvJob(manifest as object, catalog as object, genre as string, skip = 0 as integer) as object
    extra = []
    if genre <> "" then extra.push("genre=" + genre.EncodeUriComponent())
    if skip > 0 then extra.push("skip=" + skip.toStr())
    return { url: resourceUrl(manifest.url, "catalog", catalog.type, catalog.id, joinText(extra, "&")), manifest: manifest, catalog: catalog, genre: genre, skip: skip }
end function

function newTvList() as object
    known = {}
    known.SetModeCaseSensitive()
    return { list: [], known: known, next: [], failed: 0, full: false }
end function

' Uma página de canais. As seguintes ficam em ctx.next, até vir uma sem nada novo.
sub collectTv(ctx as object, job as object, json as dynamic)
    if not isMap(json) then
        ctx.failed = ctx.failed + 1
        return
    end if
    base = job.manifest.url
    metas = asList(json.metas)
    added = 0
    for each entry in metas
        meta = slimMeta(entry, job.catalog.type, base)
        if meta <> invalid then
            key = meta.type + "|" + meta.id
            if ctx.known[key] = invalid then
                if ctx.list.count() >= maxChannels() then
                    ctx.full = true
                    return
                end if
                ctx.known[key] = true
                added = added + 1
                group = job.genre
                if group = "" then group = toText(asList(entry.genres)[0], toText(asList(entry.genre)[0]))
                group = plainText(group).Trim()
                if group = "" then group = job.catalog.name
                logo = meta.logo
                if logo = "" then logo = meta.poster
                ctx.list.push({
                    name: meta.name, logo: logo, group: group, url: resourceUrl(base, "stream", meta.type, meta.id), agent: "", referer: "", guide: ""
                    addon: { base: base, type: meta.type, id: meta.id, guide: addonSupports(job.manifest, "meta", meta.type, meta.id) }
                })
            end if
        end if
    end for
    if added > 0 and job.catalog.canSkip then ctx.next.push(tvJob(job.manifest, job.catalog, job.genre, job.skip + metas.count()))
end sub

' { list, full, failed }. failed: alguma página não veio.
function downloadTv(jobs as object) as object
    ctx = newTvList()
    rounds = 0
    while jobs.count() > 0
        rounds = rounds + 1
        ctx.next = []
        getAll(jobs, 15000, collectTv, ctx)
        jobs = ctx.next
        if rounds = 30 or ctx.full then
            if jobs.count() > 0 then ctx.full = true
            exit while
        end if
    end while
    return { list: ctx.list, full: ctx.full, failed: ctx.failed > 0 }
end function

' Soma a result os canais dos addons. Os horários e os canais de um addon mudam mais do que os de uma lista: valem uma hora.
sub addTvAddons(result as object, fresh as boolean)
    for each manifest in loadManifests()
        jobs = []
        if manifest.url <> jellyfinBase() then jobs = tvJobs(manifest)
        if jobs.count() > 0 then
            key = "canais1|" + manifest.url
            saved = cacheRead(key)
            entry = invalid
            if saved <> invalid and not fresh and cacheAge(saved) < 3600 then
                entry = saved.value
            else
                entry = downloadTv(jobs)
                if not entry.failed then
                    cacheWrite(key, entry, 1209600)
                else
                    if entry.list.count() = 0 then result.failed = result.failed + 1
                    ' Pela metade, a cópia antiga serve melhor.
                    if saved <> invalid and asList(saved.value.list).count() > entry.list.count() then entry = saved.value
                end if
            end if
            addSource(result, manifest.name, toText(manifest.logo), entry.list, entry.failed and entry.list.count() = 0)
            if entry.full = true then result.full = true
        end if
    end for
end sub

' ---- Programação ----

function tvGuideUrl(channel as object) as string
    if not isMap(channel.addon) or channel.addon.guide <> true then return ""
    return resourceUrl(channel.addon.base, "meta", channel.addon.type, channel.addon.id)
end function

sub collectTvGuide(ctx as object, job as object, json as dynamic)
    list = tvPrograms(json)
    if list.count() > 0 then ctx.programs[job.key] = list
end sub

' O addon manda os programas como se fossem os episódios do canal.
function tvPrograms(json as dynamic) as object
    list = []
    if not isMap(json) or not isMap(json.meta) then return list
    for each entry in asList(json.meta.videos)
        if isMap(entry) then
            start = isoTime(toText(entry.startTime, toText(entry.released)))
            title = plainText(toText(entry.title, toText(entry.name)))
            if start > 0 and title <> "" then list.push({ title: title, start: start, stop: isoTime(toText(entry.endTime)), about: Left(plainText(toText(entry.overview, toText(entry.description))), 300) })
        end if
    end for
    list.SortBy("start")
    kept = []
    for i = 0 to list.count() - 1
        ' Sem a hora do fim, vale o começo do próximo.
        if list[i].stop = 0 and i < list.count() - 1 then list[i].stop = list[i + 1].start
        if list[i].stop > list[i].start then kept.push(list[i])
    end for
    return kept
end function

' "2026-01-31T21:00:00.000Z" ou com fuso, "-03:00". 0 se não for uma data.
function isoTime(text as string) as integer
    found = CreateObject("roRegex", "^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.\d+)?(Z|[+-]\d\d:?\d\d)$", "").Match(text)
    if found.count() < 8 then return 0
    offset = 0
    if found[7] <> "Z" then
        zone = found[7].Replace(":", "")
        offset = Mid(zone, 2, 2).toInt() * 3600 + Mid(zone, 4, 2).toInt() * 60
        if Left(zone, 1) = "-" then offset = -offset
    end if
    return guideTime(found[1] + found[2] + found[3] + found[4] + found[5] + found[6], offset)
end function

' ---- Abrir um canal ----

sub collectTvStreams(ctx as object, job as object, json as dynamic)
    if not isMap(json) then return
    ctx.answered = true
    for each entry in asList(json.streams)
        stream = slimStream(entry, job, ctx)
        if stream <> invalid and stream.torrent = invalid then ctx.streams.push(stream)
    end for
end sub

' As que a TV deve tocar primeiro, da que mais combina para a que menos; depois as duvidosas.
function tvOrder(streams as object) as object
    want = { quality: "", voice: "" }
    good = []
    doubtful = []
    for each stream in streams
        if stream.warning <> "" then doubtful.push(stream) else good.push(stream)
    end for
    order = []
    while good.count() > 0
        best = 0
        for i = 1 to good.count() - 1
            if streamScore(good[i], want) > streamScore(good[best], want) then best = i
        end for
        order.push(good[best])
        good.Delete(best)
    end while
    order.append(doubtful)
    return order
end function

' skip: quantas fontes já falharam. more: ainda há outra depois desta.
function openTvChannel(channel as object, skip as integer) as object
    ctx = deviceLimits()
    ctx.append({ streams: [], answered: false })
    jobs = []
    for each manifest in loadManifests()
        if manifest.url <> jellyfinBase() and addonSupports(manifest, "stream", channel.type, channel.id) then
            job = { url: resourceUrl(manifest.url, "stream", channel.type, channel.id), name: manifest.name, base: manifest.url }
            if manifest.url = channel.base then jobs.unshift(job) else jobs.push(job)
        end if
    end for
    getAll(jobs, 15000, collectTvStreams, ctx)
    order = tvOrder(ctx.streams)
    print "[tv] fontes do canal="; order.count(); " tentativa="; skip + 1
    if skip >= order.count() then
        if not ctx.answered then return { problem: txt("O addon deste canal não respondeu. Tente de novo.") }
        if order.count() > 0 then return { problem: txt("Nenhuma das fontes deste canal abriu. Ele pode estar fora do ar.") }
        return { problem: txt("O addon não tem um vídeo que a Roku toque para este canal agora.") }
    end if
    stream = order[skip]
    stream.url = liveUrl(stream.url)
    format = formatFromName(stream.url)
    if format = "" then format = formatFromName(stream.filename)
    if format = "" then
        ' Sem extensão nem resposta clara, um canal quase sempre é HLS.
        format = "hls"
        probe = startProbe(stream)
        if probe <> invalid then format = finishProbe(probe, 4000, "hls")
    end if
    return { url: stream.url, format: format, headers: stream.headers, subtitles: [], more: skip + 1 < order.count() }
end function
