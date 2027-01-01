' TV ao vivo: esconder, renomear, ordenar, PIN, vistos há pouco, lembretes e o guia compactado.
sub main()
    reset()
    for each key in ["liveTune", "livePin", "iptvRecent", "reminders", "iptvGuide", "iptvGuide2"]
        storeDelete(key)
    end for
    list = []
    for each pair in [["A", "Filmes"], ["B", "FILMES"], ["C", "Adultos +18"], ["D", "Filmes"], ["E", "Kids"]]
        list.push({ name: pair[0], group: pair[1], url: "http://x/" + pair[0], logo: "" })
    end for
    check("sem escolhas nada muda", namesOf(tuneChannels(list, liveTune(), false)), ["A", "B", "C", "D", "E"])

    closed = tuneChannels(list, liveTune(), true)
    check("com PIN, o adulto some de Todos", namesOf(closed), ["A", "B", "D", "E"])
    check("e fica só no grupo dele", closed.secret["Adultos +18"], 1)
    tuneSet("locked", "Kids", true)
    tuneSet("locked", "Adultos +18", false)
    check("grupo protegido e grupo liberado", namesOf(tuneChannels(list, liveTune(), true)), ["A", "B", "C", "D"])
    storeDelete("liveTune")

    tuneSet("hidden", channelKey(list[0]), true)
    tuneSet("groupsHidden", "FILMES", true)
    check("esconde canal e grupo, sem confundir maiúsculas", namesOf(tuneChannels(list, liveTune(), false)), ["C", "D", "E"])
    tuneSet("hidden", channelKey(list[0]))
    check("mostra de novo", namesOf(tuneChannels(list, liveTune(), false)), ["A", "C", "D", "E"])
    tuneSet("names", channelKey(list[3]), "Canal do Zé")
    done = tuneChannels(list, liveTune(), false).list[2]
    check("outro nome", [done.name, done.given, list[3].name], ["Canal do Zé", "D", "D"])
    check("a chave continua a mesma", channelKey(done), channelKey(list[3]))
    check("o guia usa o nome original", guideChannel(done).name, "D")
    storeDelete("liveTune")

    check("mover", [moved(["a", "b", "c"], 2, 0), moved(["a", "b", "c"], 0, 1), moved(["a", "b", "c"], 0, 9)], [["c", "a", "b"], ["b", "a", "c"], ["b", "c", "a"]])
    check("guarda a ordem", pinOrder("first", [channelKey(list[4]), channelKey(list[0]), "x"], 1), true)
    check("canais na ordem da pessoa", namesOf(tuneChannels(list, liveTune(), false)), ["E", "A", "B", "C", "D"])
    check("longe demais", pinOrder("first", [], 50), false)
    pinOrder("groupsFirst", ["Kids"], 0)
    check("grupos na ordem da pessoa", groupOrder(["Filmes", "Kids", "Ação"], liveTune())[0], "Kids")
    for i = 1 to 70
        tuneSet("hidden", "canal" + i.toStr(), true)
    end for
    check("teto da lista", [liveTune().hidden.count(), liveTune().hidden[0]], [50, "canal70"])
    storeDelete("liveTune")

    check("adultos pelo nome", [isAdult("Canais Adultos"), isAdult("XXX"), isAdult("+18"), isAdult("Filmes 2018"), isAdult("Kids")], [true, true, true, false, false])
    check("sem PIN", [hasLivePin(), livePinIs("")], [false, false])
    storeWrite("livePin", pinDigest("1234"))
    check("PIN confere", [livePinIs("1234"), livePinIs("4321"), Instr(1, storeRead("livePin", ""), "1234") = 0], [true, false, true])
    touchRecent(list[2])
    check("adulto não entra em vistos há pouco", storeRead("iptvRecent", []), [])
    storeDelete("livePin")
    touchRecent(list[0])
    touchRecent(list[4])
    touchRecent(list[0])
    check("vistos há pouco, o último antes", namesOf({ list: channelsByKey(list, storeRead("iptvRecent", [])) }), ["A", "E"])

    now = nowSeconds()
    show = { title: "Jogo", start: now + 600 }
    check("cria o lembrete", [toggleReminder(list[0], show), hasReminder(list[0], show.start)], [true, true])
    check("ainda não é hora", nextReminder(storeRead("reminders", []), now).due, invalid)
    turn = nextReminder(storeRead("reminders", []), now + 545)
    check("um minuto antes", [turn.due.title, turn.left.count()], ["Jogo", 0])
    check("a TV estava desligada", nextReminder(storeRead("reminders", []), now + 9000), { due: invalid, left: [] })
    check("tira o lembrete", [toggleReminder(list[0], show), storeRead("reminders", []).count()], [false, 0])

    check("tentativas de reconexão", [retryWait(0), retryWait(4), retryWait(5)], [1, 20, 0])

    storeWrite("iptvGuide", "http://a/guia.xml")
    storeWrite("iptvGuide2", "http://b/guia.xml.gz")
    check("dois guias", guideSources(), ["http://a/guia.xml", "http://b/guia.xml.gz"])
    print "fim"
end sub

function namesOf(result as object) as object
    names = []
    for each channel in result.list
        names.push(channel.name)
    end for
    return names
end function
