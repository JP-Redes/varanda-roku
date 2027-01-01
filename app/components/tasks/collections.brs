' Coleções do Nuvio: fileiras de pastas, e cada pasta junta catálogos dos addons ou buscas do TMDB.
' Vêm da conta, por perfil, ou de um arquivo JSON exportado pelo Nuvio.

function collectionsKey() as string
    return "collections1|" + ownSlot()
end function

function pullCollections() as boolean
    result = rpc("sync_pull_collections", { p_profile_id: toInt(storeRead("session", {}).profile, 1) })
    if not requestOk(result) then return false
    row = result.json
    if isArray(row) then row = row[0]
    raw = invalid
    if isMap(row) then raw = row.collections_json
    list = slimCollections(raw)
    print "[conta] colecoes recebidas="; list.count()
    cacheWrite(collectionsKey(), list, 31536000)
    ' O Início roda fora de uma Task e não lê o disco: compara esta marca para saber que as pastas mudaram.
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(FormatJson(list))
    digest = CreateObject("roEVPDigest")
    digest.Setup("md5")
    mark = digest.Process(bytes)
    marks = storeRead("collectionsMark", {})
    if toText(marks[ownSlot()]) <> mark then
        marks[ownSlot()] = mark
        storeWrite("collectionsMark", marks)
    end if
    return true
end function

' { ok, count }
function importCollections(url as string) as object
    json = getJson(url)
    list = slimCollections(json, url)
    if list.count() = 0 then return { ok: false, count: 0 }
    cacheWrite("collections1|file", list, 31536000)
    return { ok: true, count: list.count() }
end function

function savedCollections() as object
    list = []
    if signedIn() then
        saved = cacheRead(collectionsKey())
        if saved <> invalid then list.append(asList(saved.value))
    end if
    address = toText(storeRead("collectionsUrl", ""))
    if address <> "" then
        saved = cacheRead("collections1|file")
        ' A Roku pode apagar a cópia; o endereço continua guardado.
        if saved = invalid and importCollections(address).ok then saved = cacheRead("collections1|file")
        if saved <> invalid then list.append(asList(saved.value))
    end if
    return list
end function

' O arquivo pode mudar no endereço: relê uma vez por dia, depois que o Início já apareceu.
sub refreshCollections()
    address = toText(storeRead("collectionsUrl", ""))
    if address = "" then return
    saved = cacheRead("collections1|file")
    if saved <> invalid and cacheAge(saved) > 86400 then importCollections(address)
end sub

' base: o endereço do arquivo; vazio quando vêm da conta.
function slimCollections(raw as dynamic, base = "" as string) as object
    if isText(raw) then raw = ParseJson(raw, "i")
    if isMap(raw) then raw = raw.collections
    list = []
    if not isArray(raw) then return list
    for each entry in raw
        if isMap(entry) and list.count() < 20 then
            folders = []
            for each folder in asList(entry.folders)
                slim = slimFolder(folder, base)
                if slim <> invalid and folders.count() < 30 then folders.push(slim)
            end for
            if folders.count() > 0 then list.push({ title: plainText(toText(entry.title, txt("Coleção"))), pinned: isTrue(entry.pinToTop), all: not isFalse(entry.showAllTab), folders: folders })
        end if
    end for
    return list
end function

function slimFolder(folder as dynamic, base as string) as dynamic
    if not isMap(folder) or toText(folder.id) = "" then return invalid
    sources = asList(folder.sources)
    if sources.count() = 0 then sources = asList(folder.catalogSources)
    kept = []
    for each source in sources
        slim = slimSource(source)
        if slim <> invalid and kept.count() < 12 then kept.push(slim)
    end for
    if kept.count() = 0 then return invalid
    shape = LCase(toText(folder.tileShape, "square"))
    if shape <> "poster" and shape <> "landscape" then shape = "square"
    return {
        id: toText(folder.id), title: plainText(toText(folder.title, txt("Pasta"))), cover: imageFrom(base, folder.coverImageUrl), shape: shape
        hideTitle: isTrue(folder.hideTitle), background: imageFrom(base, folder.heroBackdropUrl), logo: imageFrom(base, folder.titleLogoUrl), sources: kept
    }
end function

function slimSource(source as dynamic) as dynamic
    if not isMap(source) then return invalid
    provider = LCase(toText(source.provider, "addon"))
    if provider = "addon" then
        genre = toText(source.genre)
        if LCase(genre) = "none" then genre = ""
        if toText(source.addonId) = "" or toText(source.catalogId) = "" then return invalid
        return { addon: toText(source.addonId), type: toText(source.type), id: toText(source.catalogId), genre: genre }
    end if
    if provider = "trakt" then
        list = toText(source.traktListId, toText(source.listId))
        if list = "" then return invalid
        media = LCase(toText(source.mediaType))
        if media <> "movie" and media <> "tv" then media = ""
        return { trakt: list, type: media, title: plainText(toText(source.title)) }
    end if
    if provider <> "tmdb" then return invalid
    filters = {}
    if isMap(source.filters) then
        for each name in source.filters
            value = toText(source.filters[name])
            if value <> "" then filters[name] = value
        end for
    end if
    kind = LCase(toText(source.tmdbSourceType, toText(source.sourceType)))
    media = "movie"
    if LCase(toText(source.mediaType)) = "tv" or kind = "network" then media = "tv"
    if kind <> "discover" and toInt(source.tmdbId) <= 0 then return invalid
    return { tmdb: kind, type: media, id: toText(source.tmdbId), title: plainText(toText(source.title)), sort: toText(source.sortBy), filters: filters }
end function

' ---- Início ----

function collectionRow(collection as object) as object
    row = CreateObject("roSGNode", "ContentNode")
    row.title = collection.title
    row.addFields({ shape: collection.folders[0].shape })
    for each folder in collection.folders
        node = CreateObject("roSGNode", "ContentNode")
        node.title = folder.title
        node.hdPosterUrl = folder.cover
        caption = folder.title
        if folder.hideTitle or folder.cover = "" then caption = ""
        folder.all = collection.all
        meta = { id: "folder:" + folder.id, type: "folder", name: folder.title, poster: folder.cover, logo: folder.logo, background: folder.background, description: "", year: "", rating: "", genres: "", runtime: "", cast: "", keys: [], folder: folder }
        node.addFields({ data: meta, progress: 0.0, caption: caption, left: "" })
        row.appendChild(node)
    end for
    return row
end function

' ---- Uma pasta ----
' Fontes prontas para abrir: { list: [{ label, base, type, id, genre, canSkip } ou { label, tmdb, ... }], missing, noKey, noTrakt }

function folderSources(folder as object) as object
    list = []
    missing = 0
    noKey = 0
    noTrakt = 0
    manifests = loadManifests()
    for each source in folder.sources
        if source.tmdb <> invalid then
            if toText(storeRead("tmdbKey", "")) = "" then
                noKey = noKey + 1
            else
                label = source.title
                if label = "" then label = folder.title
                source.label = label
                source.canSkip = source.tmdb = "discover" or source.tmdb = "company" or source.tmdb = "network" or source.tmdb = "list"
                list.push(source)
            end if
        else if source.trakt <> invalid then
            if appKeys("trakt") = invalid then
                noTrakt = noTrakt + 1
            else
                source.label = source.title
                if source.label = "" then source.label = folder.title
                source.canSkip = true
                list.push(source)
            end if
        else
            found = invalid
            for each manifest in manifests
                if toText(manifest.id) = source.addon and found = invalid then
                    for each catalog in manifest.catalogs
                        if catalog.id = source.id and catalog.type = source.type then found = { label: catalog.name, base: manifest.url, type: catalog.type, id: catalog.id, genre: source.genre, canSkip: catalog.canSkip }
                    end for
                end if
            end for
            if found = invalid then
                missing = missing + 1
                print "[colecoes] falta "; source.addon; " "; source.type; "/"; source.id
            else
                if source.genre <> "" then found.label = found.label + ": " + genreName(source.genre)
                list.push(found)
            end if
        end if
    end for
    ' Filmes e séries costumam ter catálogos de mesmo nome.
    totals = {}
    for each entry in list
        totals[entry.label] = toInt(totals[entry.label]) + 1
    end for
    for each entry in list
        kind = entry.type
        if kind = "tv" and entry.base = invalid then kind = "series"
        if totals[entry.label] > 1 and kind <> "" then entry.label = entry.label + " (" + midSentence(typeLabel(kind), appLanguage()) + ")"
    end for
    return { list: list, missing: missing, noKey: noKey, noTrakt: noTrakt }
end function

' ---- TMDB, com a chave da própria pessoa ----

function tmdbUrl(source as object, page as integer) as string
    base = "https://api.themoviedb.org/3"
    query = "?api_key=" + toText(storeRead("tmdbKey", "")).EncodeUriComponent() + "&language=" + metaLanguage()
    if source.tmdb = "list" then return base + "/list/" + source.id + query + "&page=" + page.toStr()
    if source.tmdb = "collection" then return base + "/collection/" + source.id + query
    if source.tmdb = "person" or source.tmdb = "director" then return base + "/person/" + source.id + "/combined_credits" + query
    date = "primary_release_date"
    year = "primary_release_year"
    if source.type = "tv" then
        date = "first_air_date"
        year = "first_air_date_year"
    end if
    sort = source.sort
    if sort = "" or sort = "original" then sort = "popularity.desc"
    if source.type = "tv" then sort = sort.Replace("primary_release_date", "first_air_date") else sort = sort.Replace("first_air_date", "primary_release_date")
    names = {
        withgenres: "with_genres", withoutgenres: "without_genres", releasedategte: date + ".gte", releasedatelte: date + ".lte", voteaveragegte: "vote_average.gte"
        voteaveragelte: "vote_average.lte", votecountgte: "vote_count.gte", withoriginallanguage: "with_original_language", withorigincountry: "with_origin_country"
        withkeywords: "with_keywords", withoutkeywords: "without_keywords", withcompanies: "with_companies", withoutcompanies: "without_companies", withnetworks: "with_networks"
        year: year, watchregion: "watch_region", withwatchproviders: "with_watch_providers", withoutwatchproviders: "without_watch_providers"
    }
    query = query + "&page=" + page.toStr() + "&sort_by=" + sort
    ownFilter = ""
    if source.tmdb = "company" then ownFilter = "with_companies"
    if source.tmdb = "network" then ownFilter = "with_networks"
    if ownFilter <> "" then query = query + "&" + ownFilter + "=" + source.id
    providers = false
    region = false
    for each name in source.filters
        real = names[LCase(name)]
        if real <> invalid and real <> ownFilter then
            query = query + "&" + real + "=" + source.filters[name].EncodeUriComponent()
            if real = "with_watch_providers" or real = "without_watch_providers" then providers = true
            if real = "watch_region" then region = true
        end if
    end for
    if providers and not region then query = query + "&watch_region=US"
    return base + "/discover/" + source.type + query
end function

function fetchTmdb(source as object, skip as integer) as object
    json = getJson(tmdbUrl(source, skip \ 20 + 1))
    if not isMap(json) then return { ok: false, items: [], count: 0 }
    raw = json.results
    if source.tmdb = "list" then raw = json.items
    if source.tmdb = "collection" then raw = json.parts
    if source.tmdb = "person" then raw = json.cast
    if source.tmdb = "director" then raw = json.crew
    items = []
    count = 0
    for each entry in asList(raw)
        if isMap(entry) then
            count = count + 1
            media = toText(entry.media_type, source.type)
            wanted = source.tmdb = "list" or source.tmdb = "collection" or media = source.type
            if source.tmdb = "director" and LCase(toText(entry.job)) <> "director" then wanted = false
            if wanted then items.push(tmdbItem(entry, media))
        end if
    end for
    if source.tmdb <> "discover" and source.tmdb <> "company" and source.tmdb <> "network" then sortTmdb(items, source.sort)
    ' Pessoas e coleções vêm inteiras na primeira resposta.
    if json.total_pages <> invalid and skip \ 20 + 1 >= toInt(json.total_pages) then count = count mod 20
    return { ok: true, items: items, count: count }
end function

function tmdbItem(entry as object, media as string) as object
    kind = "movie"
    if media = "tv" then kind = "series"
    poster = ""
    if toText(entry.poster_path) <> "" then poster = "https://image.tmdb.org/t/p/w342" + toText(entry.poster_path)
    background = ""
    if toText(entry.backdrop_path) <> "" then background = "https://image.tmdb.org/t/p/w1280" + toText(entry.backdrop_path)
    released = toText(entry.release_date, toText(entry.first_air_date))
    rating = toText(entry.vote_average)
    if Len(rating) > 3 then rating = Left(rating, 3)
    if rating = "0" then rating = ""
    return {
        id: "tmdb:" + toText(entry.id), type: kind, name: plainText(toText(entry.title, toText(entry.name, txt("Sem título")))), poster: poster, logo: "", background: background
        description: plainText(toText(entry.overview)), year: Left(released, 4), rating: rating, genres: "", runtime: "", cast: "", keys: [], votes: toInt(entry.vote_count), released: released
    }
end function

sub sortTmdb(items as object, order as string)
    if hasPrefix(order, "vote_average") then items.SortBy("rating", "r")
    if hasPrefix(order, "vote_count") then items.SortBy("votes", "r")
    if hasPrefix(order, "primary_release") or hasPrefix(order, "first_air") then items.SortBy("released", "r")
end sub

function connectTmdb(key as string) as object
    if not CreateObject("roRegex", "^[0-9a-f]{32}$", "i").IsMatch(key) then return { state: "denied" }
    reply = sendRequest("GET", "https://api.themoviedb.org/3/configuration?api_key=" + key)
    if reply.code = 401 then return { state: "denied" }
    if reply.code <> 200 then return { state: "offline" }
    if not storeWrite("tmdbKey", key) then return { state: "full" }
    return { state: "active" }
end function

' Os addons conhecem os títulos pelo número do IMDb.
function withImdb(meta as object) as object
    if not hasPrefix(meta.id, "tmdb:") then return meta
    saved = cacheRead("imdb|" + meta.type + meta.id)
    id = ""
    if saved <> invalid then
        id = saved.value.id
    else
        json = getJson(resourceUrl(metaBase(), "meta", meta.type, meta.id), 8000)
        if isMap(json) and isMap(json.meta) then id = toText(json.meta.imdb_id)
        if hasPrefix(id, "tt") then cacheWrite("imdb|" + meta.type + meta.id, { id: id }, 7776000)
    end if
    if not hasPrefix(id, "tt") then return meta
    out = {}
    out.append(meta)
    out.id = id
    return out
end function
