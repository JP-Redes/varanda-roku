' Trechos que dá para pular (abertura, resumo e créditos), do IntroDB, um serviço comunitário.
function fetchSegments(params as object) as object
    imdb = params.id.Split(":")[0]
    if not hasPrefix(imdb, "tt") then imdb = params.metaId.Split(":")[0]
    if not hasPrefix(imdb, "tt") then return animeSegments(params)
    url = "https://api.introdb.app/segments?imdb_id=" + imdb.EncodeUriComponent()
    movie = params.type = "movie"
    if movie then
        url = url + "&is_movie=true"
    else
        if params.season <= 0 or params.episode <= 0 then return { list: [] }
        url = url + "&season=" + params.season.toStr() + "&episode=" + params.episode.toStr()
    end if
    saved = cacheRead("segments|" + url)
    if saved <> invalid then return saved.value
    json = getJson(url, 8000)
    if not isMap(json) then return { list: [] }
    list = []
    if not movie then
        addSegment(list, json.intro, "intro", txt("Pular abertura"))
        addSegment(list, json.recap, "recap", txt("Pular resumo"))
    end if
    addSegment(list, json.outro, "outro", txt("Pular créditos"))
    ' Pular os créditos não pode pular junto a cena pós-créditos.
    scene = []
    addSegment(scene, json.post_credits, "scene", "")
    if scene.count() > 0 and list.count() > 0 then
        last = list.peek()
        if last.kind = "outro" and scene[0].start < last.finish and scene[0].finish > last.start then last.finish = scene[0].start
        if last.finish <= last.start then list.pop()
    end if
    result = { list: list }
    ' A comunidade completa os dados aos poucos: sem trechos, tenta de novo mais cedo.
    seconds = 604800
    if list.count() = 0 then seconds = 21600
    cacheWrite("segments|" + url, result, seconds)
    return result
end function

' Animes numerados pelo Kitsu ou pelo MyAnimeList: os tempos vêm do AniSkip, outro serviço comunitário.
function animeSegments(params as object) as object
    parts = params.id.Split(":")
    if parts.count() < 2 or toInt(params.episode) <= 0 then return { list: [] }
    if parts[0] <> "kitsu" and parts[0] <> "mal" then return { list: [] }
    key = "anime|" + parts[0] + ":" + parts[1] + ":" + params.episode.toStr()
    saved = cacheRead(key)
    if saved <> invalid then return saved.value
    number = toInt(parts[1])
    if parts[0] = "kitsu" then number = malFromKitsu(number)
    if number <= 0 then return { list: [] }
    json = getJson("https://api.aniskip.com/v2/skip-times/" + number.toStr() + "/" + params.episode.toStr() + "?types=op&types=ed&types=recap&episodeLength=0", 8000)
    list = skipTimes(json)
    seconds = 604800
    if list.count() = 0 then seconds = 21600
    cacheWrite(key, { list: list }, seconds)
    return { list: list }
end function

function malFromKitsu(id as integer) as integer
    json = getJson("https://kitsu.io/api/edge/anime/" + id.toStr() + "/mappings?filter%5BexternalSite%5D=myanimelist%2Fanime", 8000)
    if not isMap(json) then return 0
    for each entry in asList(json.data)
        if isMap(entry) and isMap(entry.attributes) then return toInt(entry.attributes.externalId)
    end for
    return 0
end function

function skipTimes(json as dynamic) as object
    list = []
    if not isMap(json) then return list
    kinds = { op: ["intro", txt("Pular abertura")], ed: ["outro", txt("Pular créditos")], recap: ["recap", txt("Pular resumo")] }
    for each entry in asList(json.results)
        if isMap(entry) and isMap(entry.interval) and kinds[toText(entry.skipType)] <> invalid then
            kind = kinds[toText(entry.skipType)]
            addSegment(list, { start_sec: entry.interval.startTime, end_sec: entry.interval.endTime }, kind[0], kind[1])
        end if
    end for
    return list
end function

sub addSegment(list as object, entry as dynamic, kind as string, label as string)
    if not isMap(entry) then return
    if entry.start_sec = invalid or entry.end_sec = invalid then return
    start = toInt(entry.start_sec)
    finish = toInt(entry.end_sec) + 1
    if start < 0 or finish - start < 4 then return
    list.push({ kind: kind, label: label, start: start, finish: finish })
end sub
