sub main()
    ' Renovar mantém perfil e addons do principal
    reset()
    signIn(2, true, -10)
    m.replies = [{ path: "grant_type=refresh", code: 200, json: { access_token: "novo", refresh_token: "r2", expires_in: 3600 } }]
    check("token novo", accessToken(), "novo")
    session = storeRead("session", {})
    check("sessao completa", [session.profile, session.usesPrimary, session.refresh], [2, true, "r2"])

    ' Sair durante a renovação não recria a sessão
    reset()
    signIn(1, false, -10)
    m.replies = [{ path: "grant_type=refresh", code: 200, json: { access_token: "novo", refresh_token: "r2" } }]
    m.onRequest = sub(path)
        clearAccount()
    end sub
    check("sem token apos sair", accessToken(), "")
    check("sessao segue apagada", signedIn(), false)

    ' Sessão recusada: dados só voltam para a mesma pessoa
    for each person in ["ana", "bia"]
        reset()
        storeWrite("trakt", { "3": { token: "t" } })
        signIn(3, true, -10)
        saveProgress(film("tt1"), movieVideo("tt1"), 10, 90)
        m.replies = [
            { path: "grant_type=refresh", code: 400, json: invalid }
            { path: "poll_tv", code: 200, json: [{ status: "approved" }] }
            { path: "exchange", code: 200, json: { access_token: tokenFor(person), refresh_token: "r9" } }
        ]
        accessToken()
        check("sessao recusada", signedIn(), false)
        check("login", pollLogin({ code: "c", nonce: "n" }).status, "approved")
        expected = [1, 1, 3]
        if person = "bia" then expected = [0, 0, 1]
        check("historico de " + person, storeRead("trakt", {}).count(), expected[1])
        check("dados com " + person, [loadProgress().count(), queueList().count(), storeRead("session", {}).profile], expected)
    end for

    ' Primeiro login: progresso velho da TV não sobe por cima do novo da conta
    reset()
    storeWrite("progress", [{ meta: film("velho"), video: movieVideo("velho"), position: 5, duration: 90, at: 1000 }, { meta: film("novo"), video: movieVideo("novo"), position: 5, duration: 90, at: 9000 }])
    m.replies = [
        { path: "poll_tv", code: 200, json: [{ status: "approved" }] }
        { path: "exchange", code: 200, json: { access_token: tokenFor("ana"), refresh_token: "r9" } }
        { path: "sync_pull_watch_progress", code: 200, json: [{ content_id: "velho", last_watched: 5000000 }, { content_id: "novo", last_watched: 5000000 }] }
    ]
    pollLogin({ code: "c", nonce: "n" })
    list = queueList()
    check("so o mais novo sobe", [list.count(), list[0].key, list[0].item.at], [1, "p:novo", 9000])

    ' Item recusado não prende os bons e sai na terceira vez
    reset()
    signIn()
    queueLibrary(film("bom"), true)
    queueLibrary(film("ruim"), true)
    m.replies = [{ path: "sync_push_library", code: 200, json: [], badId: "ruim" }]
    check("primeiro envio", pushOutbox(), false)
    check("so o ruim ficou", [queueList().count(), queueList()[0].key], [1, "l:ruim"])
    pushOutbox()
    pushOutbox()
    check("descartado", queueList().count(), 0)
    check("fila livre", pushOutbox(), true)
    queueLibrary(film("x"), true)
    m.offline = true
    pushOutbox()
    pushOutbox()
    pushOutbox()
    pushOutbox()
    check("queda de rede nao descarta", queueList().count(), 1)

    ' Escolha de perfil
    reset()
    signIn(1)
    m.replies = [{ path: "locks", code: 200, json: [{ profile_index: 2, pin_enabled: true }] }, { path: "verify", code: 200, json: [{ unlocked: false }] }]
    pick = { id: 2, locked: false, checked: false, usesPrimary: false, pin: "" }
    check("PIN novo descoberto", chooseProfile(pick).reason, "locked")
    pick.locked = true
    check("PIN errado", chooseProfile(pick).reason, "wrong")
    m.offline = true
    check("PIN sem internet", chooseProfile(pick).reason, "offline")
    check("troca sem internet", chooseProfile({ id: 3, locked: false, checked: false, usesPrimary: false, pin: "" }).reason, "offline")
    check("mesmo perfil sem internet", chooseProfile({ id: 1, locked: false, checked: false, usesPrimary: false, pin: "" }).ok, true)
    m.offline = false
    addAddon("https://meu.com")
    check("troca", chooseProfile({ id: 3, locked: false, checked: true, usesPrimary: true, pin: "" }).switched, true)
    check("volta", chooseProfile({ id: 1, locked: false, checked: true, usesPrimary: false, pin: "" }).ok, true)
    check("addon da TV sobrevive a troca", ownAddons(), ["https://meu.com"])

    ' Sair
    reset()
    signIn()
    queueLibrary(film("x"), true)
    m.offline = true
    check("sair avisa o que falta", [leaveAccount(false).ok, signedIn()], [false, true])
    check("sair mesmo assim", [leaveAccount(true).ok, signedIn(), queueList().count()], [true, false, 0])
    reset()
    signIn()
    leaveAccount(false)
    check("encerra no servidor", sentTo("/auth/v1/logout").count(), 1)
    print "fim"
end sub
