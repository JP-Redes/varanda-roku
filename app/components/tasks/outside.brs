' "Continuar assistindo" e biblioteca vindos do Trakt, do Simkl ou do MDBList (Ajustes, Início e aparência).

function mdblistRead(path as string) as dynamic
    key = toText(storeRead("mdblist", ""))
    if key = "" then return invalid
    return getJson("https://api.mdblist.com" + path + "apikey=" + key.EncodeUriComponent(), 12000)
end function

' O que ficou pela metade em outros aparelhos. ok false: o site não respondeu ou não está conectado.
function outsideProgress() as object
    site = pref("continueFrom")
    json = invalid
    if site = "trakt" then
        token = historyToken("trakt", ownSlot())
        if token <> "" then json = traktRead("/sync/playback?extended=full&page=1&limit=40", token)
    else if site = "simkl" then
        token = historyToken("simkl", ownSlot())
        if token <> "" then json = sendRequest("GET", historyUrl("simkl", "/sync/playback") + "&limit=40&hide_watched=true", token, "", "", 12000, { "User-Agent": "Varanda/" + CreateObject("roAppInfo").GetVersion() }).json
    else if site = "mdblist" then
        json = mdblistRead("/sync/playback?")
    end if
    entries = playbackEntries(json)
    return { slot: ownSlot(), ok: json <> invalid, list: entries }
end function

' Uma entrada por título, a mais recente, no formato do progresso desta TV. share: a parte vista, de 0 a 1.
function playbackEntries(json as dynamic) as object
    all = asList(json)
    if isMap(json) then
        for each part in ["movies", "episodes", "shows", "items"]
            all.append(asList(json[part]))
        end for
    end if
    best = {}
    for each entry in all
        made = playbackEntry(entry)
        if made <> invalid then
            if best[made.meta.id] = invalid or best[made.meta.id].at < made.at then best[made.meta.id] = made
        end if
    end for
    list = []
    for each id in best
        list.push(best[id])
    end for
    list.SortBy("at", "r")
    return firstOf(list, 24)
end function

function playbackEntry(entry as dynamic) as dynamic
    if not isMap(entry) then return invalid
    share = asFloat(entry.progress) / 100
    title = entry.movie
    if not isMap(title) then title = entry.show
    if not isMap(title) then title = entry.anime
    if share < 0.01 or share >= 0.9 or not isMap(title) or not isMap(title.ids) then return invalid
    id = toText(title.ids.imdb)
    if not hasPrefix(id, "tt") then return invalid
    kind = "movie"
    video = { id: id, season: 0, episode: 0, title: "" }
    runtime = toInt(title.runtime)
    if isMap(entry.episode) then
        kind = "series"
        season = toInt(entry.episode.season)
        number = toInt(entry.episode.number, toInt(entry.episode.episode))
        ' Os animes do Simkl contam as temporadas de outro jeito; os números do TVDB são os dos catálogos.
        if entry.episode.tvdb_number <> invalid then
            season = toInt(entry.episode.tvdb_season)
            number = toInt(entry.episode.tvdb_number)
        end if
        if number = 0 then return invalid
        video = { id: id + ":" + season.toStr() + ":" + number.toStr(), season: season, episode: number, title: plainText(toText(entry.episode.title)) }
        runtime = toInt(entry.episode.runtime)
    end if
    meta = slimMeta({ id: id, type: kind, name: title.title, poster: "https://images.metahub.space/poster/medium/" + id + "/img", year: title.year, description: title.overview }, kind)
    if meta = invalid then return invalid
    clock = CreateObject("roDateTime")
    clock.FromISO8601String(Left(toText(entry.paused_at), 19) + "Z")
    return { meta: compactMeta(meta), video: video, position: Int(runtime * 60 * share), duration: runtime * 60, share: share, at: clock.AsSeconds() }
end function

function asFloat(value as dynamic) as float
    if value = invalid then return 0
    if isText(value) then return Val(value)
    return value
end function

' A lista "quero ver" e a coleção da conta escolhida.
function outsideLibrary() as object
    site = pref("libraryFrom")
    if site = "" then return { site: "", list: [] }
    key = "biblioteca1|" + site + "|" + ownSlot()
    saved = cacheRead(key)
    if saved <> invalid and cacheAge(saved) < 900 then return { site: site, list: saved.value }
    parts = []
    if site = "trakt" then
        token = historyToken("trakt", ownSlot())
        if token <> "" then
            for each path in ["/sync/watchlist?extended=full&page=1&limit=100", "/sync/collection/movies?extended=full", "/sync/collection/shows?extended=full"]
                parts.push(traktRead(path, token))
            end for
        end if
    else
        parts = [mdblistRead("/watchlist/items?limit=200&"), mdblistRead("/sync/collection?limit=200&")]
    end if
    items = []
    known = {}
    for each part in parts
        for each item in libraryItems(part)
            if known[item.id] = invalid and items.count() < 300 then
                known[item.id] = true
                items.push(item)
            end if
        end for
    end for
    if items.count() > 0 then
        cacheWrite(key, items, 2592000)
    else if saved <> invalid then
        items = saved.value
    end if
    return { site: site, list: items }
end function

' O Trakt manda uma lista; o MDBList, um grupo de filmes e outro de séries, com o código do IMDb ao lado do nome.
function libraryItems(json as dynamic) as object
    if isArray(json) then return traktItems(json)
    items = []
    if not isMap(json) then return items
    for each pair in [["movies", "movie"], ["shows", "show"]]
        for each entry in asList(json[pair[0]])
            if isMap(entry) then
                title = entry[pair[1]]
                if not isMap(title) then title = { title: entry.title, year: toText(entry.release_year, toText(entry.year)), ids: { imdb: toText(entry.imdb_id), tmdb: entry.id } }
                wrapped = {}
                wrapped[pair[1]] = title
                item = traktItem(wrapped)
                if item <> invalid then items.push(item)
            end if
        end for
    end for
    return items
end function
