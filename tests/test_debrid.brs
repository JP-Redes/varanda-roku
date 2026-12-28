' Serviços pagos com respostas simuladas, no formato da documentação oficial de cada um.
function sendRequest(method as string, url as string, token = "" as string, body = "" as string, kind = "" as string, timeoutMs = 15000 as integer, headers = invalid as dynamic) as object
    m.calls.push({ method: method, url: url, token: token, body: body, kind: kind })
    for i = 0 to m.script.count() - 1
        step_ = m.script[i]
        if step_.method = method and Instr(1, url, step_.url) > 0 then
            ' Várias respostas para o mesmo endereço: uma por pedido, repetindo a última.
            if step_.replies.count() > 1 then return step_.replies.shift()
            return step_.replies[0]
        end if
    end for
    return { code: 404, json: invalid }
end function

function say(method as string, url as string, replies as object) as object
    return { method: method, url: url, replies: replies }
end function

function ok(json as dynamic, code = 200 as integer) as object
    return { code: code, json: json }
end function

function called(method as string, part as string) as integer
    total = 0
    for each entry in m.calls
        if entry.method = method and Instr(1, entry.url, part) > 0 then total = total + 1
    end for
    return total
end function

sub script(list as object)
    m.calls = []
    m.script = list
end sub

sub main()
    m.top = {}
    hash = "0123456789abcdef0123456789abcdef01234567"
    movie = { filename: "", torrent: { hash: hash, file: -1, trackers: ["udp://a:1/x"] } }
    noVideo = { season: 0, episode: 0 }

    pack = [{ id: "1", name: "/Pasta/Serie.S01E01.mkv", size: 10 }, { id: "2", name: "/Pasta/Serie.S01E02.mkv", size: 90 }, { id: "3", name: "/Pasta/sample.mkv", size: 1 }, { id: "4", name: "leia.txt", size: 500 }]
    check("arquivo pelo nome", pickFile(pack, { filename: "Serie.S01E01.mkv" }).id, "1")
    check("arquivo pelo episodio", pickFile(pack, { filename: "", season: 1, episode: 1 }).id, "1")
    check("episodio que nao existe", pickFile(pack, { season: 1, episode: 12 }), invalid)
    check("filme usa o maior video", pickFile(pack, { season: 0, episode: 0 }).id, "2")
    check("so texto", pickFile([pack[3]], {}), invalid)
    anime = [{ id: "a", name: "[G] Anime 2 - 05 [1080p].mkv", size: 1 }, { id: "b", name: "[G] Anime 2 - 06 [1080p].mkv", size: 1 }]
    check("anime so com o numero", pickFile(anime, { season: 1, episode: 5 }).id, "a")
    check("numero que serve em todos", pickFile(anime, { season: 1, episode: 2 }), invalid)
    check("magnet", magnetOf(movie.torrent), "magnet:?xt=urn:btih:" + hash + "&tr=udp%3A%2F%2Fa%3A1%2Fx")

    ' Real-Debrid: entrar, renovar e abrir.
    storeDelete("debrid")
    script([say("GET", "/device/credentials", [ok({ client_id: invalid, client_secret: invalid }), ok({ client_id: "eu", client_secret: "s" })]), say("POST", "/token", [ok({ access_token: "t1", refresh_token: "r1", expires_in: 3600 })])])
    login = { service: "realdebrid", device: "d" }
    check("codigo ainda nao aprovado", pollDebrid(login), "pending")
    check("codigo aprovado", pollDebrid(login), "approved")
    check("conta guardada", [debridAccount().token, debridAccount().refresh, debridAccount().id], ["t1", "r1", "eu"])

    files = [{ id: 1, path: "/capa.txt", bytes: 1, selected: 0 }, { id: 2, path: "/filme.mkv", bytes: 9, selected: 0 }]
    done = [{ id: 1, path: "/capa.txt", bytes: 1, selected: 0 }, { id: 2, path: "/filme.mkv", bytes: 9, selected: 1 }]
    link = say("POST", "/unrestrict/link", [ok({ download: "https://cdn.exemplo/filme.mkv", filename: "filme.mkv" })])
    script([
        say("GET", "/torrents/info/", [ok({ status: "waiting_files_selection", files: files }), ok({ status: "downloaded", files: done, links: ["https://rd/1"] })])
        say("GET", "/torrents?", [ok([])]), say("POST", "/addMagnet", [ok({ id: "X" }, 201)]), say("POST", "/selectFiles/X", [ok(invalid, 204)]), link
    ])
    opened = openDebrid(movie, noVideo)
    check("real-debrid abre", opened, { url: "https://cdn.exemplo/filme.mkv", name: "filme.mkv" })
    check("escolhe so o filme", m.calls[3].body, "files=2")
    check("chave no cabecalho, nunca no endereco", [m.calls[0].token, Instr(1, m.calls[0].url, "t1")], ["t1", 0])
    script([say("GET", "/torrents/info/", [ok({ status: "downloaded", files: done, links: ["https://rd/1"] })]), say("GET", "/torrents?", [ok([{ id: "Y", hash: UCase(hash), status: "downloaded" }])]), link])
    check("aproveita o que ja esta na conta", [openDebrid(movie, noVideo).url, called("POST", "/addMagnet")], ["https://cdn.exemplo/filme.mkv", 0])
    script([say("GET", "/torrents/info/", [ok({ status: "dead", files: [] })]), say("GET", "/torrents?", [ok([])]), say("POST", "/addMagnet", [ok({ id: "X" }, 201)])])
    check("torrent morto e removido", [openDebrid(movie, noVideo).problem <> invalid, called("DELETE", "/torrents/delete/X")], [true, 1])
    script([say("GET", "/torrents?", [ok([])]), say("POST", "/addMagnet", [ok({ error: "x", error_code: 20 }, 403)])])
    check("sem assinatura", openDebrid(movie, noVideo).problem, "O Real-Debrid recusou: a conta precisa de assinatura ativa.")

    account = debridAccount()
    account.until = 0
    storeWrite("debrid", account)
    script([say("POST", "/token", [ok({ access_token: "t2", expires_in: 3600 })]), say("GET", "/user", [ok({ type: "premium" })])])
    check("renova o acesso vencido", [debridState(debridAccount()), debridAccount().token, debridAccount().refresh], ["active", "t2", "r1"])
    storeWrite("debrid", account)
    script([say("POST", "/token", [ok({ error_code: 8 }, 403)])])
    check("acesso retirado no site", debridState(debridAccount()), "denied")
    script([say("POST", "/token", [ok(invalid, 0)])])
    check("sem internet", debridState(debridAccount()), "down")

    ' TorBox
    script([say("POST", "/device/token", [ok({ success: false, error: "DEVICE_CODE_NOT_USED", data: invalid }, 400), ok({ success: true, data: { access_token: "tb" } })])])
    login = { service: "torbox", device: "d" }
    check("torbox espera e entra", [pollDebrid(login), pollDebrid(login), debridAccount().service], ["pending", "approved", "torbox"])
    mine = ok({ success: true, data: { id: 7, download_state: "cached", progress: 1, download_present: true, files: [{ id: 0, name: "p/filme.mkv", size: 5 }] } })
    script([say("POST", "/createtorrent", [ok({ success: true, data: { torrent_id: 7 } })]), say("GET", "/myitem", [mine]), say("GET", "/requestdl", [ok({ success: true, data: "https://cdn.exemplo/x" })])])
    check("torbox abre", openDebrid(movie, noVideo), { url: "https://cdn.exemplo/x", name: "filme.mkv" })
    check("torbox nao compartilha", Instr(1, m.calls[0].body, "name=" + Chr(34) + "seed" + Chr(34) + Chr(13) + Chr(10) + Chr(13) + Chr(10) + "3") > 0, true)
    script([say("POST", "/createtorrent", [ok({ success: false, error: "MONTHLY_LIMIT", data: {} }, 429)]), say("GET", "/mylist", [ok({ success: true, data: [] })])])
    check("torbox no limite", openDebrid(movie, noVideo).problem, "O limite da sua conta TorBox foi atingido por enquanto.")
    script([say("POST", "/createtorrent", [ok({ success: true, data: { queued_id: 3 } })])])
    check("torbox na fila", openDebrid(movie, noVideo).waiting, true)
    script([say("POST", "/checkcached", [ok({ success: true, data: [{ hash: UCase(hash) }] })])])
    check("torbox prontos", debridReady(debridAccount(), [hash, "outro"]), { "0123456789abcdef0123456789abcdef01234567": true })
    script([say("POST", "/createtorrent", [ok({ success: true, data: { torrent_id: 7 } })]), say("GET", "/myitem", [mine]), say("GET", "/requestdl", [ok({ success: true, data: "http://192.168.0.1/x" })])])
    check("link para dentro da casa e recusado", openDebrid(movie, noVideo).problem <> invalid, true)

    ' Premiumize
    script([say("GET", "/account/info", [ok({ status: "error", code: "authentication_failed" })])])
    check("chave errada nao e guardada", [connectPremiumize("k"), debridAccount().service], ["denied", "torbox"])
    script([say("GET", "/account/info", [ok({ status: "success", premium_until: invalid })])])
    check("premiumize sem assinatura", [connectPremiumize("k"), debridAccount().service], ["free", "premiumize"])
    script([say("POST", "/directdl", [ok({ status: "success", content: [{ path: "p/a.txt", size: 9, link: "https://pm.exemplo/a" }, { path: "p/f.mp4", size: 5, link: "https://pm.exemplo/f" }] })])])
    check("premiumize abre", openDebrid(movie, noVideo), { url: "https://pm.exemplo/f", name: "f.mp4" })
    script([say("POST", "/cache/check", [ok({ status: "success", response: [false, true] })])])
    check("premiumize prontos", debridReady(debridAccount(), ["aa", "bb"]), { bb: true })
    script([])
    check("consulta sem resposta nao vira nao", debridReady(debridAccount(), ["aa"]), invalid)
    ' ---- O que já está guardado na conta ----
    script([say("GET", "/item/listall", [ok({ status: "success", files: [
        { id: "a", name: "S.S01E02.mkv", size: 2000000, path: "Series/S/S.S01E02.mkv" }, { id: "b", name: "S.S01E01.mkv", size: 1000000, path: "Series/S/S.S01E01.mkv" }
        { id: "c", name: "leia.txt", size: 5, path: "Series/S/leia.txt" }, { id: "d", name: "Filme.mp4", size: 3000000000, path: "Filme.mp4" }
    ] })])])
    found = savedItems()
    check("premiumize junta a pasta", [found.list.count(), found.list[0].name, found.list[0].files.count(), found.list[0].files[0].id, found.list[1].size], [2, "S", 2, "b", "3,0 GB"])
    params = savedParams("premiumize", found.list[0], 1)
    check("episodio guardado", [params.video.episode, params.queue.count(), params.meta.id, params.video.id], [2, 2, "cloud:premiumize:a", "cloud:premiumize:a:a"])
    script([say("GET", "/item/details?id=a", [ok({ link: "https://pm.exemplo/s2", name: "S.S01E02.mkv" })])])
    check("premiumize abre o guardado", openSaved(params.stream.saved).url, "https://pm.exemplo/s2")
    script([say("GET", "/item/listall", [ok({ status: "error", code: "authentication_failed" })])])
    check("premiumize recusou", savedItems().problem <> invalid, true)

    storeWrite("debrid", { service: "torbox", token: "tb" })
    one = { id: 7, name: "Filme", size: 5000000, download_present: true, files: [{ id: 0, name: "p/filme.mkv", size: 5000000 }, { id: 1, name: "p/capa.jpg", size: 9 }] }
    script([say("GET", "/torrents/mylist", [ok({ success: true, data: [one, { id: 8, name: "Baixando", download_present: false, files: [] }] })]), say("GET", "/webdl/mylist", [ok({ success: true, data: [one] })]), say("GET", "/webdl/requestdl", [ok({ success: true, data: "https://cdn.exemplo/w" })])])
    found = savedItems()
    check("torbox lista os prontos", [found.list.count(), found.list[0].id, found.list[1].id, found.list[0].files.count()], [2, "torrents-7", "webdl-7", 1])
    check("torbox abre o guardado", [openSaved(savedParams("torbox", found.list[1], 0).stream.saved).url, Instr(1, m.calls[m.calls.count() - 1].url, "&web_id=7&file_id=0") > 0], ["https://cdn.exemplo/w", true])
    check("guardado em outro servico", openSaved({ service: "premiumize", item: "a", file: "a", name: "x" }).problem <> invalid, true)

    storeWrite("debrid", { service: "realdebrid", token: "t", refresh: "r", id: "i", secret: "s", until: nowSeconds() + 9000 })
    two = [{ id: 1, path: "/P/A.S01E01.mkv", bytes: 1, selected: 1 }, { id: 2, path: "/P/fora.mkv", bytes: 9, selected: 0 }, { id: 3, path: "/P/A.S01E02.mkv", bytes: 1, selected: 1 }]
    script([
        say("GET", "/torrents/info/", [ok({ status: "downloaded", files: two, links: ["https://rd/1", "https://rd/3"] })]), link
        say("GET", "/torrents?", [ok([{ id: "Y", filename: "A", bytes: 7000000, status: "downloaded" }, { id: "Z", filename: "B", status: "downloading" }])])
    ])
    found = savedItems()
    check("real-debrid lista os prontos", [found.list.count(), found.list[0].id, found.list[0].files], [1, "Y", invalid])
    found.list[0].files = savedFiles(found.list[0]).files
    check("so os arquivos escolhidos", found.list[0].files.count(), 2)
    openSaved(savedParams("realdebrid", found.list[0], 1).stream.saved)
    check("link do arquivo certo", m.calls[m.calls.count() - 1].body, "link=https%3A%2F%2Frd%2F3")
    check("episodio no nome", [episodeInName("Show.2x05.mkv"), episodeInName("Filme.1080p.x264.mkv").episode, episodeInName("S01.E03.mp4").episode], [{ season: 2, episode: 5 }, 0, 3])
    check("guardado nunca vai para a conta", isPrivateId("cloud:torbox:1"), true)

    storeDelete("debrid")
    check("sem conta", openDebrid(movie, noVideo).problem <> invalid, true)

    a = { url: "a", torrent: invalid, warning: "", quality: "1080p" }
    slow = { url: "", torrent: { hash: "h", file: 0 }, warning: "", quality: "1080p", ready: false }
    fast = { url: "", torrent: { hash: "i", file: 0 }, warning: "", quality: "1080p", ready: true }
    check("pronto no servico vale como link direto", nextStream([slow, fast], { a: true }, a).torrent.hash, "i")
    print "fim"
end sub
