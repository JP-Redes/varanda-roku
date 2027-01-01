' Telas do app no simulador, sem rede: cada passo começa quando as Tasks do anterior responderam.
sub init()
    m.global.addFields({ manifests: {}, blur: { uri: "", file: "", keep: "" }, syncBusy: false, syncHold: false, syncRequest: "", sourceFailed: {}, streak: 0, liveOpen: false, accent: "" })
    storeWrite("addons", [])
    storeWrite("language", "pt")
end sub

sub check(name as string, value as dynamic, expected as dynamic)
    if FormatJson(value) = FormatJson(expected) then print "ok "; name else print "FALHOU "; name; ": "; FormatJson(value); " esperado "; FormatJson(expected)
end sub

function openView(name as string, params as object) as object
    view = CreateObject("roSGNode", name)
    m.top.appendChild(view)
    view.params = params
    view.active = true
    view.callFunc("onShow")
    return view
end function

function titles(list as object) as object
    names = []
    for each item in list.content.getChildren(-1, 0)
        names.push(item.title)
    end for
    return names
end function

function ready(turn as integer) as boolean
    if turn = 2 then return m.detail.findNode("title").visible
    if turn = 3 then return m.live.findNode("groups").content.getChildCount() > 0
    return true
end function

function advance(turn as integer) as boolean
    if turn = 1 then
        m.detail = openView("DetailView", { meta: { id: "zz1", type: "movie", name: "Título", logo: "pkg:/nao_existe.png", poster: "", description: "", background: "pkg:/images/shade.png" } })
    else if turn = 2 then
        ' O logo falhou antes de os detalhes chegarem.
        check("nome no lugar do logo que falhou", m.detail.findNode("title").visible, true)

        lista = "http://exemplo.invalid/lista.m3u"
        storeWrite("iptv", [lista])
        list = []
        for each group in ["Filmes", "FILMES", "Outro"]
            list.push({ name: "Canal " + group, logo: "", group: group, url: "http://exemplo.invalid/" + group + ".m3u8", agent: "", referer: "", guide: "" })
        end for
        cacheWrite("iptv2|" + lista, { list: list, full: false, guides: [] }, 3600)
        storeWrite("iptvRecent", [channelKey(list[1])])
        m.live = openView("LiveView", {})
    else if turn = 3 then
        groups = m.live.findNode("groups")
        grid = m.live.findNode("grid")
        check("grupos com maiuscula diferente", titles(groups), ["Guia de programação", "Buscar canal", "Atualizar canais", "Gerenciar listas", "Ajustes da TV ao vivo", "Vistos há pouco", "Todos", "FILMES", "Filmes", "Outro"])
        check("abre nos vistos há pouco", titles(grid).count(), 1)
        ' O foco sempre passa por "Vistos há pouco" a caminho do guia: ele não pode decidir os canais.
        groups.itemSelected = 0
        check("guia sem grupo aberto traz todos", m.live.nav.params.channels.count(), 3)
        groups.itemSelected = 8
        check("cada grupo com o seu canal", titles(grid), ["Canal Filmes"])
        m.live.callFunc("pressKey", "back")
        groups.itemSelected = 0
        check("guia do grupo em que a pessoa entrou", m.live.nav.params.channels.count(), 1)
        ' Atualizar canais e, durante a espera, direita e *.
        groups.itemSelected = 2
        m.live.callFunc("pressKey", "right")
        m.live.callFunc("pressKey", "options")
        check("teclas durante a espera", grid.content.getChildCount(), 0)
        check("nada virou favorito", storeRead("iptvFavorites", []).count(), 0)

        ' O menu do topo: marca a seção aberta e leva às outras.
        menu = m.live.findNode("menu")
        check("menu na seção aberta", menu.pointed, "aovivo")
        check("foto do perfil à vista sem o menu em uso", menu.findNode("me").opacity, 1)
        check("foto do menu cortada em círculo", menu.findNode("me").findNode("photo").getParent().subtype(), "MaskGroup")
        menu.chosen = "biblioteca"
        check("menu abre outra tela", m.live.nav, { to: "LibraryView", params: {}, pop: 9 })
        menu.chosen = "series"
        check("menu volta ao Início já na seção", m.live.nav, { pop: 9, section: "series" })

        ' Aviso: a primeira frase vira título e o resto, explicação.
        notice = m.top.createChild("Aviso")
        notice.width = 1300
        notice.button = "Tentar de novo"
        notice.message = "A busca não respondeu. Confira a internet."
        check("título do aviso", notice.findNode("title").text, "A busca não respondeu")
        check("explicação do aviso", notice.findNode("text").text, "Confira a internet.")
        check("botão do aviso", notice.findNode("action").visible, true)

        ' Busca: as recentes no lugar do convite para explorar, e o convite de volta quando elas são apagadas.
        saveSearches(["Duna"])
        search = openView("SearchView", {})
        recent = search.findNode("recent")
        check("buscas recentes na tela", titles(recent), ["Duna", "Explorar", "Apagar buscas recentes"])
        recent.itemSelected = 1
        check("recentes levam ao Explorar", search.nav.to, "ExploreView")
        recent.itemSelected = 2
        check("recentes apagadas", [recent.visible, search.findNode("help").visible], [false, true])

        ' Nota: só em título que o Trakt ou o Simkl conectado conhece.
        check("sem conta não há nota", scoreSites({ id: "tt1", type: "movie" }), [])
        storeWrite("appKeys", { trakt: { id: "a", secret: "" } })
        saveHistory("trakt", { token: "t", refresh: "r", until: nowSeconds() + 999999 })
        check("com conta há nota", scoreSites({ id: "tt1", type: "movie" }), ["trakt"])
        score = openView("ScoreView", { meta: { id: "zz1", type: "movie", name: "Título", background: "pkg:/images/shade.png" }, score: 8 })
        check("tirar a nota só com nota", score.findNode("actions").visible, true)
        check("dez notas", score.findNode("numbers").getChildCount(), 10)

        ' Marcar como visto: o que estava nos créditos sai de Continuar assistindo.
        saveProgress({ id: "zz1", type: "movie", name: "Título" }, { id: "zz1", season: 0, episode: 0, title: "Título" }, 80, 90)
        m.detail.callFunc("onShow")
        row = m.detail.findNode("actions")
        check("botão de marcar como visto", [row.items[0].label, row.items[1].action], ["Continuar", "finish"])
        row.chosen = "finish"
        m.top.dialog.buttonSelected = 1
        check("visto sai do que está pela metade", [findProgress("zz1"), row.items[0].label, row.items[1].action], [invalid, "Assistir", "library"])
        print "fim"
    end if
    return true
end function
