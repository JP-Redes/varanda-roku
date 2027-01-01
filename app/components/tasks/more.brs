' Elenco, coleção, trailer e títulos do mesmo gênero, a partir dos catálogos públicos já usados pelo app.

function trailerOf(meta as object) as string
    first = ""
    for each entry in asList(meta.trailerStreams)
        if isMap(entry) and goodTrailer(toText(entry.ytId)) then
            if isDubbed(toText(entry.title)) then return toText(entry.ytId)
            if first = "" then first = toText(entry.ytId)
        end if
    end for
    if first <> "" then return first
    for each entry in asList(meta.trailers)
        if isMap(entry) and goodTrailer(toText(entry.source)) then return toText(entry.source)
    end for
    return ""
end function

' Alguns addons mandam o trailer como um vídeo comum, que toca aqui mesmo.
function clipOf(meta as object) as string
    first = ""
    for each entry in asList(meta.trailerStreams)
        if isMap(entry) and hasPrefix(toText(entry.url), "https://") then
            if isDubbed(toText(entry.title, toText(entry.name))) then return toText(entry.url)
            if first = "" then first = toText(entry.url)
        end if
    end for
    return first
end function

' O nome do trailer diz se ele foi dublado no idioma do app.
function isDubbed(title as string) as boolean
    words = {
        pt: "dublad", es: "doblad|latino|castellano", fr: "vf\b|fran[cç]ais", de: "deutsch|german", it: "italiano|doppiat"
        pl: "dubbing|polski", nl: "nederlands", ro: "dublat|rom[âa]n", cs: "dabing|[čc]esk", hu: "szinkron|magyar"
    }
    wanted = words[appLanguage()]
    return wanted <> invalid and CreateObject("roRegex", wanted, "i").IsMatch(title)
end function

function goodTrailer(id as string) as boolean
    return CreateObject("roRegex", "^[A-Za-z0-9_-]{11}$", "").IsMatch(id)
end function

sub addExtras(detail as object, meta as object)
    ' O trailer em português vem antes do original.
    trailer = trailerOf(meta)
    if trailer <> "" then detail.trailer = trailer
    if clipOf(meta) <> "" then detail.clip = clipOf(meta)
    if isMap(meta.app_extras) then
        for each entry in asList(meta.app_extras.cast)
            if isMap(entry) and toText(entry.name) <> "" and toText(entry.photo) <> "" and detail.people.count() < 14 then
                detail.people.push({ name: plainText(toText(entry.name)), role: plainText(toText(entry.character)), photo: toText(entry.photo) })
            end if
        end for
    end if
    ' A coleção chega como links para outros títulos, com o nome dela no lugar da categoria.
    for each entry in asList(meta.links)
        if isMap(entry) and detail.group.count() < 12 then
            found = CreateObject("roRegex", "/detail/movie/(tmdb:\d+)$", "").Match(toText(entry.url))
            if found.count() = 2 then
                detail.group.push(found[1])
                detail.groupName = plainText(toText(entry.category))
            end if
        end if
    end for
end sub

' Entrega as fileiras em m.top.row: primeiro a coleção, depois o gênero.
sub runMore(params as object)
    meta = params.meta
    shown = {}
    shown[meta.id] = true
    if params.group.count() > 0 then
        jobs = []
        for each id in params.group
            jobs.push({ url: resourceUrl(metaBase(), "meta", "movie", id) })
        end for
        ctx = { items: [] }
        getAll(jobs, 10000, collectMember, ctx)
        ctx.items.SortBy("order")
        sendRow(params.groupName.Replace(":", ""), ctx.items, shown)
    end if
    if meta.type <> "movie" and meta.type <> "series" then return
    keys = asList(meta.keys)
    jobs = []
    for i = 0 to keys.count() - 1
        if i < 2 then jobs.push({ url: resourceUrl("https://v3-cinemeta.strem.io", "catalog", meta.type, "top", "genre=" + titleCase(keys[i]).EncodeUriComponent()), type: meta.type })
    end for
    if jobs.count() = 0 then return
    ctx = { items: [], known: {}, keys: keys }
    getAll(jobs, 10000, collectAlike, ctx)
    ctx.items.SortBy("order")
    sendRow(txt("Títulos parecidos"), ctx.items, shown)
end sub

' O mesmo a partir do player, que nem sempre tem os gêneros e a coleção do título.
sub runSimilar(meta as object)
    detail = fetchDetail(meta)
    if detail.ok = true then
        runMore({ meta: detail.meta, group: detail.group, groupName: detail.groupName })
    else
        runMore({ meta: meta, group: [], groupName: "" })
    end if
end sub

function titleCase(text as string) as string
    out = ""
    upper = true
    for i = 1 to Len(text)
        letter = Mid(text, i, 1)
        if upper then letter = UCase(letter)
        upper = letter = "-" or letter = " "
        out = out + letter
    end for
    return out
end function

sub collectMember(ctx as object, job as object, json as dynamic)
    if not isMap(json) or not isMap(json.meta) then return
    id = toText(json.meta.imdb_id)
    item = slimMeta(json.meta, "movie")
    if item = invalid or not hasPrefix(id, "tt") then return
    item.id = id
    item.background = smallImage(item.background, "w1280")
    item.logo = smallImage(item.logo, "w500")
    ctx.items.push({ order: toText(json.meta.released, "9"), meta: item })
end sub

' Quanto mais gêneros em comum, antes aparece; no empate vale a popularidade, que é a ordem do catálogo.
sub collectAlike(ctx as object, job as object, json as dynamic)
    place = 0
    for each item in itemsFrom(json, job.type)
        place = place + 1
        if ctx.known[item.id] = invalid then
            ctx.known[item.id] = true
            common = 0
            for each key in item.keys
                for each wanted in ctx.keys
                    if key = wanted then common = common + 1
                end for
            end for
            ctx.items.push({ order: 10000 - common * 1000 + place, meta: item })
        end if
    end for
end sub

sub sendRow(title as string, items as object, shown as object)
    row = CreateObject("roSGNode", "ContentNode")
    row.title = title
    for each entry in items
        if shown[entry.meta.id] = invalid and row.getChildCount() < 20 then
            shown[entry.meta.id] = true
            row.appendChild(metaNode(entry.meta))
        end if
    end for
    if row.getChildCount() > 0 then m.top.row = row
end sub

' Filmes e séries de uma pessoa: a busca do Cinemeta também procura pelo elenco. Devolve quantas fileiras vieram, ou -1 sem resposta.
function runPerson(name as string) as integer
    jobs = []
    for each kind in ["movie", "series"]
        jobs.push({ url: resourceUrl("https://v3-cinemeta.strem.io", "catalog", kind, "top", "search=" + name.EncodeUriComponent()), type: kind })
    end for
    ctx = { movie: [], series: [], failed: 0, name: LCase(name) }
    getAll(jobs, 12000, collectPerson, ctx)
    if ctx.failed = 2 then return -1
    shown = 0
    for each pair in [["movie", txt("Filmes")], ["series", txt("Séries")]]
        if ctx[pair[0]].count() > 0 then
            sendRow(pair[1], ctx[pair[0]], {})
            shown = shown + 1
        end if
    end for
    return shown
end function

sub collectPerson(ctx as object, job as object, json as dynamic)
    if json = invalid then ctx.failed = ctx.failed + 1
    for each item in itemsFrom(json, job.type)
        ' Documentários sobre a pessoa levam o nome dela no título; aqui interessa o trabalho dela.
        if Instr(1, LCase(item.name), ctx.name) = 0 then ctx[job.type].push({ meta: item })
    end for
end sub

' O trailer toca no app YouTube da própria Roku, que substitui o Varanda na tela.
function openTrailer(id as string) as boolean
    if not goodTrailer(id) then return false
    manager = CreateObject("roAppManager")
    if manager = invalid or not manager.IsAppInstalled("837", "") then return false
    manager.LaunchApp("837", "", { contentId: id, mediaType: "movie" })
    return true
end function
