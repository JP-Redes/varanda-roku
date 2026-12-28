' Telas do app no simulador, sem rede: cada passo começa quando as Tasks do anterior responderam.
sub init()
    m.global.addFields({ manifests: {}, blur: { uri: "", file: "", keep: "" }, syncBusy: false, syncHold: false, syncRequest: "", sourceFailed: {} })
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
        m.live = openView("LiveView", {})
    else if turn = 3 then
        groups = m.live.findNode("groups")
        grid = m.live.findNode("grid")
        check("grupos com maiuscula diferente", titles(groups), ["Guia de programação", "Buscar canal", "Atualizar canais", "Gerenciar listas", "Todos", "FILMES", "Filmes", "Outro"])
        groups.itemSelected = 6
        check("cada grupo com o seu canal", titles(grid), ["Canal Filmes"])
        m.live.callFunc("pressKey", "back")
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
        print "fim"
    end if
    return true
end function
