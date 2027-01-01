' Início organizado pela pessoa, trailer dublado, spoilers e comentários.
sub main()
    reset()
    storeDelete("homeRows")
    storeDelete("prefs")
    first = homeSignature()
    lines = []
    for each key in ["a", "b", "c", "d"]
        lines.push({ key: key })
    end for
    check("sem ordem guardada", keysOf(orderLines(lines, homeTune().order)), ["a", "b", "c", "d"])
    check("fileira nova vai para o fim", keysOf(orderLines(lines, ["c", "a", "sumiu"])), ["c", "a", "b", "d"])
    tune = homeTune()
    tune.on["a"] = false
    tune.on["d"] = true
    storeWrite("homeRows", tune)
    tune = homeTune()
    check("escondida, padrão e acrescentada", [homeShows(tune, "a", true), homeShows(tune, "b", true), homeShows(tune, "c", false), homeShows(tune, "d", false)], [false, true, false, true])
    check("o Início percebe a mudança", homeSignature() <> first, true)
    check("chave curta e estável", [Len(rowKey(["http://x", "movie", "top"])), rowKey(["a", "b"]) = rowKey(["a", "b"]), rowKey(["a", "b"]) <> rowKey(["a", "c"])], [8, true, true])

    storeWrite("language", "pt")
    streams = [{ title: "Trailer Oficial", ytId: "aaaaaaaaaaa" }, { title: "Trailer Legendado", ytId: "bbbbbbbbbbb" }, { title: "Trailer Oficial Dublado", ytId: "ccccccccccc" }]
    check("prefere o dublado", trailerOf({ trailerStreams: streams }), "ccccccccccc")
    check("sem dublado, o primeiro", trailerOf({ trailerStreams: [streams[0], streams[1]] }), "aaaaaaaaaaa")
    check("só o original", trailerOf({ trailers: [{ source: "ddddddddddd", type: "Trailer" }] }), "ddddddddddd")
    check("código inválido", trailerOf({ trailerStreams: [{ title: "x", ytId: "curto" }] }), "")

    direct = [{ title: "Trailer", url: "https://v.exemplo/a.mp4" }, { title: "Trailer dublado", url: "https://v.exemplo/b.m3u8" }, { title: "Trailer dublado", url: "http://192.168.0.1/x" }]
    check("trailer em arquivo, dublado antes", [clipOf({ trailerStreams: direct }), clipOf({ trailerStreams: [direct[0]] }), clipOf({ trailerStreams: streams })], ["https://v.exemplo/b.m3u8", "https://v.exemplo/a.mp4", ""])
    check("formato do trailer", [findTrailer({ id: "tt1", type: "movie" }, direct[1].url).format, findTrailer({ id: "tt1", type: "movie" }, "").url], ["hls", ""])

    day = "2026-12-31T00:00:00Z"
    check("data de cada idioma", [dateIn(day, "pt"), dateIn(day, "en"), dateIn(day, "de"), dateIn(day, "nl"), dateIn(day, "hu"), dateIn("2026", "pt")], ["31/12/2026", "Dec 31, 2026", "31.12.2026", "31-12-2026", "2026. 12. 31.", "2026"])
    check("nome no meio da frase", [midSentence("Filmes", "pt"), midSentence("Filme", "de")], ["filmes", "Filme"])

    video = { season: 1, episode: 5, title: "A morte do rei" }
    check("spoiler desligado", episodeTitle(video, false), "A morte do rei")
    setPref("spoilers", true)
    check("spoiler escondido", [episodeTitle(video, false), episodeTitle(video, true)], ["Episódio 5", "A morte do rei"])

    list = slimComments([{ comment: "Ótimo [spoiler]ele morre[/spoiler]", likes: 3, user: { username: "ana" }, user_stats: { rating: 9 }, created_at: "2024-01-02T00:00:00Z" }, { comment: " " }, { comment: "Bom", spoiler: false, user: { name: "Léo" } }])
    check("comentários", [list.count(), list[0].spoiler, list[0].text, list[0].rating, list[1].spoiler, list[1].name], [2, true, "Ótimo ele morre", 9, false, "Léo"])
    videos = [{ id: "s", season: 0, episode: 1, released: "" }, { id: "a", season: 1, episode: 1, released: "2020-01-01" }, { id: "b", season: 1, episode: 2, released: "2020-01-08" }, { id: "c", season: 2, episode: 1, released: "2099-01-01" }]
    now = "2026-01-01"
    check("próximo episódio", [nextAfter(videos, "9|1:1|", now).id, nextAfter(videos, "9|1:1|1:2|", now), nextAfter(videos, "", now), nextAfter(videos, "9|0:1|", now)], ["b", invalid, invalid, invalid])
    check("próxima temporada já no ar", nextAfter(videos, "9|1:2|", "2099-02-01").id, "c")

    check("onde a pessoa está: em andamento, último visto, nada", [lastSeen(videos, "9|1:1|", { video: { season: 2, episode: 1 } }).season, lastSeen(videos, "9|1:1|1:2|0:1|", invalid).episode, lastSeen(videos, "", invalid)], [2, 2, invalid])
    check("temporada vista até o fim", [seasonDone(videos, "9|1:1|1:2|", 1, now), seasonDone(videos, "9|1:1|", 1, now), seasonDone(videos, "9|1:1|", 2, now)], [true, false, false])

    serie = { id: "tt7", type: "series", name: "S" }
    storeWrite("progress", [{ meta: { id: "tt8", type: "movie", name: "F" }, video: { id: "tt8", season: 0, episode: 0, title: "" }, position: 50, duration: 100, at: 10 }])
    noteUpNext(serie, videos[2])
    list = continueList()
    check("terminou um episódio: o seguinte entra na fileira", [list.count(), list[0].meta.id, list[0].video.id, list[0].up, list[1].meta.id], [2, "tt7", "b", true, "tt8"])
    saveProgress(serie, videos[2], 30, 100)
    check("começou o seguinte: uma entrada só", [continueList().count(), continueList()[0].position], [2, 30])
    dropProgress("tt7")
    hideUpNext("tt7")
    check("tirado da fileira", [continueList().count(), findUpNext("tt7")], [1, invalid])
    noteUpNext(serie, invalid)
    check("sem próximo, nada entra", continueList().count(), 1)
    storeDelete("nextGone")
    storeDelete("progress")
    storeDelete("prefs")
    storeDelete("homeRows")
    print "fim"
end sub

function keysOf(lines as object) as object
    keys = []
    for each line in lines
        keys.push(line.key)
    end for
    return keys
end function
