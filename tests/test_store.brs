sub main()
    ' O Início muda quando muda o perfil ou as coleções da conta, mesmo com os addons iguais.
    reset()
    signIn(1, true)
    first = homeSignature()
    storeWrite("collectionsMark", { "2": "x" })
    check("colecao de outro perfil nao muda", homeSignature() = first, true)
    signIn(2, true)
    second = homeSignature()
    storeWrite("collectionsMark", { "2": "y" })
    check("perfil e colecoes mudam o inicio", [first <> second, homeSignature() <> second], [true, true])

    reset()
    ' Fila: data original, sem pôster no progresso, item trocado durante o envio continua
    signIn()
    queueProgress({ meta: film("tt1"), video: movieVideo("tt1"), position: 5, duration: 90, at: 1000 })
    first = queueList()[0]
    check("fila mantem a data", first.item.at, 1000)
    check("fila sem poster no progresso", first.item.meta.poster, invalid)
    enqueue("p:tt1", { kind: "progress", meta: film("tt1"), video: movieVideo("tt1"), position: 50, duration: 90 })
    queueForget(first)
    check("versao nova segue na fila", queueList()[0].item.position, 50)
    check("sem data usa agora", queueList()[0].item.at > 1000, true)
    for i = 1 to 80
        enqueue("w:serie:" + i.toStr(), { kind: "watched", at: 2000 + i, meta: film("serie-com-um-id-bem-comprido"), video: { id: "serie:1:" + i.toStr(), season: 1, episode: i, title: "Um episodio com titulo longo" } })
    end for
    size = 0
    newest = false
    for each entry in queueList()
        size = size + Len(entry.raw)
        if entry.key = "w:serie:80" then newest = true
    end for
    check("fila tem teto", size <= 10000, true)
    check("fila guarda os novos", newest, true)

    ' Formato antigo da fila
    reset()
    signIn()
    storeWrite("outbox", { "l:tt9": { kind: "libraryDel", meta: film("tt9"), at: 7 } })
    check("fila antiga migrada", queueList()[0].key, "l:tt9")
    check("fila antiga apagada", storeRead("outbox", invalid), invalid)

    ' Addons desta TV por perfil
    reset()
    signIn(1)
    storeWrite("addons", ["https://a.com"])
    storeWrite("ownAddons", ["https://velho.com"])
    addAddon("https://meu.com")
    check("lista antiga migrada", ownAddons("1"), ["https://velho.com", "https://meu.com"])
    clearLocal()
    check("troca de perfil nao apaga", ownAddons("1"), ["https://velho.com", "https://meu.com"])
    check("lista padrao inclui os proprios", loadAddons().count(), 4)
    removeAddon("https://MEU.com")
    check("remover ignora maiusculas", ownAddons("1"), ["https://velho.com"])
    clearAccount()
    check("sair apaga os proprios", ownAddons("1"), [])
    addAddon("https://solto.com")
    signIn(2)
    adoptOwn("2")
    check("addon de antes do login vai para o perfil", ownAddons("2"), ["https://solto.com"])
    check("e sai da lista solta", ownAddons("0"), [])

    ' Vistos
    marks = addMark("|1:1|", { season: 1, episode: 2 }, 500)
    check("marca com data", marks, "500|1:1|1:2|")
    check("visto", isWatched(marks, { season: 1, episode: 1 }), true)
    check("data nao vira episodio", isWatched("11:1|2:2|", { season: 11, episode: 1 }), false)
    check("nao repete", addMark(marks, { season: 1, episode: 2 }, 400), marks)
    check("corte guarda as recentes", trimWatched({ velha: "100|1:1|", nova: "900|1:1|", semdata: "|1:1|" }, 20), { nova: "900|1:1|" })

    ' O que mudou na TV durante a sincronização vence
    reset()
    signIn()
    queueProgress({ meta: film("a"), video: movieVideo("a"), position: 70, duration: 90, at: 50 })
    enqueue("p:b", { kind: "progressDel", key: "b" })
    list = keepPending([{ meta: film("a"), position: 1, at: 10 }, { meta: film("b"), at: 20 }, { meta: film("c"), at: 90 }], [{ meta: film("a"), position: 70, at: 50 }], "p:", 24)
    check("mescla", [list.count(), list[0].meta.id, list[1].position], [2, "c", 70])

    ' Buscas recentes: seis por perfil, sem repetir e sem os começos do que a pessoa continuou a digitar
    reset()
    signIn(1, true)
    for each query in ["matrix", "du", "duna", " Duna 2 ", "x", "Matrix"]
        noteSearch(query)
    end for
    check("buscas recentes", recentSearches(), ["Matrix", "Duna 2"])
    for i = 1 to 9
        noteSearch("filme " + i.toStr() + "!")
    end for
    check("so as ultimas seis", [recentSearches().count(), recentSearches()[0]], [6, "filme 9!"])
    signIn(2, true)
    check("cada perfil com as suas", recentSearches(), [])
    noteSearch("outra")
    saveSearches([])
    signIn(1, true)
    check("apagar so as do perfil", recentSearches().count(), 6)
    clearAccount()
    check("sair da conta apaga", storeRead("searches", invalid), invalid)
    print "fim"
end sub
