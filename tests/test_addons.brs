sub main()
    bad = ParseJson("{""id"":""x"",""name"":""X"",""types"":""movie"",""idPrefixes"":""tt"",""resources"":[{""name"":""stream"",""types"":""movie"",""idPrefixes"":""tt""}],""catalogs"":[{""id"":""c"",""type"":""movie"",""showInHome"":""false"",""extra"":[{""name"":""genre"",""isRequired"":""true""}]}]}")
    manifest = slimManifest("https://x.com", bad)
    check("texto no lugar de lista", addonSupports(manifest, "stream", "movie", "tt1"), true)
    check("prefixo respeitado", addonSupports(manifest, "stream", "movie", "kitsu:1"), false)
    check("obrigatorio como texto", manifest.catalogs[0].needsExtra, true)
    check("escondido como texto", manifest.catalogs[0].hidden, true)
    check("ausente nao esconde", slimCatalog({ id: "a", type: "movie" }).hidden, false)
    for each url in ["http://192.168.0.1/a", "http://10.0.0.2:80", "http://172.20.1.1/", "http://127.0.0.1", "http://localhost:8060/x", "http://u:p@192.168.1.1/", "http://[::1]/", "http://tv.local/", "http://2130706433/", "http://0x7f.0.0.1/", "http://exemplo.com@10.1.1.1/"]
        check("local " + url, isLocalUrl(url), true)
    end for
    for each url in ["https://exemplo.com/192.168.0.1", "http://172.32.0.1/", "https://10.exemplo.com/", "https://8.8.8.8:443/a", "https://a.com?x=@10.0.0.1"]
        check("externo " + url, isLocalUrl(url), false)
    end for
    ' Formas que a TV abre (vistas nela) ou poderia abrir como um aparelho da casa.
    for each url in ["http://127.1/", "http://0177.0.0.1/", "http://127.0x0.0.1/", "http://127.0.00.01/", "http://%31%32%37.0.0.1/", "http://localhost./", "http://router./", "http://192.0250.0.1/", "http://100.64.0.1/", "http://a.com\@10.0.0.1/", "http://a.com\.b.com/", "http://10.0.0.1 /", "http://169.254.1.1:80", "http://nas.lan/", "http://224.0.0.1/", "http://1.2.3.256/", "ftp://a.com/x", "https://", "", "pkg:/x.png"]
        check("nao e da internet " + url, allowedFrom("https://addon.com", url), false)
    end for
    for each url in ["https://a.com./x", "http://user:senha@a.com:8080/v", "https://xn--so-eka.com/", "https://a_b.exemplo.com/", "http://100.128.0.1/", "https://1.a.com"]
        check("da internet " + url, allowedFrom("https://addon.com", url), true)
    end for
    check("origem disfarcada nao ganha a casa", allowedFrom("https://addon%2Ecom", "http://192.168.0.9/v"), false)
    check("servidor de torrent precisa ser da casa", [torrentAddress("http://127.1:11480"), torrentAddress("http://nas.local:11480")], ["", "http://nas.local:11480"])
    check("capa", [imageFrom("https://a.com", "http://192.168.0.1/x.png"), imageFrom("https://a.com", "https://c.com/x.png"), imageFrom("http://10.0.0.2:7000", "http://10.0.0.3/x.png"), imageFrom("", invalid)], ["", "https://c.com/x.png", "http://10.0.0.3/x.png", ""])
    check("aviso sem https", [Instr(1, addonNotice("http://a.com/x"), "https") > 0, addonNotice("https://a.com/x"), addonNotice("http://192.168.0.5/x")], [true, "a.com", "192.168.0.5"])
    tracks = [{ TrackName: "https://legendas.com/1.srt" }, { TrackName: "https://video.com/1.srt" }]
    check("chave do video nao vai a legenda de fora", safeTracks(tracks, { "Authorization": "x" }, "https://video.com/v.mp4"), [tracks[1]])
    check("cabecalho comum nao tira legendas", safeTracks(tracks, { "User-Agent": "x" }, "https://video.com/v.mp4").count(), 2)
    check("tamanho anunciado", [announcedSize({ "Content-Length": "5000000000" }) > 4000000000#, announcedSize({}), announcedSize(invalid)], [true, 0, 0])
    check("um arquivo por download", freshPath("tmp:/a_") <> freshPath("tmp:/a_"), true)

    ' ---- Pedidos pela rede ----
    failures = { all: 0 }
    failures["10.0.0.2"] = 10
    failures.all = 10
    check("erros de um aparelho nao travam o outro", [mayTry(failures, "10.0.0.2"), mayTry(failures, "10.0.0.3")], [false, true])
    check("poucos erros somados nao trocam o codigo", guessedTooMuch(failures), false)
    failures.all = 40
    check("muitos erros somados trocam o codigo e ninguem fica de fora", [guessedTooMuch(failures), failures.all, mayTry(failures, "10.0.0.3")], [true, 0, true])
    open = { a: { from: "x" }, b: { from: "x" }, c: { from: "y" } }
    check("conexoes por aparelho", countFrom(open, "x"), 2)
    crlf = Chr(13) + Chr(10)
    key = "00112233445566778899aabbccddeeff"
    head = "POST /servicos HTTP/1.1" + crlf + "Host: 192.168.0.20:11481" + crlf
    good = head + "Authorization: Bearer " + key + crlf + "Content-Length: 1" + crlf + crlf + "a"
    check("chave no cabecalho", [deskKey(good), fromPage(good)], [key, false])
    check("chave no corpo nao vale", deskKey(head + crlf + "a=1" + crlf + "Authorization: Bearer " + key + crlf), "")
    check("pagina com origem", fromPage(head + "Origin: https://a.com" + crlf + crlf), true)
    check("pagina por um nome", fromPage("POST /parear HTTP/1.1" + crlf + "Host: a.com:11481" + crlf + crlf), true)
    check("sem host", fromPage("POST /parear HTTP/1.1" + crlf + crlf), true)
    form = "POST / HTTP/1.1" + crlf + "Host: 192.168.0.9:8099" + crlf
    check("formulario da propria tv", [fromElsewhere(form + crlf), fromElsewhere(form + "Origin: http://192.168.0.9:8099" + crlf + "Sec-Fetch-Site: same-origin" + crlf + crlf)], [false, false])
    check("formulario de outro site", [fromElsewhere(form + "Origin: https://mal.com" + crlf + crlf), fromElsewhere(form + "Origin: null" + crlf + crlf), fromElsewhere(form + "Sec-Fetch-Site: cross-site" + crlf + crlf), fromElsewhere("POST / HTTP/1.1" + crlf + "Host: mal.com:8099" + crlf + crlf)], [true, true, true, true])
    check("origem no corpo nao conta", fromPage(good + crlf + "Origin: x"), false)
    check("addon de casa pode", allowedFrom("http://192.168.0.5:7000", "http://192.168.0.9/v.mp4"), true)
    check("addon da internet nao pode", allowedFrom("https://a.com", "http://192.168.0.9/v.mp4"), false)
    headers = safeHeaders({ "User-Agent": "VLC", "Host": "x", "Referer": "a" + Chr(13) + Chr(10) + "X: 1", "X-Token": "1", "Content-Length": "5" })
    check("cabecalhos", [headers.count(), headers["User-Agent"], headers["X-Token"]], [2, "VLC", "1"])
    check("url do addon", canonicalAddonUrl("stremio://a.com/x/manifest.json?k=1"), "https://a.com/x?k=1")
    check("versao", versionRank("0.10.0") > versionRank("0.9.9"), true)
    check("servidor", torrentAddress("http://192.168.0.20:9000"), "http://192.168.0.20:9000")
    token = "00112233445566778899aabbccddeeff"
    check("oferta", torrentOffer({ address: "http://192.168.0.20:11480", token: token, name: "Sala" }), { address: "http://192.168.0.20:11480", token: token, name: "Sala" })
    check("oferta com chave errada", torrentOffer({ address: "http://192.168.0.20:11480", token: "x", name: "Sala" }), invalid)
    check("oferta vazia", torrentOffer({}), invalid)
    check("servidor da internet nao", torrentAddress("http://exemplo.com:11470"), "")
    check("servidor com caminho nao", torrentAddress("http://192.168.0.20:80/x"), "")
    hash = "ABCDEF0123456789ABCDEF0123456789ABCDEF01"
    check("torrent", isTorrent({ infoHash: hash }), true)
    check("torrent ja convertido em link", isTorrent({ infoHash: hash, url: "https://a.com/v" }), false)
    check("hash errado", isTorrent({ infoHash: "../status" }), false)
    slim = slimTorrent({ infoHash: hash, fileIdx: 0, sources: ["tracker:udp://a:1/x", "dht:1"] })
    check("pedido do torrent", torrentForm({ torrent: slim, filename: "a b" }, 0.5), "hash=" + LCase(hash) + "&file=0&name=a%20b&resume=0.5&tr=udp%3A%2F%2Fa%3A1%2Fx")
    check("torrent com titulo", Instr(1, torrentForm({ torrent: slim, filename: "a" }, 0, { title: "O Filme", art: "https://x/y" }), "&title=O%20Filme&art=https%3A%2F%2Fx%2Fy") > 0, true)
    check("sem numero do arquivo", torrentForm({ torrent: slimTorrent({ infoHash: hash }), filename: "" }, 0), "hash=" + LCase(hash) + "&file=-1&name=")
    check("qualidade", [qualityOf("Filme 2160p HDR"), qualityOf("Filme 1080p x264"), qualityOf("Filme 4K"), qualityOf("s/ dado")], ["4K", "1080p", "4K", ""])
    a = { url: "a", torrent: invalid, warning: "", quality: "1080p" }
    b = { url: "b", torrent: invalid, warning: "", quality: "4K" }
    c = { url: "c", torrent: invalid, warning: "", quality: "720p" }
    d = { url: "d", torrent: invalid, warning: "HEVC", quality: "1080p" }
    e = { url: "", torrent: { hash: "h", file: 0 }, warning: "", quality: "1080p" }
    f = { url: "f", torrent: invalid, warning: "", quality: "1080p" }
    all = [a, d, e, b, c, f]
    check("mesma qualidade primeiro", nextStream(all, { a: true }, a).url, "f")
    check("depois a menor", nextStream(all, { a: true, f: true }, a).url, "c")
    check("torrent por ultimo", nextStream(all, { a: true, f: true, c: true, b: true }, a).torrent.hash, "h")
    done = { a: true, b: true, c: true, f: true }
    done["h:0"] = true
    check("sem opcao segura", nextStream(all, done, a), invalid)
    full = { url: "a", torrent: invalid, warning: "", quality: "1080p", name: "X Dublado", detail: "", filename: "", addon: "A", bingeGroup: "g1" }
    uhd = { url: "b", torrent: invalid, warning: "", quality: "4K", name: "X", detail: "", filename: "", addon: "B", bingeGroup: "" }
    cam = { url: "c", torrent: invalid, warning: "", quality: "4K", name: "X HDCAM", detail: "", filename: "", addon: "B", bingeGroup: "" }
    bad = { url: "d", torrent: invalid, warning: "HEVC", quality: "4K", name: "X Dublado", detail: "", filename: "", addon: "B", bingeGroup: "" }
    p2p = { url: "", torrent: { hash: "h", file: 0 }, ready: false, warning: "", quality: "1080p", name: "X Dual", detail: "", filename: "", addon: "C", bingeGroup: "" }
    all = [cam, bad, p2p, full, uhd]
    want = { quality: "", voice: "", last: invalid }
    check("maior qualidade", bestStream(all, want).url, "b")
    want.voice = "own"
    check("dublado vale mais que 4K", bestStream(all, want).url, "a")
    want.voice = "original"
    check("original", bestStream(all, want).url, "b")
    check("limite de qualidade", bestStream([uhd, full], { quality: "1080p", voice: "", last: invalid }).url, "a")
    check("volta para a mesma fonte", bestStream(all, { quality: "", voice: "", last: { addon: "A", name: "", group: "g1" } }).url, "a")
    check("direto antes de torrent", bestStream([p2p, full], { quality: "", voice: "", last: invalid }).url, "a")
    check("nada serve", bestStream([bad], want), invalid)
    check("genero ida e volta", [genreKey("Ficção científica"), genreKey("Drama"), genreKey("xyz"), genreName("Horror")], ["sci-fi", "drama", "", "Terror"])
    explore = slimCatalog({ id: "y", type: "movie", extra: [{ name: "genre", isRequired: true, options: ["2026", "2025"] }] })
    check("genero obrigatorio", [explore.needsGenre, explore.needsOtherThanGenre, explore.genres.count()], [true, false, 2])
    check("filtro de genero", [fitsGenre({ genres: ["Terror", "Drama"] }, "Horror"), fitsGenre({ genres: ["Ação"] }, "Terror"), fitsGenre({ genres: ["Outro"] }, "Terror"), fitsGenre({}, "Terror"), fitsGenre({ genres: ["Ação"] }, "2026")], [true, false, true, true, true])
    counts = {}
    seen = []
    for each kind in ["movie", "movie", "series", "movie", "channel", "series", "series"]
        seen.push(inSection("home", kind, counts))
    end for
    check("destaques do inicio", seen, [true, true, true, false, true, true, false])
    check("secao de filmes", [inSection("movie", "movie", {}), inSection("movie", "series", {})], [true, false])
    print "fim"
end sub
