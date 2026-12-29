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
    check("so o ip", jellyfinAddress(" 192.168.0.10 "), "http://192.168.0.10:8096")
    check("ip com porta", jellyfinAddress("192.168.0.10:9000/"), "http://192.168.0.10:9000")
    check("nome na internet", jellyfinAddress("filmes.exemplo.com"), "https://filmes.exemplo.com")
    check("copiado do navegador", jellyfinAddress("http://192.168.0.10:8096/web/index.html#!/home"), "http://192.168.0.10:8096")
    check("com subpasta", jellyfinAddress("https://demo.exemplo.org/stable"), "https://demo.exemplo.org/stable")
    check("ip com subpasta", jellyfinAddress("192.168.0.10/jf"), "http://192.168.0.10:8096/jf")
    check("endereco invalido", jellyfinAddress("ftp://x"), "")
    check("endereco com senha", jellyfinAddress("http://a:b@192.168.0.10"), "")

    script([say("/System/Info/Public", { serverName: "Casa", version: "12.4.0" }), say("/QuickConnect/Initiate", { secret: "s1", code: "665957" })])
    entry = startJellyfin("192.168.0.10")
    check("codigo do servidor", [entry.state, entry.quick, entry.code, entry.server], ["ok", true, "665957", "Casa"])
    script([say("/System/Info/Public", { serverName: "Casa", version: "12.4.0" }), say("/QuickConnect/Initiate", invalid, 401)])
    check("sem quick connect", startJellyfin("192.168.0.10").quick, false)
    script([say("/System/Info/Public", invalid, 200)])
    check("nao e jellyfin", startJellyfin("192.168.0.10").state, "offline")
    script([say("/QuickConnect/Connect", { authenticated: false })])
    check("ainda sem aprovar", pollJellyfin(entry), "pending")
    script([say("/QuickConnect/Connect", { authenticated: true }), say("/Users/AuthenticateWithQuickConnect", { accessToken: "chave", user: { id: "u1", name: "Ana" } })])
    check("aprovado", pollJellyfin(entry), "approved")
    check("conta guardada", jellyfinAccount(), { name: "Ana", server: "Casa", token: "chave", url: "http://192.168.0.10:8096", user: "u1" })
    script([say("/Users/AuthenticateByName", invalid, 401)])
    check("senha errada", loginJellyfin(entry, "ana", "x"), "denied")

    job = catalogRequest(jellyfinBase(), "movie", "tudo", "search=dois%20irm&skip=50")
    check("pedido leva a chave no cabecalho", Instr(1, job.headers.Authorization, "chave") > 0 and Instr(1, job.url, "chave") = 0, true)
    check("busca e pagina", Instr(1, job.url, "&searchTerm=dois%20irm&startIndex=50") > 0, true)
    check("addon comum", catalogRequest("https://a.exemplo", "movie", "top").url, "https://a.exemplo/catalog/movie/top.json")
    item = { id: "i1", name: "Filme", type: "Movie", providerIds: { imdb: "tt123" }, communityRating: 5.7, productionYear: 1976, runTimeTicks: 55840000000&, imageTags: { primary: "p" }, backdropImageTags: ["b"], genres: ["Drama"] }
    title = catalogJson({ items: [item] }).metas[0]
    check("titulo pelo imdb", [title.id, title.type, title.imdbRating, title.runtime], ["tt123", "movie", "5.7", "1 h 33 min"])
    check("genero em portugues", catalogJson({ items: [{ id: "i9", type: "Movie", genres: ["Horror"] }] }).metas[0].genres, ["Terror"])
    check("capa", title.poster, "http://192.168.0.10:8096/Items/i1/Images/Primary?maxWidth=400&tag=p")
    item.providerIds = {}
    check("titulo sem imdb", catalogJson({ items: [item] }).metas[0].id, "jf:i1")
    check("resposta de addon passa igual", catalogJson({ metas: [{ id: "x" }] }), { metas: [{ id: "x" }] })

    ' A chave vai no endereço do servidor: em um cabeçalho, a Roku a mandaria a quem hospeda as legendas.
    media = { id: "s1", container: "mkv", supportsDirectPlay: true, mediaStreams: [{ type: "Subtitle", deliveryMethod: "External", deliveryUrl: "/Videos/i1/s1/Subtitles/2/Stream.srt", language: "por" }, { type: "Subtitle", deliveryMethod: "External", deliveryUrl: "http://192.168.0.10:80960/x.srt" }] }
    script([say("PlaybackInfo", { mediaSources: [media], playSessionId: "p" })])
    opened = openJellyfin({ item: "i1", source: "s1" })
    check("chave do jellyfin fora dos cabecalhos", [opened.headers.count(), Right(opened.url, 13), opened.subtitles.count(), Right(opened.subtitles[0].url, 13)], [0, "&ApiKey=chave", 1, "?ApiKey=chave"])

    index = jellyfinIndex({ items: [{ id: "i1", providerIds: { imdb: "tt123" } }, { id: "i2", providerIds: {} }, { id: "i3" }] })
    check("indice", index, { tt123: "i1" })
    first = jellyfinSearch("tt123:2:5")
    check("sem indice, pede o indice", first.jellyfin, "index")
    m.disk[indexKey()] = index
    found = jellyfinSearch("tt123:2:5")
    check("com indice, pede a temporada", Instr(1, found.url, "/Shows/i1/Episodes?userId=u1&fields=MediaSources&season=2") > 0, true)
    check("titulo que nao esta no servidor", jellyfinSearch("tt999"), invalid)
    source = { id: "m1", name: "Arquivo", size: 4500000000&, mediaStreams: [{ type: "Video", width: 1920, displayTitle: "1080p H264" }, { type: "Audio", displayTitle: "AAC" }] }
    episodes = { items: [{ id: "e4", indexNumber: 4, parentIndexNumber: 2, mediaSources: [source] }, { id: "e5", indexNumber: 5, indexNumberEnd: 6, parentIndexNumber: 2, mediaSources: [source] }] }
    streams = jellyfinStreams(episodes, { season: 2, episode: 6 })
    check("episodio duplo", [streams.count(), streams[0].jellyfin.item, streams[0].quality], [1, "e5", "1080p"])
    check("tamanho", Instr(1, streams[0].detail, "4,5 GB") > 0, true)
    check("fontes diferentes", streamKey(streams[0]), "jellyfin://e5/m1")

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
    check("guia anunciado pela lista", guideSources(), ["https://g/y.xml"])
    m.disk.Delete(channelsKey(first))
    check("sem reler os canais", guideSources(), ["https://g/y.xml"])
    channel = { name: "A", group: "G" }
    check("favorita e desfavorita", [toggleFavorite(channel), toggleFavorite(channel)], [true, false])

    ' ---- Simkl e Trakt ----
    id = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
    secret = "fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"
    check("duas chaves", readAppKeys("trakt", " " + id + Chr(10) + secret + " "), { id: id, secret: secret })
    check("chaves coladas", readAppKeys("trakt", id + secret), { id: id, secret: secret })
    check("faltou o segredo", [readAppKeys("trakt", id), readAppKeys("simkl", "abc")], [invalid, invalid])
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
    queueHistory({ id: "tt2", type: "series", name: "S" }, { id: "tt2:1:3", season: 1, episode: 3 })
    queueHistory({ id: "kitsu:77", type: "series", name: "K" }, { id: "kitsu:77:5", season: 1, episode: 5 })
    check("anime do kitsu so vai ao simkl", [historyQueue("simkl").count(), historyQueue("trakt").count()], [2, 1])
    account = historyAccount("trakt")
    account.until = nowSeconds() + 60
    saveHistory("trakt", account)
    script([say("/oauth/token", { access_token: "t2", refresh_token: "q2", expires_in: 86400 }), say("api.trakt.tv/sync/history", {}, 201), say("api.simkl.com/sync/history", {}, 201)])
    pushHistory()
    check("trakt renova e envia", [historyAccount("trakt").token, historyQueue("trakt").count(), historyQueue("simkl").count()], ["t2", 0, 0])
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
