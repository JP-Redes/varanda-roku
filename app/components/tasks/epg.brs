' Guia de programação: pelo painel Xtream ou pelo addon, canal a canal, ou por um arquivo XMLTV, lido aos pedaços.
' Um programa é { title, start, stop, about }, com as horas em segundos.

' Programas dos canais pedidos: { programs: { endereço do canal: [programas] } }.
function channelGuide(channels as object) as object
    ctx = { programs: {} }
    ctx.programs.SetModeCaseSensitive()
    jobs = []
    for each channel in channels
        panel = panelOf(channel.url)
        if panel <> invalid then
            jobs.push({ url: panelUrl(panel, "get_short_epg", "&stream_id=" + panel.stream + "&limit=16"), key: channel.url })
        end if
    end for
    if jobs.count() > 0 then getAll(jobs, 8000, collectShort, ctx)
    jobs = []
    for each channel in channels
        address = tvGuideUrl(channel)
        if address <> "" then jobs.push({ url: address, key: channel.url })
    end for
    if jobs.count() > 0 then getAll(jobs, 8000, collectTvGuide, ctx)
    shards = {}
    sources = invalid
    for each channel in channels
        ' Os endereços dos guias só interessam se o painel não respondeu por algum canal.
        if sources = invalid and ctx.programs[channel.url] = invalid then sources = guideSources()
        if ctx.programs[channel.url] = invalid then ctx.programs[channel.url] = storedPrograms(sources, channel, shards)
    end for
    return ctx
end function

sub collectShort(ctx as object, job as object, json as dynamic)
    list = shortPrograms(json)
    if list.count() > 0 then ctx.programs[job.key] = list
end sub

' Resposta do painel: título e descrição vêm em base64.
function shortPrograms(json as dynamic) as object
    list = []
    if not isMap(json) then return list
    for each entry in asList(json.epg_listings)
        if isMap(entry) then
            start = toInt(entry.start_timestamp)
            finish = toInt(entry.stop_timestamp)
            if start > 0 and finish > start then list.push({ title: plainText(fromBase64(entry.title)), start: start, stop: finish, about: Left(plainText(fromBase64(entry.description)), 300) })
        end if
    end for
    list.SortBy("start")
    return list
end function

function fromBase64(value as dynamic) as string
    text = toText(value)
    if text = "" then return ""
    bytes = CreateObject("roByteArray")
    bytes.FromBase64String(text)
    return bytes.ToAsciiString().Trim()
end function

' ---- XMLTV ----

' O endereço informado pela pessoa e os que as listas anunciam.
function guideSources() as object
    sources = []
    own = toText(storeRead("iptvGuide", ""))
    if own <> "" then sources.push(own)
    for each url in iptvLists()
        for each address in listGuides(url)
            known = false
            for each other in sources
                if other = address then known = true
            end for
            if not known then sources.push(address)
        end for
    end for
    return sources
end function

' Os guias que uma lista anuncia ficam também à parte: reler 5000 canais a cada consulta atrasaria "No ar".
function listGuides(url as string) as object
    saved = cacheRead("guides1|" + url)
    if saved <> invalid then return asList(saved.value)
    saved = cacheRead(channelsKey(url))
    if saved = invalid then return []
    cacheWrite("guides1|" + url, asList(saved.value.guides), 1209600)
    return asList(saved.value.guides)
end function

' Baixa os guias com mais de seis horas. { programs, failed }
function refreshGuide(fresh as boolean) as object
    result = { programs: 0, failed: 0 }
    wanted = invalid
    for each url in guideSources()
        saved = cacheRead("epg1|" + url)
        if saved <> invalid and not fresh and cacheAge(saved) < 21600 then
            result.programs = result.programs + toInt(saved.value.total)
        else
            if wanted = invalid then wanted = wantedChannels()
            total = downloadGuide(url, wanted)
            if total < 0 then result.failed = result.failed + 1 else result.programs = result.programs + total
        end if
    end for
    print "[guia] programas="; result.programs; " sem resposta="; result.failed
    return result
end function

' Só interessa a programação dos canais da pessoa: o arquivo costuma trazer milhares de outros.
function wantedChannels() as object
    wanted = { ids: {}, names: {} }
    for each url in iptvLists()
        saved = cacheRead(channelsKey(url))
        if saved <> invalid then
            for each channel in asList(saved.value.list)
                if toText(channel.guide) <> "" then wanted.ids[LCase(channel.guide)] = true
                name = plainName(channel.name)
                if name <> "" then wanted.names[name] = true
            end for
        end if
    end for
    return wanted
end function

' "Canal A (1080p) FHD" e "canal a" são o mesmo canal.
function plainName(name as string) as string
    if m.nameRule = invalid then m.nameRule = CreateObject("roRegex", "\([^)]*\)|\[[^\]]*\]|\b(hd|fhd|uhd|sd|4k|h265|hevc)\b|[\s\-_.:|]+", "i")
    return LCase(m.nameRule.ReplaceAll(name, ""))
end function

' Quantos programas serviram, ou -1 sem um guia válido.
function downloadGuide(url as string, wanted as object) as integer
    path = freshPath("cachefs:/guia_")
    files = CreateObject("roFileSystem")
    addresses = [url]
    ' A Roku não abre .gz; quem publica assim quase sempre publica também sem compactar.
    if LCase(Right(splitQuery(url).path, 3)) = ".gz" then
        parts = splitQuery(url)
        addresses = [Left(parts.path, Len(parts.path) - 3) + parts.query, url]
    end if
    total = -1
    for each address in addresses
        if total < 0 and downloadTo(address, path, 90000, 300000000) then
            state = newGuide(wanted, nowSeconds())
            readGuide(path, state)
            if state.valid then
                saveGuide(url, state)
                total = state.total
            end if
        end if
        files.Delete(path)
    end for
    return total
end function

function newGuide(wanted as object, now as integer) as object
    return { wanted: wanted, from: now - 7200, until: now + 72000, zones: {}, aliases: {}, found: {}, total: 0, valid: false }
end function

sub readGuide(path as string, state as object)
    info = CreateObject("roFileSystem").Stat(path)
    if not isMap(info) or info.size = invalid then return
    total = info.size
    size = 262144
    at = 0
    while at < total and state.total < 15000
        bytes = CreateObject("roByteArray")
        bytes.ReadFile(path, at, size)
        count = bytes.count()
        if count = 0 then exit while
        if at = 0 and count > 1 and bytes[0] = 31 and bytes[1] = 139 then return
        ' Corta no começo de um programa ou canal: o pedaço seguinte começa num elemento inteiro.
        if at + count < total then
            count = lastElement(bytes)
            if count <= 0 then exit while
            bytes = CreateObject("roByteArray")
            bytes.ReadFile(path, at, count)
        end if
        parseGuide(bytes.ToAsciiString(), state)
        at = at + count
    end while
end sub

' Posição do último "<programme" ou "<channel" do pedaço.
function lastElement(bytes as object) as integer
    for i = bytes.count() - 4 to 1 step -1
        if bytes[i] = 60 then
            if (bytes[i + 1] = 112 and bytes[i + 2] = 114) or (bytes[i + 1] = 99 and bytes[i + 2] = 104) then return i
        end if
    end for
    return 0
end function

sub parseGuide(text as string, state as object)
    if Instr(1, text, "<tv") > 0 or Instr(1, text, "<programme") > 0 then state.valid = true
    pieces = text.Split("<programme ")
    ' Os canais vêm antes dos programas.
    if Instr(1, pieces[0], "<channel ") > 0 then readGuideChannels(pieces[0], state)
    for i = 1 to pieces.count() - 1
        piece = pieces[i]
        id = LCase(unescapeXml(attributeOf(piece, "channel")))
        if state.wanted.ids[id] = true or state.aliases[id] <> invalid then
            start = attributeOf(piece, "start")
            finish = attributeOf(piece, "stop")
            zone = guideZone(Mid(start, 15).Trim(), state)
            if finish > zone.low and start < zone.high then
                program = { title: elementText(piece, "title"), start: guideTime(start, zone.offset), stop: guideTime(finish, zone.offset), about: Left(elementText(piece, "desc"), 200) }
                if state.found[id] = invalid then state.found[id] = []
                state.found[id].push(program)
                state.total = state.total + 1
            end if
        end if
        if Instr(1, piece, "<channel ") > 0 then readGuideChannels(piece, state)
    end for
end sub

sub readGuideChannels(text as string, state as object)
    pieces = text.Split("<channel ")
    for i = 1 to pieces.count() - 1
        id = LCase(unescapeXml(attributeOf(pieces[i], "id")))
        if id <> "" then
            for each part in pieces[i].Split("<display-name")
                close = Instr(1, part, "</display-name>")
                if close > 0 then
                    name = plainName(unescapeXml(Mid(part, Instr(1, part, ">") + 1, close - Instr(1, part, ">") - 1)))
                    if name <> "" and state.wanted.names[name] = true then state.aliases[id] = name
                end if
            end for
        end if
    end for
end sub

' As horas do arquivo são comparadas como texto: converter dezenas de milhares delas levaria minutos.
function guideZone(raw as string, state as object) as object
    zone = state.zones["z" + raw]
    if zone <> invalid then return zone
    offset = 0
    found = CreateObject("roRegex", "^([+-])(\d\d):?(\d\d)", "").Match(raw)
    if found.count() = 4 then
        offset = found[2].toInt() * 3600 + found[3].toInt() * 60
        if found[1] = "-" then offset = -offset
    end if
    zone = { offset: offset, low: guideStamp(state.from + offset), high: guideStamp(state.until + offset) }
    state.zones["z" + raw] = zone
    return zone
end function

function guideStamp(seconds as integer) as string
    date = CreateObject("roDateTime")
    date.FromSeconds(seconds)
    return Left(date.ToISOString().Replace("-", "").Replace("T", "").Replace(":", ""), 14)
end function

function guideTime(raw as string, offset as integer) as integer
    text = Left(raw + "00000000000000", 14)
    date = CreateObject("roDateTime")
    date.FromISO8601String(Left(text, 4) + "-" + Mid(text, 5, 2) + "-" + Mid(text, 7, 2) + "T" + Mid(text, 9, 2) + ":" + Mid(text, 11, 2) + ":" + Mid(text, 13, 2) + "Z")
    return date.AsSeconds() - offset
end function

function elementText(piece as string, name as string) as string
    at = Instr(1, piece, "<" + name)
    if at = 0 then return ""
    from = Instr(at, piece, ">") + 1
    finish = Instr(from, piece, "</" + name + ">")
    if finish = 0 then return ""
    return plainText(unescapeXml(Mid(piece, from, finish - from)).Trim())
end function

function unescapeXml(text as string) as string
    if hasPrefix(text, "<![CDATA[") then text = Mid(text, 10).Replace("]]>", "")
    if Instr(1, text, "&") = 0 then return text
    text = text.Replace("&lt;", "<").Replace("&gt;", ">").Replace("&quot;", Chr(34)).Replace("&apos;", "'").Replace("&#39;", "'")
    return text.Replace("&amp;", "&")
end function

' ---- Guia guardado ----
' Dividido em 16 partes: a grade abre poucas de cada vez.

function guideShard(id as string) as string
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(id)
    total = 0
    for each value in bytes
        total = total + value
    end for
    return (total mod 16).toStr()
end function

sub saveGuide(url as string, state as object)
    shards = {}
    for i = 0 to 15
        shards[i.toStr()] = {}
    end for
    for each id in state.found
        list = state.found[id]
        list.SortBy("start")
        shards[guideShard(id)][id] = list
        ' O mesmo canal, achado pelo nome.
        name = state.aliases[id]
        if name <> invalid then shards[guideShard("nome:" + name)]["nome:" + name] = list
    end for
    for each part in shards
        cacheWrite("epg1|" + url + "|" + part, shards[part], 86400)
    end for
    cacheWrite("epg1|" + url, { total: state.total }, 86400)
end sub

function storedPrograms(sources as object, channel as object, shards as object) as object
    for each url in sources
        for each id in [LCase(toText(channel.guide)), "nome:" + plainName(channel.name)]
            if id <> "" and id <> "nome:" then
                key = url + "|" + guideShard(id)
                if shards[key] = invalid then
                    saved = cacheRead("epg1|" + key)
                    shards[key] = {}
                    if saved <> invalid then shards[key] = saved.value
                end if
                if shards[key][id] <> invalid then return shards[key][id]
            end if
        end for
    end for
    return []
end function
