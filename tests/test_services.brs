' Jellyfin, TV ao vivo, Simkl e notas, com respostas simuladas no formato real de cada serviço.
function sendRequest(method as string, url as string, token = "" as string, body = "" as string, kind = "" as string, timeoutMs = 15000 as integer, headers = invalid as dynamic) as object
    m.calls.push({ method: method, url: url, token: token, body: body })
    for each reply in m.script
        if Instr(1, url, reply.url) > 0 then
            if reply.replies.count() > 1 then return reply.replies.shift()
            return reply.replies[0]
        end if
    end for
    return { code: 404, json: invalid }
end function

function getJson(url as string, timeoutMs = 15000 as integer) as dynamic
    return sendRequest("GET", url).json
end function

function cacheRead(key as string) as dynamic
    if m.disk[key] = invalid then return invalid
    return { at: nowSeconds(), value: m.disk[key] }
end function

sub cacheWrite(key as string, value as object, seconds as integer)
    m.disk[key] = value
end sub

function cacheAge(entry as object) as integer
    return 0
end function

sub script(list as object)
    m.calls = []
    m.script = list
end sub

function say(url as string, json as dynamic, code = 200 as integer) as object
    return { url: url, replies: [{ code: code, json: json }] }
end function

sub main()
    reset()
    m.disk = {}
    m.top = {}

    ' ---- Jellyfin ----
    check("so o ip", serverAddress(" 192.168.0.10 "), "http://192.168.0.10:8096")
    check("ip com porta", serverAddress("192.168.0.10:9000/"), "http://192.168.0.10:9000")
    check("nome na internet", serverAddress("filmes.exemplo.com"), "https://filmes.exemplo.com")
    check("copiado do navegador", serverAddress("http://192.168.0.10:8096/web/index.html#!/home"), "http://192.168.0.10:8096")
    check("com subpasta", serverAddress("https://demo.exemplo.org/stable"), "https://demo.exemplo.org/stable")
    check("ip com subpasta", serverAddress("192.168.0.10/jf"), "http://192.168.0.10:8096/jf")
    check("endereco invalido", serverAddress("ftp://x"), "")
    check("endereco com senha", serverAddress("http://a:b@192.168.0.10"), "")

    script([say("/System/Info/Public", { serverName: "Casa", version: "12.4.0" }), say("/QuickConnect/Initiate", { secret: "s1", code: "665957" })])
    entry = startServer("jellyfin", "192.168.0.10")
    check("codigo do servidor", [entry.state, entry.quick, entry.code, entry.server], ["ok", true, "665957", "Casa"])
    script([say("/System/Info/Public", { serverName: "Casa", version: "12.4.0" }), say("/QuickConnect/Initiate", invalid, 401)])
    check("sem quick connect", startServer("jellyfin", "192.168.0.10").quick, false)
    script([say("/System/Info/Public", invalid, 200)])
    check("nao e jellyfin", startServer("jellyfin", "192.168.0.10").state, "offline")
    script([say("/QuickConnect/Connect", { authenticated: false })])
    check("ainda sem aprovar", pollServer(entry), "pending")
    script([say("/QuickConnect/Connect", { authenticated: true }), say("/Users/AuthenticateWithQuickConnect", { accessToken: "chave", user: { id: "u1", name: "Ana" } })])
    check("aprovado", pollServer(entry), "approved")
    check("conta guardada", serverAccount("jellyfin"), { kind: "jellyfin", name: "Ana", server: "Casa", token: "chave", url: "http://192.168.0.10:8096", user: "u1" })
    script([say("/Users/AuthenticateByName", invalid, 401)])
    check("senha errada", loginJellyfin(entry, "ana", "x"), "denied")

    job = catalogRequest("jellyfin:", "movie", "tudo", "search=dois%20irm&skip=50")
    check("pedido leva a chave no cabecalho", Instr(1, job.headers.Authorization, "chave") > 0 and Instr(1, job.url, "chave") = 0, true)
    check("busca e pagina", Instr(1, job.url, "&searchTerm=dois%20irm&startIndex=50") > 0, true)
    check("addon comum", catalogRequest("https://a.exemplo", "movie", "top").url, "https://a.exemplo/catalog/movie/top.json")
    item = { id: "i1", name: "Filme", type: "Movie", providerIds: { imdb: "tt123" }, communityRating: 5.7, productionYear: 1976, runTimeTicks: 55840000000&, imageTags: { primary: "p" }, backdropImageTags: ["b"], genres: ["Drama"] }
    title = catalogJson({ items: [item] }, "jellyfin:").metas[0]
    check("titulo pelo imdb", [title.id, title.type, title.imdbRating, title.runtime], ["tt123", "movie", "5.7", "1 h 33 min"])
    check("genero em portugues", catalogJson({ items: [{ id: "i9", type: "Movie", genres: ["Horror"] }] }, "jellyfin:").metas[0].genres, ["Terror"])
    check("capa", title.poster, "http://192.168.0.10:8096/Items/i1/Images/Primary?maxWidth=400&tag=p")
    item.providerIds = {}
    check("titulo sem imdb", catalogJson({ items: [item] }, "jellyfin:").metas[0].id, "jf:i1")
    check("resposta de addon passa igual", catalogJson({ metas: [{ id: "x" }] }, "https://a.exemplo"), { metas: [{ id: "x" }] })

    ' A chave vai no endereço do servidor: em um cabeçalho, a Roku a mandaria a quem hospeda as legendas.
    media = { id: "s1", container: "mkv", supportsDirectPlay: true, mediaStreams: [{ type: "Subtitle", deliveryMethod: "External", deliveryUrl: "/Videos/i1/s1/Subtitles/2/Stream.srt", language: "por" }, { type: "Subtitle", deliveryMethod: "External", deliveryUrl: "http://192.168.0.10:80960/x.srt" }] }
    script([say("PlaybackInfo", { mediaSources: [media], playSessionId: "p" })])
    opened = openServer({ kind: "jellyfin", item: "i1", source: "s1" })
    check("chave do jellyfin fora dos cabecalhos", [opened.headers.count(), Right(opened.url, 13), opened.subtitles.count(), Right(opened.subtitles[0].url, 13)], [0, "&ApiKey=chave", 1, "?ApiKey=chave"])

    index = jellyfinIndex({ items: [{ id: "i1", providerIds: { imdb: "tt123" } }, { id: "i2", providerIds: {} }, { id: "i3" }] })
    check("indice", index, { tt123: "i1" })
    account = serverAccount("jellyfin")
    first = serverSearch(account, "series", "tt123:2:5")
    check("sem indice, pede o indice", first.server, "index")
    m.disk[indexKey(account, "series")] = index
    found = serverSearch(account, "series", "tt123:2:5")
    check("com indice, pede a temporada", Instr(1, found.url, "/Shows/i1/Episodes?userId=u1&fields=MediaSources&season=2") > 0, true)
    check("titulo que nao esta no servidor", serverSearch(account, "movie", "tt999"), invalid)
    source = { id: "m1", name: "Arquivo", size: 4500000000&, mediaStreams: [{ type: "Video", width: 1920, displayTitle: "1080p H264" }, { type: "Audio", displayTitle: "AAC" }] }
    episodes = { items: [{ id: "e4", indexNumber: 4, parentIndexNumber: 2, mediaSources: [source] }, { id: "e5", indexNumber: 5, indexNumberEnd: 6, parentIndexNumber: 2, mediaSources: [source] }] }
    streams = jellyfinStreams(episodes, { season: 2, episode: 6 })
    check("episodio duplo", [streams.count(), streams[0].server.item, streams[0].quality], [1, "e5", "1080p"])
    check("tamanho", Instr(1, streams[0].detail, "4,5 GB") > 0, true)
    check("fontes diferentes", streamKey(streams[0]), "jellyfin://e5/m1")

    ' ---- Emby ----
    script([say("/System/Info/Public", { serverName: "Sala", version: "4.8.0" })])
    entry = startServer("emby", "192.168.0.11")
    check("emby pede usuario e senha", [entry.state, entry.service, entry.quick, m.calls.count()], ["ok", "emby", false, 1])
    script([say("/Users/AuthenticateByName", { accessToken: "chave2", user: { id: "u2", name: "Bia" } })])
    check("entra no emby", loginJellyfin(entry, "bia", "x"), "approved")
    emby = serverAccount("emby")
    check("as duas contas convivem", [serverAccounts().count(), serverOf("emby:").url, serverOf("https://a.exemplo")], [2, "http://192.168.0.11:8096", invalid])
    job = catalogRequest("emby:", "movie", "recentes")
    check("chave do emby no cabecalho dele", [job.headers["X-Emby-Token"], Instr(1, job.url, "chave2")], ["chave2", 0])
    check("titulo do emby", catalogJson({ items: [{ id: "77", name: "Filme", type: "Movie" }] }, "emby:").metas[0].id, "eb:77")
    script([say("PlaybackInfo", { mediaSources: [media], playSessionId: "p" })])
    opened = openServer({ kind: "emby", item: "i1", source: "s1" })
    check("abre no emby", [Right(opened.url, 15), opened.playing.kind], ["&api_key=chave2", "emby"])
    leaveServer("emby")
    check("sai so do emby", [serverAccount("emby"), serverAccount("jellyfin").name], [invalid, "Ana"])

    ' ---- Plex ----
    script([say("/api/v2/pins", { id: 12, code: "ABCD" }, 201)])
    entry = startServer("plex")
    check("codigo do plex", [entry.state, entry.code, entry.page], ["ok", "ABCD", "https://plex.tv/link"])
    script([say("/api/v2/pins/12", { id: 12, authToken: invalid })])
    check("plex ainda sem aprovar", pollServer(entry), "pending")
    far = { uri: "https://longe.exemplo", local: false, relay: true }
    near = { uri: "http://192.168.0.12:32400", local: true, relay: false }
    friend = { name: "Amigo", provides: "server", owned: false, accessToken: "t9", connections: [{ uri: "https://amigo.exemplo", local: true }] }
    mine = { name: "Casa", provides: "server", owned: true, accessToken: "t1", connections: [far, near] }
    places = plexPlaces([friend, { name: "Celular", provides: "player", connections: [near] }, mine])
    check("primeiro o servidor da casa", [places.count(), places[0].uri, places[2].uri], [3, near.uri, "https://amigo.exemplo"])
    script([say("/api/v2/pins/12", { id: 12, authToken: "dono" }), say("/api/v2/resources", [mine]), say("192.168.0.12:32400/library/sections", { mediaContainer: {} })])
    check("plex aprovado", pollServer(entry), "approved")
    plex = serverAccount("plex")
    check("conta do plex", [plex.url, plex.token, plex.server], [near.uri, "t1", "Casa"])
    job = catalogRequest("plex:", "series", "tudo", "search=dois%20irm&skip=50")
    check("catalogo do plex", [Instr(1, job.url, "type=2") > 0, Instr(1, job.url, "&title=dois%20irm") > 0, Instr(1, job.url, "Start=50") > 0, Instr(1, job.url, "t1"), job.headers["X-Plex-Token"]], [true, true, true, 0, "t1"])
    part = { key: "/library/parts/5/file.mkv", file: "D:\Filmes\Um Filme.mkv", size: 4500000000&, stream: [{ streamType: 3, key: "/library/streams/9", languageCode: "por" }, { streamType: 3, languageCode: "eng" }] }
    film1 = { ratingKey: "5", type: "movie", title: "Um Filme", year: 2001, duration: 5580000, viewOffset: 60000, lastViewedAt: 1700000000, guid: [{ id: "tmdb://1" }, { id: "imdb://tt555" }], media: [{ width: 1920, container: "mkv", videoCodec: "h264", audioCodec: "aac", part: [part] }] }
    answer = { mediaContainer: { metadata: [film1] } }
    title = catalogJson(answer, "plex:").metas[0]
    check("titulo do plex", [title.id, title.type, title.runtime], ["tt555", "movie", "1 h 33 min"])
    check("resposta que nao e do plex", catalogJson({ erro: 1 }, "plex:"), invalid)
    check("indice do plex", plexIndex(answer), { tt555: "5" })
    streams = plexStreams(answer, { kind: "movie", season: 0, episode: 0 })
    check("fonte do plex", [streams.count(), streams[0].name, streams[0].quality, streamKey(streams[0])], [1, "Um Filme.mkv", "1080p", "plex://5/0"])
    leaves = { mediaContainer: { metadata: [{ ratingKey: "7", index: 1, parentIndex: 1, media: film1.media }, { ratingKey: "8", index: 1, parentIndex: 2, media: film1.media }] } }
    check("episodio certo no plex", plexStreams(leaves, { kind: "series", season: 2, episode: 1 })[0].server.item, "8")
    script([say("/library/metadata/5", answer)])
    opened = openServer({ kind: "plex", item: "5", source: "0" })
    check("toca direto do plex", [opened.url, opened.format, opened.start, opened.subtitles.count(), opened.headers.count()], [near.uri + "/library/parts/5/file.mkv?X-Plex-Token=t1", "mkv", 60, 1, 0])
    film1.media[0].videoCodec = "mpeg2video"
    opened = openServer({ kind: "plex", item: "5", source: "0" })
    check("o resto o plex converte", [opened.format, opened.playing.method, Instr(1, opened.url, "start.m3u8") > 0], ["hls", "Transcode", true])
    film1.extras = { metadata: [{ subtype: "trailer", media: [{ part: [{ key: "/library/parts/6/t.mp4" }] }] }] }
    m.disk = {}
    script([say("/library/all", answer), say("/library/metadata/5", answer)])
    check("trailer do plex", serverTrailer(plex, { id: "tt555", type: "movie" }).url, near.uri + "/library/parts/6/t.mp4?X-Plex-Token=t1")
    check("titulos so da casa", [isPrivateId("px:1"), isPrivateId("eb:1"), isPrivateId("tt1")], [true, true, false])
    storeDelete("plex")

    ' ---- Continuar assistindo e biblioteca de outros sites ----
    ids = { imdb: "tt36064406", tmdb: "298505" }
    json = [{ progress: 22.25, paused_at: "2026-10-28T05:22:12Z", type: "episode", episode: { season: 1, number: 2, title: "Dois" }, show: { title: "Série", year: 2026, ids: ids } }]
    json.push({ progress: 50, paused_at: "2026-10-28T05:22:20Z", type: "episode", episode: { season: 1, number: 3, title: "Três", runtime: 40 }, show: { title: "Série", year: 2026, ids: ids } })
    json.push({ progress: 63, paused_at: "2026-10-28T05:22:13Z", type: "episode", episode: { season: 1, number: 30, tvdb_season: 2, tvdb_number: 4 }, anime: { title: "Anime", ids: { imdb: "tt22248376" } } })
    json.push({ progress: 95, paused_at: "2026-10-28T05:22:13Z", type: "movie", movie: { title: "No fim", ids: { imdb: "tt1" } } })
    json.push({ progress: 40, paused_at: "2026-10-28T05:22:13Z", type: "movie", movie: { title: "Sem IMDb", ids: { simkl: 9 } } })
    list = playbackEntries(json)
    check("um por titulo, o mais novo antes", [list.count(), list[0].video.id, list[0].position, list[0].duration], [2, "tt36064406:1:3", 1200, 2400])
    check("anime pelo tvdb, sem duracao", [list[1].video.id, list[1].duration, Int(list[1].share * 100 + 0.5)], ["tt22248376:2:4", 0, 63])
    check("resposta vazia", [playbackEntries([]).count(), playbackEntries(invalid).count()], [0, 0])
    storeWrite("progress", [{ meta: { id: "tt36064406", type: "series", name: "Série" }, video: { id: "tt36064406:1:1" }, position: 9, duration: 90, at: list[0].at + 5 }])
    m.global.outside = { slot: ownSlot(), ok: true, list: list }
    check("vale o mais recente", [shownProgress().count(), findProgress("tt36064406").video.id, findProgress("tt22248376").video.episode], [2, "tt36064406:1:1", 4])
    dropProgress("tt22248376")
    check("esquecido aqui nao volta", shownProgress().count(), 1)
    m.global.outside = { slot: "outro", ok: true, list: list }
    check("de outro perfil nao aparece", findProgress("tt22248376"), invalid)
    m.global.outside = invalid
    storeDelete("progress")
    storeDelete("outsideGone")
    books = libraryItems({ movies: [{ id: 5, title: "Filme", release_year: 1999, imdb_id: "tt5" }, { movie: { title: "Outro", year: 2000, ids: { imdb: "tt6" } } }], shows: [{ title: "Série", imdb_id: "tt7" }] })
    check("biblioteca do mdblist", [books.count(), books[0].id, books[1].name, books[2].type], [3, "tt5", "Outro", "series"])

    ' ---- Títulos da casa não vão para a conta ----
    signIn()
    saveProgress({ id: "jf:i1", type: "movie", name: "Casa" }, movieVideo("jf:i1"), 60, 600)
    saveProgress(film("tt1"), movieVideo("tt1"), 60, 600)
    check("fila sem o titulo da casa", queueList().count(), 1)
    kept = keepPending([], loadProgress(), "p:", 24)
    check("mas fica nesta tv", kept.count(), 2)

    ' ---- TV ao vivo ----
    line = "#EXTINF:-1 tvg-id=" + Chr(34) + "A.br" + Chr(34) + " tvg-logo=" + Chr(34) + "https://l.exemplo/a.png" + Chr(34) + " group-title=" + Chr(34) + "Notícias, ao vivo;Geral" + Chr(34) + ",Canal A, o primeiro (720p)"
    crlf = Chr(13) + Chr(10)
    text = "#EXTM3U" + crlf + line + crlf + "#EXTVLCOPT:http-user-agent=Teste/1" + crlf + "https://tv/a.m3u8" + crlf
    text = text + "#EXTINF:-1,Canal B" + crlf + "#EXTGRP:Esportes" + crlf + "http://tv/b" + crlf
    text = text + "#EXTINF:-1,Filme" + crlf + "http://tv/movie/u/p/1.mkv" + crlf + "http://solto/sem-nome" + crlf
    state = newParser("http://tv/lista.m3u")
    parseChannels(text, state)
    check("so canais", state.list.count(), 2)
    check("canal completo", state.list[0], { agent: "Teste/1", group: "Notícias, ao vivo", logo: "https://l.exemplo/a.png", name: "Canal A, o primeiro (720p)", referer: "", url: "https://tv/a.m3u8", guide: state.list[0].guide })
    ' Uma lista da internet não aponta a TV para aparelhos da casa; uma lista da casa pode.
    inside = "#EXTM3U url-tvg=" + Chr(34) + "http://192.168.0.1/guia.xml,https://g.exemplo/x.xml" + Chr(34) + crlf + line.Replace("https://l.exemplo", "http://192.168.0.1") + crlf + "https://tv.exemplo/a" + crlf
    state2 = newParser("https://listas.exemplo/a.m3u")
    parseChannels(inside, state2)
    parseChannels(line + crlf + "http://192.168.0.1/reiniciar" + crlf + line + crlf + "http://127.0.0.1:8060/a" + crlf, state2)
    check("canal para dentro da casa", [state2.list.count(), state2.list[0].url], [1, "https://tv.exemplo/a"])
    check("logo e guia para dentro da casa", [state2.list[0].logo, state2.guides], ["", ["https://g.exemplo/x.xml"]])
    state2 = newParser("http://192.168.0.7/a.m3u")
    parseChannels(inside, state2)
    parseChannels(line + crlf + "http://192.168.0.1/canal" + crlf, state2)
    check("canal da casa em lista da casa", state2.list.count(), 2)
    check("lista da casa pode", [state2.list[0].logo, state2.guides.count()], ["http://192.168.0.1/a.png", 2])
    check("grupo em outra linha", [state.list[1].name, state.list[1].group], ["Canal B", "Esportes"])
    state = newParser()
    parseChannels("<html>erro</html>", state)
    check("pagina que nao e lista", state.valid, false)
    check("painel vira hls", liveUrl("http://p.exemplo:80/user/senha/123.ts"), "http://p.exemplo:80/live/user/senha/123.m3u8")
    check("painel com live", liveUrl("http://p.exemplo/live/user/senha/123"), "http://p.exemplo/live/user/senha/123.m3u8")
    check("hls fica igual", liveUrl("https://tv/x/y/1.m3u8"), "https://tv/x/y/1.m3u8")
    params = liveParams([{ name: "A", group: "G", logo: "", url: "https://tv/a.m3u8", agent: "Teste/1", referer: "" }], 0)
    check("player ao vivo", [params.live, params.stream.format, params.stream.headers["User-Agent"]], [true, "hls", "Teste/1"])
    check("lista aceita", addIptv("https://tv.exemplo/lista.m3u"), "ok")
    check("lista repetida nao duplica", [addIptv("https://tv.exemplo/lista.m3u"), iptvLists().count()], ["ok", 1])
    check("lista invalida", addIptv("abc"), "invalid")
    check("entra pelo painel", addIptv("p.exemplo:8080 ana s&nha"), "ok")
    check("painel lido de volta", xtreamOf(iptvLists()[1]), { base: "http://p.exemplo:8080", user: "ana", pass: "s&nha" })
    check("lista comum nao e painel", xtreamOf("https://tv.exemplo/lista.m3u"), invalid)
    check("painel com endereco completo", [addIptv("http://p.exemplo/get.php ana x"), iptvLists()[2]], ["ok", "http://p.exemplo/get.php?username=ana&password=x&type=m3u_plus&output=m3u8"])
    state = newParser()
    panel = xtreamOf(iptvLists()[1])
    q = Chr(34)
    entry = "{'name':'Canal A','stream_type':'live','stream_id':7,'stream_icon':'','epg_channel_id':'a.br','category_id':'3'}".Replace("'", q)
    parseStreams("[" + entry + ",", panel, { "3": "Abertos" }, state)
    parseStreams(entry.Replace("Canal A", "Canal B").Replace(":7,", ":8,") + "]", panel, {}, state)
    check("canais do painel em pedacos", [state.list.count(), state.list[0].group, state.list[1].group, state.list[0].url], [2, "Abertos", "Outros", "http://p.exemplo:8080/live/ana/s%26nha/7.m3u8"])
    check("numero do canal", [panelOf(state.list[0].url).stream, panelOf(state.list[0].url).pass, panelOf("https://tv/x.m3u8")], ["7", "s&nha", invalid])

    ' ---- Guia ----
    check("programa do painel", shortPrograms({ epg_listings: [{ title: "Sm9ybmFs", description: "", start_timestamp: "100", stop_timestamp: "200" }] }), [{ title: "Jornal", start: 100, stop: 200, about: "" }])
    now = 1798372800 ' 2026-12-27 12:00 UTC
    check("nome igual com outra qualidade", [plainName("Canal A (1080p) FHD"), plainName("Canal-A")], ["canala", "canala"])
    xml = "<tv><channel id='a.br'><display-name>Outro nome</display-name></channel><channel id='B1'><display-name lang='pt'>Canal B HD</display-name></channel>"
    xml = xml + "<programme start='20261227090000 -0300' stop='20261227100000 -0300' channel='A.br'><title lang='pt'>Arte &amp; Cia</title><desc>Sobre arte</desc></programme>"
    xml = xml + "<programme start='20261227120000 +0000' stop='20261227130000 +0000' channel='B1'><title>Filme</title></programme>"
    xml = xml + "<programme start='20261220120000 +0000' stop='20261220130000 +0000' channel='B1'><title>Velho</title></programme>"
    xml = xml + "<programme start='20261227120000 +0000' stop='20261227130000 +0000' channel='de-fora'><title>X</title></programme></tv>"
    state = newGuide({ ids: { "a.br": true }, names: { canalb: true } }, now)
    parseGuide(xml.Replace("'", q), state)
    check("so os canais da pessoa, sem o passado", [state.total, state.valid], [2, true])
    check("programa com fuso", state.found["a.br"], [{ title: "Arte & Cia", start: now, stop: now + 3600, about: "Sobre arte" }])
    saveGuide("https://g/x.xml", state)
    storeWrite("iptvGuide", "https://g/x.xml")
    check("acha pelo nome", storedPrograms(guideSources(), { name: "Canal B", guide: "" }, {})[0].title, "Filme")
    check("sem guia", storedPrograms(guideSources(), { name: "Canal C", guide: "c" }, {}), [])
    line = programLine([{ title: "A", start: now, stop: now + 60 }, { title: "A", start: now, stop: now + 60 }, { title: "B", start: now + 60, stop: now + 90 }], now)
    check("agora e depois", [Instr(1, line, "  A     Depois: B") > 0, programLine([], now)], [true, ""])
    storeDelete("iptvGuide")
    first = iptvLists()[0]
    m.disk[channelsKey(first)] = { list: [], guides: ["https://g/y.xml"] }
    check("guia anunciado pela lista", listGuides(first), ["https://g/y.xml"])
    m.disk.Delete(channelsKey(first))
    check("sem reler os canais", listGuides(first), ["https://g/y.xml"])
    lists = iptvLists()
    storeWrite("iptv", ["http://p.exemplo/get.php?username=ana&password=s%26x&type=m3u_plus", "https://tv.exemplo/outra.m3u"])
    m.disk[channelsKey(iptvLists()[0])] = { list: [], guides: [] }
    m.disk[channelsKey(iptvLists()[1])] = { list: [], guides: [] }
    check("guia do painel que nao o anuncia", guideSources(), ["http://p.exemplo/xmltv.php?username=ana&password=s%26x"])
    storeWrite("iptv", lists)
    channel = { name: "A", group: "G" }
    check("favorita e desfavorita", [toggleFavorite(channel), toggleFavorite(channel)], [true, false])

    check("caixas do provedor", [loginText(" http://a:80 ", "ana ", " 12"), loginText("http://a:80", " ", "12")], ["http://a:80 ana 12", ""])

    ' ---- Simkl e Trakt ----
    id = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    secret = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
    check("duas chaves", readAppKeys("trakt", " " + id + Chr(10) + secret + " "), { id: id, secret: secret })
    check("chaves coladas", readAppKeys("trakt", id + secret), { id: id, secret: secret })
    check("trakt novo nao da segredo", [readAppKeys("trakt", "Abc_efghij-klmnopqrstuvwxyz0123456789ABCDEF"), readAppKeys("simkl", "abc")], [{ id: "Abc_efghij-klmnopqrstuvwxyz0123456789ABCDEF", secret: "" }, invalid])
    check("so o id no simkl", readAppKeys("simkl", id).id, id)
    check("sem chaves pede o texto", [needsText("simkl"), needsText("trakt"), deskOrder({ service: "trakt" })], [true, true, invalid])
    check("sem chaves nao ha codigo", startHistory("simkl", "").state, "keys")
    script([say("/oauth2/device", { error: "invalid_client" }, 401)])
    check("chave recusada nao fica", [startHistory("simkl", id).state, appKeys("simkl")], ["keys", invalid])
    script([say("/oauth2/device", { device_code: "d", user_code: "AB", verification_uri_complete: "https://simkl.com/pin/AB" })])
    check("codigo do simkl", [startHistory("simkl", id).link, needsText("simkl")], ["https://simkl.com/pin/AB", false])
    check("sem conta nao guarda", [queueHistory(film("tt1"), movieVideo("tt1")), historyQueue("simkl").count()], [false, 0])
    login = { service: "simkl", secret: "d" }
    script([say("/oauth2/token", { error: "authorization_pending" }, 400)])
    check("simkl pendente", pollHistory(login), "pending")
    script([say("/oauth2/token", { error: "slow_down" }, 400)])
    check("simkl devagar", pollHistory(login), "slow")
    script([say("/oauth2/token", { access_token: "a1", refresh_token: "r1", expires_in: 604800 })])
    check("simkl aprovado", pollHistory(login), "approved")
    queueHistory(film("tt1"), movieVideo("tt1"))
    queueHistory({ id: "tt2", type: "series", name: "S" }, { id: "tt2:1:3", season: 1, episode: 3 })
    queueHistory({ id: "kitsu:77", type: "series", name: "K" }, { id: "kitsu:77:5", season: 1, episode: 5 })
    queueHistory({ id: "jf:i1", type: "movie", name: "Casa" }, movieVideo("jf:i1"))
    check("fila do simkl", [historyQueue("simkl").count(), historyQueue("trakt").count()], [3, 0])
    body = historyBody("simkl", historyQueue("simkl"))
    check("filme", body.movies[0].ids, { imdb: "tt1" })
    check("episodio", [body.shows[0].seasons[0].number, body.shows[0].seasons[0].episodes[0].number], [1, 3])
    check("anime", [body.anime[0].ids.kitsu, body.anime[0].episodes[0].number], ["77", 5])
    script([say("/sync/history", invalid, 0)])
    pushHistory()
    check("sem internet, a fila espera", historyQueue("simkl").count(), 3)
    script([{ url: "/sync/history", replies: [{ code: 401, json: invalid }, { code: 201, json: {} }] }, say("/oauth2/token", { access_token: "a2", expires_in: 604800 })])
    pushHistory()
    check("chave vencida e renovada", [historyAccount("simkl").token, historyAccount("simkl").refresh], ["a2", "r1"])
    check("fila enviada", historyQueue("simkl").count(), 0)
    check("pedido identificado", Instr(1, m.calls[0].url, "&app-name=varanda&app-version=") > 0, true)

    script([say("/oauth/device/code", { device_code: "d", user_code: "5055CC52", verification_url: "https://trakt.tv/activate", expires_in: 600, interval: 5 })])
    check("codigo do trakt", startHistory("trakt", id + " " + secret).link, "https://trakt.tv/activate/5055CC52")
    check("o segredo nao vai nesse pedido", Instr(1, m.calls[0].body, secret), 0)
    login = { service: "trakt", secret: "d" }
    script([say("/oauth/device/token", invalid, 400), say("/oauth/device/token", invalid, 400)])
    check("trakt pendente", pollHistory(login), "pending")
    script([say("/oauth/device/token", invalid, 410)])
    check("trakt vencido", pollHistory(login), "expired")
    script([say("/oauth/device/token", { access_token: "t1", refresh_token: "q1", expires_in: 86400 })])
    check("trakt aprovado", pollHistory(login), "approved")
    check("aplicativo antigo manda o segredo", Instr(1, m.calls[0].body, secret) > 0, true)
    check("entrada no endereco novo", Instr(1, m.calls[0].url, "https://auth.trakt.tv/oauth/device/token"), 1)
    old = appKeys("trakt")
    saveAppKeys("trakt", { id: id, secret: "" })
    script([say("/oauth/device/token", invalid, 400)])
    check("aplicativo novo, so o id", [pollHistory(login), Instr(1, m.calls[0].body, "client_secret"), Instr(1, m.calls[0].body, id) > 0], ["pending", 0, true])
    saveAppKeys("trakt", old)
    saveHistory("trakt", historyTokens({ access_token: "t1", refresh_token: "q1", expires_in: 86400 }, ""))
    queueHistory({ id: "tt2", type: "series", name: "S" }, { id: "tt2:1:3", season: 1, episode: 3 })
    queueHistory({ id: "kitsu:77", type: "series", name: "K" }, { id: "kitsu:77:5", season: 1, episode: 5 })
    check("anime do kitsu so vai ao simkl", [historyQueue("simkl").count(), historyQueue("trakt").count()], [2, 1])
    account = historyAccount("trakt")
    account.until = nowSeconds() + 60
    saveHistory("trakt", account)
    script([say("/oauth/token", { access_token: "t2", refresh_token: "q2", expires_in: 86400 }), say("api.trakt.tv/sync/history", {}, 201), say("api.simkl.com/sync/history", {}, 201)])
    pushHistory()
    check("trakt renova e envia", [historyAccount("trakt").token, historyQueue("trakt").count(), historyQueue("simkl").count()], ["t2", 0, 0])

    for each site in historySites()
        account = historyAccount(site)
        account.until = nowSeconds() + 600000
        saveHistory(site, account)
    end for

    ' Assistindo agora: começo e pausa. Nunca "stop", que marcaria como visto uma segunda vez.
    series = { id: "tt2", type: "series", name: "S" }
    episode = { id: "tt2:1:3", season: 1, episode: 3 }
    notice = watchingNotice("start", series, episode, 30, 120)
    check("aviso com a parte vista", [notice.stage, notice.progress, notice.slot], ["start", 25, ownSlot()])
    check("sem duracao nao ha aviso", watchingNotice("start", series, episode, 30, 0), invalid)
    check("video da casa nao sai da TV", watchingNotice("start", { id: "jf:i1", type: "movie" }, movieVideo("jf:i1"), 30, 120), invalid)
    script([say("/scrobble/", {}, 201)])
    tellWatching([notice])
    check("os dois sites avisados", [m.calls.count(), Instr(1, m.calls[0].url, "https://api.simkl.com/scrobble/start?") > 0, m.calls[1].url], [2, true, "https://api.trakt.tv/scrobble/start"])
    check("corpo do episodio", ParseJson(m.calls[1].body), { episode: { number: 3, season: 1 }, progress: 25, show: { ids: { imdb: "tt2" } } })
    script([say("/scrobble/", {}, 201)])
    tellWatching([watchingNotice("pause", film("tt1"), movieVideo("tt1"), 0, 6000)])
    check("pausa no comeco vale 1", ParseJson(m.calls[1].body), { movie: { ids: { imdb: "tt1" } }, progress: 1 })
    script([say("/scrobble/", {}, 200)])
    tellWatching([watchingNotice("done", film("tt1"), movieVideo("tt1"), 5500, 6000)])
    check("no fim so o simkl retira o aviso", [m.calls.count(), Instr(1, m.calls[0].url, "/scrobble/cancel") > 0], [1, true])
    notice = watchingNotice("done", series, episode, 1, 1)
    notice.paused = true
    other = { id: 8, show: { ids: { imdb: "tt2" } }, episode: { season: 1, number: 4 } }
    script([say("/sync/playback/episodes", [other, { id: 9, show: { ids: { imdb: "tt2" } }, episode: { season: 1, number: 3 } }]), say("/sync/playback/9", invalid, 204), say("/scrobble/cancel", {})])
    tellWatching([notice])
    check("marcado como visto apaga so a pausa dele", [m.calls.count(), m.calls[1].method, m.calls[1].url, Instr(1, m.calls[2].url, "/scrobble/cancel") > 0], [3, "DELETE", "https://api.trakt.tv/sync/playback/9", true])
    check("anime do kitsu", [watchingBody("trakt", { stage: "start", meta: { id: "kitsu:77", type: "series" }, video: { season: 1, episode: 5 }, progress: 9 }), watchingBody("simkl", { stage: "start", meta: { id: "kitsu:77", type: "series" }, video: { season: 1, episode: 5 }, progress: 9 }).anime], [invalid, { ids: { kitsu: "77" } }])

    ' Notas dadas pela pessoa.
    check("quem aceita nota", [scoreSites(film("tt1")), scoreSites({ id: "kitsu:77", type: "series" }), scoreSites({ id: "jf:i1", type: "movie" })], [["simkl", "trakt"], ["simkl"], []])
    script([say("trakt.tv/sync/ratings/movies", [{ rating: 8, movie: { ids: { imdb: "tt1" } } }]), say("simkl.com/sync/ratings/movies", { movies: [{ user_rating: 6, movie: { ids: { imdb: "tt5" } } }] }), say("simkl.com/sync/ratings/anime", invalid)])
    check("nota lida", [myScore(film("tt1")), myScore(film("tt5")).score, myScore(film("tt6")).score], [{ ok: true, score: 8 }, 6, 0])
    check("lista de notas pedida uma vez", m.calls.count(), 3)
    script([say("/sync/ratings", { not_found: { movies: [] } }, 201)])
    check("nota aceita", saveScore(film("tt1"), 9), { score: 9, saved: 2, failed: [] })
    check("corpo da nota", ParseJson(m.calls[0].body), { movies: [{ ids: { imdb: "tt1" }, rating: 9 }] })
    check("nota nova sem reler", myScore(film("tt1")).score, 9)
    script([say("trakt.tv/sync/ratings/remove", {}, 200), say("simkl.com/sync/ratings/remove", invalid, 0)])
    check("um site fora do ar", saveScore(film("tt1"), 0), { score: 0, saved: 1, failed: ["Simkl"] })
    script([say("/sync/ratings", { not_found: { movies: [{ ids: { imdb: "tt404" } }] } }, 201)])
    check("titulo desconhecido nao conta", saveScore(film("tt404"), 5).saved, 0)

    entry = { type: "movie", movie: { title: "Filme", year: 1999, ids: { imdb: "tt9", tmdb: 5 }, overview: "x" } }
    show = { type: "show", show: { title: "Serie", ids: { imdb: invalid, tmdb: 7 } } }
    items = traktItems([entry, show, { type: "person", person: { name: "P" } }, { type: "episode", show: show.show, episode: {} }])
    check("lista do trakt", [items.count(), items[0].id, items[0].year, items[1].id, items[1].type], [2, "tt9", "1999", "tmdb:7", "series"])
    saveAppKeys("trakt", invalid)
    check("apagar as chaves encerra a conta", [historyAccount("trakt"), traktRead("/x")], [invalid, invalid])

    ' ---- Notas ----
    list = [{ source: "imdb", value: 9.3 }, { source: "tomatoes", value: 89 }, { source: "popcorn", value: invalid }, { source: "letterboxd", value: 4.6 }]
    check("notas", ratingsText(list), "Rotten Tomatoes 89%     Letterboxd 4,6")
    check("sem chave", fetchRatings("movie", "tt1").text, "")
    script([say("/user", { error: "Invalid API key" }, 401)])
    check("chave recusada", connectMdblist("abcdefghijkl"), "denied")
    script([say("/user", { username: "x" })])
    check("chave aceita", connectMdblist("abcdefghijkl"), "active")

    ' ---- Pelo Varanda Servidor ----
    key = "00112233445566778899aabbccddeeff"
    crlf = Chr(13) + Chr(10)
    check("chave so vale do mesmo endereco", [deskDoor("k 10.0.0.2", "k 10.0.0.2", ""), deskDoor("k 10.0.0.3", "k 10.0.0.2", "")], ["open", "ask"])
    check("pergunta aberta na tela", [deskDoor("k 10.0.0.2", "", "k 10.0.0.2"), deskDoor("k 10.0.0.3", "", "k 10.0.0.2")], ["wait", "busy"])
    check("chave do app", deskKey("GET /servicos HTTP/1.1" + crlf + "Authorization: Bearer " + key + crlf + crlf), key)
    check("chave torta", deskKey("GET /servicos HTTP/1.1" + crlf + "Authorization: Bearer 123" + crlf + crlf), "")
    check("pedido com texto", deskOrder({ service: "iptv", text: " http://a/b.m3u " }), { service: "iptv", text: "http://a/b.m3u" })
    check("pedido de codigo", deskOrder({ service: "simkl" }), { service: "simkl", text: "" })
    check("falta o texto", deskOrder({ service: "mdblist", text: " " }), invalid)
    check("servico desconhecido", deskOrder({ service: "senha", text: "x" }), invalid)
    storeDelete("iptv")
    storeDelete("jellyfin")
    storeDelete("debrid")
    saveHistory("simkl", invalid)
    storeWrite("debrid", { service: "torbox", token: "segredo" })
    board = deskBoard("Olá & até", { service: "simkl", code: "AB-12", link: "https://simkl.com/pin/AB-12", secret: "segredo" })
    check("painel", board, "note=Ol%C3%A1%20%26%20at%C3%A9&on=mdblist&on=torbox&login=simkl&code=AB-12&link=https%3A%2F%2Fsimkl.com%2Fpin%2FAB-12")

    ' ---- Coleções ----
    raw = { title: "Minhas", pinToTop: true, folders: [{ id: "f1", title: "Ação", tileShape: "LANDSCAPE", coverImageUrl: "https://i/a.jpg", sources: [
        { provider: "addon", addonId: "org.a", type: "movie", catalogId: "top", genre: "None" }
        { provider: "trakt", traktListId: 5 }
        { provider: "tmdb", tmdbSourceType: "NETWORK", tmdbId: 213, title: "Rede", mediaType: "MOVIE", sortBy: "popularity.desc", filters: { withGenres: "18" } }
    ] }, { id: "f2", title: "So Trakt", sources: [{ provider: "trakt", traktListId: 5 }] }] }
    list = slimCollections(FormatJson([raw]))
    check("colecao", [list.count(), list[0].pinned, list[0].folders.count(), list[0].folders[0].shape, list[0].folders[0].sources.count()], [1, true, 2, "landscape", 3])
    check("fonte de addon", list[0].folders[0].sources[0], { addon: "org.a", type: "movie", id: "top", genre: "" })
    check("fonte do trakt", list[0].folders[0].sources[1], { trakt: "5", type: "", title: "" })
    check("arquivo embrulhado", slimCollections({ collections: [raw] }).count(), 1)
    check("arquivo que nao serve", [slimCollections("nada").count(), slimCollections(invalid).count(), slimCollections([{ title: "x" }]).count()], [0, 0, 0])
    storeWrite("tmdbKey", "k")
    link = tmdbUrl(list[0].folders[0].sources[2], 2)
    check("busca da rede no TMDB", [Instr(1, link, "/discover/tv?") > 0, Instr(1, link, "&with_networks=213") > 0, Instr(1, link, "&with_genres=18") > 0, Instr(1, link, "&page=2") > 0], [true, true, true, true])
    storeDelete("tmdbKey")
    check("titulo do TMDB", [tmdbItem({ id: 9, name: "Serie", first_air_date: "2020-01-02", vote_average: 8.123 }, "tv").type, tmdbItem({ id: 9, name: "Serie", first_air_date: "2020-01-02" }, "tv").year], ["series", "2020"])
    print "fim"
end sub
