' Canais ao vivo vindos dos addons.
sub main()
    base = "https://addon.exemplo/chave"
    manifest = slimManifest(base, {
        id: "a", name: "Addon", resources: ["catalog", "meta", "stream"], types: ["movie", "tv"], idPrefixes: ["c:"]
        catalogs: [
            { type: "tv", id: "canais", name: "Canais", extra: [{ name: "genre", isRequired: false, options: ["Abertos"] }, { name: "skip" }, { name: "search" }] }
            { type: "movie", id: "filmes", name: "Filmes" }
            { type: "TV", id: "porgenero", name: "Por tema", extra: [{ name: "genre", isRequired: true, options: ["Notícias", "Esporte e lazer"] }] }
            { type: "tv", id: "busca", name: "Busca", extra: [{ name: "search", isRequired: true }] }
        ]
    })
    jobs = tvJobs(manifest)
    check("catalogos de canais", [jobs.count(), jobs[0].url, jobs[1].genre, jobs[2].url], [3, base + "/catalog/tv/canais.json", "Notícias", base + "/catalog/TV/porgenero/genre=Esporte%20e%20lazer.json"])
    check("addon sem canais", tvJobs(slimManifest(base, { id: "b", name: "B", catalogs: [{ type: "movie", id: "x" }, { type: "channel", id: "y" }] })), [])

    ctx = newTvList()
    collectTv(ctx, jobs[0], { metas: [
        { id: "c:um", type: "tv", name: "Um", genres: ["Abertos"], logo: "https://addon.exemplo/um.png" }
        { id: "c:dois", type: "tv", name: "Dois", poster: "http://192.168.0.1/reiniciar" }
        { id: "c:um", type: "tv", name: "Um de novo" }
        { name: "sem id" }
    ] })
    check("canais lidos", [ctx.list.count(), ctx.list[0].name, ctx.list[0].group, ctx.list[0].logo, ctx.list[1].group], [2, "Um", "Abertos", "https://addon.exemplo/um.png", "Canais"])
    check("logo para dentro da casa", ctx.list[1].logo, "")
    check("de onde vem o canal", ctx.list[0].addon, { base: base, type: "tv", id: "c:um", guide: true })
    check("proxima pagina", [ctx.next.count(), ctx.next[0].url], [1, base + "/catalog/tv/canais/skip=4.json"])
    second = ctx.next[0]
    ctx.next = []
    collectTv(ctx, second, { metas: [{ id: "c:um", type: "tv", name: "Um" }] })
    check("pagina repetida encerra", [ctx.list.count(), ctx.next.count(), ctx.failed], [2, 0, 0])
    collectTv(ctx, second, invalid)
    check("pagina sem resposta", ctx.failed, 1)
    collectTv(ctx, jobs[1], { metas: [{ id: "c:tres", type: "tv", name: "Tres", genres: ["Outro"] }] })
    check("grupo do genero pedido", ctx.list[2].group, "Notícias")

    result = { list: [], sources: [] }
    addSource(result, "Lista de tv", "a.png", [{ name: "X" }, { name: "Y" }], false)
    addSource(result, "Lista de tv", "a.png", [{ name: "Z" }], false)
    addSource(result, "Fora do ar", "b.png", [], true)
    check("fontes dos canais", [result.sources[0].name, result.sources[1].name, result.sources[2].failed, result.list.count(), result.list[1].source, result.list[2].source], ["Lista de tv", "Lista de tv 2", true, 3, 0, 1])
    check("nome da lista sem a senha", [listName("http://tv.exemplo/get.php?username=ana&password=x"), listName("https://tv.exemplo/lista.m3u?chave=x")], ["Provedor tv.exemplo", "Lista de tv.exemplo"])
    check("logo do addon", [manifest.logo, slimManifest(base, { id: "a", name: "A", logo: "https://addon.exemplo/l.png" }).logo, slimManifest(base, { id: "a", name: "A", logo: "http://192.168.0.1/x" }).logo], ["", "https://addon.exemplo/l.png", ""])
    check("logo em outro servidor", [logoFrom("https://a.exemplo/chave", "https://b.exemplo/x/l.webp"), logoFrom("https://a.exemplo", "https://b.exemplo"), logoFrom("https://a.exemplo", "data:image/png;base64,AA")], ["https://b.exemplo/x/l.webp https://a.exemplo/x/l.webp", "https://b.exemplo", ""])
    check("cor da inicial", [letterColor("Cinemeta") = letterColor("Cinemeta"), Len(letterColor("")), Len(letterColor("Ação"))], [true, 10, 10])

    params = liveParams(ctx.list, 0)
    check("video pedido so ao abrir", [params.stream.url, params.stream.channel.id, params.live], ["", "c:um", true])
    check("guia do canal", [tvGuideUrl(guideChannel(ctx.list[0])), tvGuideUrl({ url: "https://tv/a.m3u8", name: "A" })], [base + "/meta/tv/c%3Aum.json", ""])

    check("datas", [isoTime("1970-01-02T00:00:00.000Z"), isoTime("1970-01-01T21:00:00-03:00"), isoTime("amanhã")], [86400, 86400, 0])
    programs = tvPrograms({ meta: { videos: [
        { title: "Filme", startTime: "1970-01-01T02:00:00Z" }
        { title: "Jornal", startTime: "1970-01-01T01:00:00Z", endTime: "1970-01-01T01:30:00Z", overview: "Notícias" }
        { title: "Novela", released: "1970-01-01T03:00:00Z", endTime: "1970-01-01T04:00:00Z" }
        { title: "Sem hora" }
    ] } })
    check("programacao", programs, [{ title: "Jornal", start: 3600, stop: 5400, about: "Notícias" }, { title: "Filme", start: 7200, stop: 10800, about: "" }, { title: "Novela", start: 10800, stop: 14400, about: "" }])
    check("sem programacao", [tvPrograms(invalid), tvPrograms({ meta: {} })], [[], []])

    streams = []
    for each entry in [["Canal SD 480p", ""], ["Canal 4K", "HEVC/4K"], ["Canal FHD", ""], ["Canal HD 720p", ""]]
        streams.push({ name: entry[0], detail: "", filename: "", quality: qualityOf(entry[0]), warning: entry[1], torrent: invalid, addon: "A", bingeGroup: "" })
    end for
    names = []
    for each stream in tvOrder(streams)
        names.push(stream.name)
    end for
    check("ordem das fontes", names, ["Canal FHD", "Canal HD 720p", "Canal SD 480p", "Canal 4K"])
    print "fim"
end sub
