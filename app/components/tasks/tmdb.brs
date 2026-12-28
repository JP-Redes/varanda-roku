' Textos em português do addon comunitário do TMDB. Só troca textos e imagens:
' ids, temporadas e episódios continuam os do addon de origem, para fontes e progresso não mudarem.
function portugueseUrl(kind as string, id as string) as string
    if storeRead("ptTexts", true) <> true then return ""
    if not hasPrefix(id, "tt") or (kind <> "movie" and kind <> "series") then return ""
    return resourceUrl(metaBase(), "meta", kind, id)
end function

function portugueseTexts(json as dynamic) as dynamic
    if not isMap(json) or not isMap(json.meta) then return invalid
    meta = json.meta
    genres = []
    for each genre in asList(meta.genres)
        genres.push(genreName(toText(genre)))
    end for
    return {
        name: plainText(toText(meta.name)), description: plainText(toText(meta.description)), genres: joinText(genres, ", ", 3)
        logo: smallImage(toText(meta.logo), "w500"), background: smallImage(toText(meta.background), "w1280")
    }
end function

function smallImage(url as string, size as string) as string
    return url.Replace("/t/p/original/", "/t/p/" + size + "/")
end function

function withTexts(meta as object, texts as dynamic) as object
    if texts = invalid then return meta
    for each field in ["name", "description", "genres", "logo", "background"]
        if toText(texts[field]) <> "" then meta[field] = texts[field]
    end for
    return meta
end function

sub translateVideos(videos as object, json as dynamic)
    if not isMap(json) or not isMap(json.meta) then return
    known = {}
    for each entry in asList(json.meta.videos)
        if isMap(entry) then known[toInt(entry.season).toStr() + ":" + toInt(entry.episode).toStr()] = entry
    end for
    generic = CreateObject("roRegex", "^epis.{1,3}dio \d+$", "i")
    for each video in videos
        entry = known[video.season.toStr() + ":" + video.episode.toStr()]
        if entry <> invalid then
            name = plainText(toText(entry.name))
            if name <> "" and not generic.IsMatch(name) then video.title = name
            if toText(entry.overview) <> "" then video.overview = plainText(toText(entry.overview))
            if toText(entry.thumbnail) <> "" then video.thumbnail = toText(entry.thumbnail)
        end if
    end for
end sub

' Traduz vários títulos de uma vez; devolve {id: textos}.
function translateMany(list as object) as object
    ctx = { found: {} }
    jobs = []
    for each meta in list
        url = portugueseUrl(meta.type, meta.id)
        if url <> "" then
            saved = cacheRead("text|" + meta.id)
            if saved <> invalid then
                ctx.found[meta.id] = saved.value
            else
                jobs.push({ url: url, id: meta.id })
            end if
        end if
    end for
    if jobs.count() > 0 then getAll(jobs, 12000, collectTexts, ctx)
    return { texts: ctx.found }
end function

sub collectTexts(ctx as object, job as object, json as dynamic)
    texts = portugueseTexts(json)
    if texts = invalid then return
    ctx.found[job.id] = texts
    cacheWrite("text|" + job.id, texts, 1209600)
end sub
