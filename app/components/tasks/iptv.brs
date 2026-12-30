' Canais de listas M3U e de painéis Xtream. Listas grandes são lidas do disco aos pedaços, sem caber inteiras na memória.

function maxChannels() as integer
    return 5000
end function

function channelsKey(url as string) as string
    return "iptv2|" + url
end function

' { list: [{ name, logo, group, url, agent, referer, guide }], failed, full, sources }
' addons: junta os canais dos addons. sources: de onde eles vêm, { name, icon, count, failed }; channel.source é a posição nela.
function loadChannels(fresh as boolean, addons = true as boolean) as object
    result = { list: [], failed: 0, full: false, sources: [] }
    for each url in iptvLists()
        saved = cacheRead(channelsKey(url))
        entry = invalid
        if saved <> invalid and not fresh and cacheAge(saved) < 43200 then
            entry = saved.value
        else
            entry = panelChannels(url)
            if entry = invalid then entry = downloadChannels(url)
            if entry <> invalid then
                cacheWrite(channelsKey(url), entry, 1209600)
                cacheWrite("guides1|" + url, entry.guides, 1209600)
            else
                result.failed = result.failed + 1
                ' Sem resposta agora: a cópia antiga ainda serve.
                if saved <> invalid then entry = saved.value
            end if
        end if
        list = []
        if entry <> invalid then
            list = entry.list
            if entry.full = true then result.full = true
        end if
        addSource(result, hostOf(url), "pkg:/images/sv_iptv.png", list, entry = invalid)
    end for
    if addons then addTvAddons(result, fresh)
    print "[tv] canais="; result.list.count(); " listas sem resposta="; result.failed
    return result
end function

function downloadChannels(url as string) as dynamic
    path = freshPath("tmp:/lista_")
    state = newParser(url)
    if downloadTo(url, path, 60000, 100000000) then readChannels(path, state)
    CreateObject("roFileSystem").Delete(path)
    ' Uma página de erro não é uma lista.
    if not state.valid then return invalid
    return { list: state.list, full: state.full, guides: state.guides }
end function

' ---- Painel Xtream ----
' Pede só os canais ao vivo: a lista M3U do mesmo painel traria junto milhares de filmes.

function panelChannels(url as string) as dynamic
    panel = xtreamOf(url)
    if panel = invalid then return invalid
    groups = {}
    for each entry in asList(getJson(panelUrl(panel, "get_live_categories"), 20000))
        if isMap(entry) then groups[toText(entry.category_id)] = plainText(toText(entry.category_name))
    end for
    path = freshPath("tmp:/canais_")
    state = newParser(panel.base)
    if downloadTo(panelUrl(panel, "get_live_streams"), path, 60000, 100000000) then readStreams(path, panel, groups, state)
    CreateObject("roFileSystem").Delete(path)
    if state.list.count() = 0 then return invalid
    return { list: state.list, full: state.full, guides: [] }
end function

sub readStreams(path as string, panel as object, groups as object, state as object)
    info = CreateObject("roFileSystem").Stat(path)
    if not isMap(info) or info.size = invalid then return
    total = info.size
    size = 262144
    at = 0
    while at < total and not state.full
        bytes = CreateObject("roByteArray")
        bytes.ReadFile(path, at, size)
        count = bytes.count()
        if count = 0 then exit while
        if at + count < total then
            ' Corta entre dois canais: "},{".
            count = 0
            for i = bytes.count() - 1 to 2 step -1
                if bytes[i] = 123 and bytes[i - 1] = 44 and bytes[i - 2] = 125 then
                    count = i
                    exit for
                end if
            end for
            if count = 0 then exit while
            bytes = CreateObject("roByteArray")
            bytes.ReadFile(path, at, count)
        end if
        parseStreams(bytes.ToAsciiString(), panel, groups, state)
        at = at + count
    end while
end sub

sub parseStreams(text as string, panel as object, groups as object, state as object)
    text = text.Trim()
    if Left(text, 1) = "[" then text = Mid(text, 2)
    if Right(text, 1) = "," or Right(text, 1) = "]" then text = Left(text, Len(text) - 1)
    for each entry in asList(ParseJson("[" + text + "]", "i"))
        id = ""
        if isMap(entry) then id = toText(entry.stream_id)
        if id <> "" and (entry.stream_type = invalid or toText(entry.stream_type) = "live") then
            if state.list.count() >= maxChannels() then
                state.full = true
                return
            end if
            logo = imageFrom(state.base, entry.stream_icon)
            name = plainText(toText(entry.name))
            if name = "" then name = txt("Canal ") + id
            group = toText(groups[toText(entry.category_id)])
            if group = "" then group = txt("Outros")
            state.list.push({ name: name, logo: logo, group: group, url: panel.base + "/live/" + panel.user.EncodeUriComponent() + "/" + panel.pass.EncodeUriComponent() + "/" + id + ".m3u8", agent: "", referer: "", guide: toText(entry.epg_channel_id) })
        end if
    end for
end sub

sub readChannels(path as string, state as object)
    info = CreateObject("roFileSystem").Stat(path)
    if not isMap(info) or info.size = invalid then return
    total = info.size
    step_ = 262144
    at = 0
    while at < total and not state.full
        bytes = CreateObject("roByteArray")
        bytes.ReadFile(path, at, step_)
        count = bytes.count()
        if count = 0 then exit while
        ' Corta no fim de uma linha: o pedaço seguinte começa numa linha inteira.
        if at + count < total then
            while count > 0 and bytes[count - 1] <> 10
                count = count - 1
            end while
            if count = 0 then exit while
            bytes = CreateObject("roByteArray")
            bytes.ReadFile(path, at, count)
        end if
        parseChannels(bytes.ToAsciiString(), state)
        at = at + count
    end while
end sub

' base: o endereço da lista. Ela não pode apontar canais, logos e guias para dentro da casa, a menos que venha de lá.
function newParser(base = "" as string) as object
    return { list: [], valid: false, full: false, pending: invalid, guides: [], base: base }
end function

sub parseChannels(text as string, state as object)
    for each raw in text.Split(Chr(10))
        line = raw.Trim()
        if line = "" then
            ' linha vazia
        else if Left(line, 1) <> "#" then
            if state.pending <> invalid then
                channel = state.pending
                state.pending = invalid
                if isLiveLink(line) and imageFrom(state.base, line) <> "" then
                    if state.list.count() >= maxChannels() then
                        state.full = true
                        return
                    end if
                    channel.url = line
                    state.list.push(channel)
                end if
            end if
        else if hasPrefix(line, "#EXTINF") then
            state.valid = true
            state.pending = channelInfo(line, state.base)
        else if hasPrefix(line, "#EXTM3U") or hasPrefix(line, Chr(65279) + "#EXTM3U") then
            state.valid = true
            address = attributeOf(line, "url-tvg")
            if address = "" then address = attributeOf(line, "x-tvg-url")
            for each part in address.Split(",")
                if allowedFrom(state.base, part.Trim()) and hasPrefix(part.Trim(), "http") and state.guides.count() < 2 then state.guides.push(part.Trim())
            end for
        else if state.pending <> invalid then
            if hasPrefix(line, "#EXTGRP:") and state.pending.group = txt("Outros") then
                state.pending.group = plainText(Mid(line, 9).Trim())
            else if hasPrefix(line, "#EXTVLCOPT:http-user-agent=") then
                state.pending.agent = Mid(line, 28).Trim()
            else if hasPrefix(line, "#EXTVLCOPT:http-referrer=") then
                state.pending.referer = Mid(line, 26).Trim()
            end if
        end if
    end for
end sub

' Listas de painéis misturam canais com milhares de filmes e episódios em arquivo.
function isLiveLink(url as string) as boolean
    if not hasPrefix(url, "http://") and not hasPrefix(url, "https://") then return false
    if Instr(1, url, "/movie/") > 0 or Instr(1, url, "/series/") > 0 then return false
    path = LCase(splitQuery(url).path)
    ending = Right(path, 4)
    return ending <> ".mp4" and ending <> ".mkv" and ending <> ".avi"
end function

function channelInfo(line as string, base as string) as object
    ' O nome vem depois da vírgula que segue o último atributo entre aspas.
    from = 1
    last = 0
    while true
        at = Instr(from, line, Chr(34))
        if at = 0 then exit while
        last = at
        from = at + 1
    end while
    comma = Instr(last + 1, line, ",")
    name = ""
    if comma > 0 then name = plainText(Mid(line, comma + 1).Trim())
    if name = "" then name = plainText(attributeOf(line, "tvg-name"))
    if name = "" then name = txt("Canal sem nome")
    group = plainText(attributeOf(line, "group-title").Split(";")[0].Trim())
    if group = "" then group = txt("Outros")
    return { name: name, logo: imageFrom(base, attributeOf(line, "tvg-logo")), group: group, url: "", agent: attributeOf(line, "http-user-agent"), referer: attributeOf(line, "http-referrer"), guide: attributeOf(line, "tvg-id") }
end function

function attributeOf(line as string, name as string) as string
    mark = name + "=" + Chr(34)
    at = Instr(1, line, mark)
    if at = 0 then return ""
    start = at + Len(mark)
    finish = Instr(start, line, Chr(34))
    if finish = 0 then return ""
    return Mid(line, start, finish - start)
end function
