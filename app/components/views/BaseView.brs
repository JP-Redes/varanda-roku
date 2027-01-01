sub onShow(unused = invalid as dynamic)
end sub

sub onHide(unused = invalid as dynamic)
end sub

sub onClose(unused = invalid as dynamic)
end sub

sub onSynced(unused = invalid as dynamic)
end sub

sub go(name as string, params = {} as object)
    m.top.nav = { to: name, params: params }
end sub

function startTask(action as string, params as object, onResult as string) as object
    task = CreateObject("roSGNode", "ApiTask")
    task.action = action
    task.params = params
    task.observeField("result", onResult)
    task.control = "run"
    return task
end function

' O vídeo que a Task "prepare" deixou pronto, no formato do nó Video.
function playable(result as object, given as dynamic) as object
    content = CreateObject("roSGNode", "ContentNode")
    content.url = result.url
    content.streamFormat = result.format
    if hasPrefix(result.url, "https://") then
        content.HttpCertificatesFile = "common:/certs/ca-bundle.crt"
    end if
    headers = []
    for each list in [given, result.headers]
        if list <> invalid then
            for each name in list
                headers.push(name + ":" + toText(list[name]))
            end for
        end if
    end for
    ' Mesmo vazia: sem o campo, a Roku repete os cabeçalhos do vídeo anterior.
    content.HttpHeaders = headers
    return content
end function

sub showDialog(title as string, message as string, buttons = ["OK"] as object, onButton = "closeDialog" as string)
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = title
    dialog.message = [message]
    dialog.buttons = buttons
    dialog.observeField("buttonSelected", onButton)
    m.top.getScene().dialog = dialog
end sub

sub closeDialog()
    dialog = m.top.getScene().dialog
    if dialog <> invalid then dialog.close = true
end sub

' Teclado de PIN; o retorno lê scene.dialog.pin quando o botão 0 é escolhido.
sub askPin(name as string, onButton as string)
    pinDialog(txt("PIN de ") + plainText(name), onButton)
end sub

sub pinDialog(title as string, onButton as string)
    dialog = CreateObject("roSGNode", "StandardPinPadDialog")
    dialog.title = title
    dialog.buttons = [txt("Entrar"), txt("Cancelar")]
    dialog.observeField("buttonSelected", onButton)
    m.top.getScene().dialog = dialog
end sub

function pinMessage(status as string) as string
    if status = "offline" then return txt("Sem internet para conferir o PIN. Verifique a conexão e tente de novo.")
    return txt("PIN incorreto. Tente de novo.")
end function

' Linha de MarkupList desenhada por ListItem.
function listNode(title as string, detail = "" as string, extra = {} as object) as object
    node = CreateObject("roSGNode", "ContentNode")
    node.title = title
    fields = { detail: detail, badge: "", thumb: "", kind: "", section: "", dim: false, data: {} }
    fields.append(extra)
    node.addFields(fields)
    return node
end function

' Ícone dos itens de Ajustes, no mesmo quadro dos serviços (tools/make_service_icons.py).
function glyph(name as string) as string
    return "pkg:/images/it_" + name + ".png"
end function

' Filtro com a largura do próprio texto, para fileiras com variableWidthItems.
function pill(text as string, kind as string, data as object) as object
    node = listNode(text, "", { dim: true, kind: kind, data: data })
    if m.ruler = invalid then
        m.ruler = CreateObject("roSGNode", "Label")
        m.ruler.font = face("strong", 30)
    end if
    m.ruler.text = text
    wide = m.ruler.boundingRect().width + 60
    if wide < 120 then wide = 120
    if wide > 660 then wide = 660
    node.addFields({ FHDItemWidth: wide })
    return node
end function

function listRoot() as object
    return CreateObject("roSGNode", "ContentNode")
end function

' Grupo de uma lista. A Roku só desenha os títulos dela com o foco fixo, que dá a volta na lista;
' por isso o primeiro item de cada grupo leva o título junto (ListItem.brs) e ocupa uma linha mais alta.
function listSection(root as object, title as string) as object
    section = root.createChild("ContentNode")
    section.title = title
    return section
end function

' Passa os grupos para a lista, um item depois do outro.
sub fillGroups(list as object, root as object)
    flat = listRoot()
    for each section in root.getChildren(-1, 0)
        first = section.getChild(0)
        if first <> invalid then first.section = section.title
        flat.appendChildren(section.getChildren(-1, 0))
    end for
    fitRows(list, flat)
    list.content = flat
end sub

sub fitRows(list as object, flat as object)
    heights = []
    for each item in flat.getChildren(-1, 0)
        if item.section <> "" then heights.push(list.itemSize[1] + 51) else heights.push(list.itemSize[1])
    end for
    list.rowHeights = heights
    ' A Roku corta a lista na altura das primeiras linhas: mais abaixo, com mais títulos à vista, a última sairia pela metade.
    width = list.itemSize[0]
    y = list.translation[1]
    fades = width = 1080
    tall = windowHeight(heights, list.numRows, list.itemSpacing[1])
    if fades then tall = 1080 - y
    list.itemClippingRect = [0, 0, width, tall]
    if not fades then return
    ' Nas telas inteiras, a linha que vem depois some aos poucos na borda da TV.
    if m.fade = invalid then
        m.fade = CreateObject("roSGNode", "Poster")
        m.fade.uri = "pkg:/images/sombra.png"
        m.fade.width = width
        m.fade.height = 84
        m.fade.blendColor = corBase()
        m.fade.translation = [list.translation[0], 996]
        m.top.appendChild(m.fade)
    end if
    m.fade.visible = heights.count() > list.numRows
end sub

' A maior altura que "rows" linhas seguidas ocupam.
function windowHeight(heights as object, rows as integer, gap as float) as float
    best = 0
    for i = 0 to heights.count() - 1
        total = 0
        for j = i to i + rows - 1
            if j < heights.count() then total = total + heights[j] + gap
        end for
        if total > best then best = total
    end for
    return best
end function

function itemsOf(list as object) as object
    return list.content.getChildren(-1, 0)
end function

function itemAtIndex(list as object, index as integer) as dynamic
    return list.content.getChild(index)
end function

' Troca o conteúdo sem tirar o foco do lugar.
sub refillGroups(list as object, root as object)
    focused = list.itemFocused
    fillGroups(list, root)
    if focused > 0 and focused < itemsOf(list).count() then list.jumpToItem = focused
end sub

' "3 de 11" ao lado do título e, à direita, o que o item em foco faz.
sub describe(item as dynamic, index as integer)
    if item = invalid then return
    m.place.text = (index + 1).toStr() + txt(" de ") + itemsOf(m.list).count().toStr()
    m.sideTitle.text = item.title
    m.sideText.text = item.about
    ' O título pode ocupar uma ou duas linhas: o texto fica sempre à mesma distância dele.
    top = m.sideTitle.translation
    m.sideText.translation = [top[0], top[1] + m.sideTitle.boundingRect().height + 18]
end sub

' ---- Menu do alto (nó "menu", items/Menu) ----

sub useMenu(current as string)
    m.menu = m.top.findNode("menu")
    m.menu.current = current
    m.menu.observeField("chosen", "onMenu")
end sub

' Teclas que a tela não usou: para cima e, no começo da linha, para a esquerda levam ao menu; para baixo e Voltar devolvem o foco à tela.
function menuKey(key as string) as boolean
    if m.menu.hasFocus() then
        if key <> "down" and key <> "back" then return false
        settleFocus()
        return true
    end if
    if key <> "up" and key <> "left" then return false
    m.menu.setFocus(true)
    return true
end function

sub settleFocus()
end sub

sub onMenu()
    id = m.menu.chosen
    if id = m.menu.current then
        settleFocus()
    else
        leaveByMenu()
    end if
end sub

sub leaveByMenu()
    id = m.menu.chosen
    views = { buscar: "SearchView", aovivo: "LiveView", biblioteca: "LibraryView", ajustes: "AccountView", perfil: "ProfilesView" }
    ' As telas do menu ficam sempre logo acima do Início.
    if views[id] <> invalid then m.top.nav = { to: views[id], params: {}, pop: 9 } else openSection(id)
end sub

' Início, Filmes e Séries são a mesma tela, a primeira da pilha.
sub openSection(id as string)
    m.top.nav = { pop: 9, section: id }
end sub

' Usado só pelo roteiro de teste para exercitar as teclas tratadas pela tela.
function pressKey(key as string) as boolean
    handled = onKeyEvent(key, true)
    onKeyEvent(key, false)
    return handled
end function

function onKeyEvent(key as string, press as boolean) as boolean
    return false
end function

' Anima um campo de um nó identificado; repetir a chamada recomeça do novo ponto.
sub glide(node as object, field as string, fromValue as dynamic, toValue as dynamic, seconds = 0.28 as float)
    if m.motions = invalid then m.motions = {}
    key = node.id + "." + field
    motion = m.motions[key]
    if motion = invalid then
        motion = m.top.createChild("Animation")
        motion.easeFunction = "outCubic"
        kind = "FloatFieldInterpolator"
        if isArray(toValue) then kind = "Vector2DFieldInterpolator"
        path = motion.createChild(kind)
        path.key = [0, 1]
        path.fieldToInterp = key
        m.motions[key] = motion
    end if
    motion.control = "stop"
    motion.duration = seconds
    motion.getChild(0).keyValue = [fromValue, toValue]
    motion.control = "start"
end sub

' Título grande que diminui para caber.
sub setHeadline(node as object, text as string, large as integer)
    node.font = face("display", headlineSize(text, large), text)
    node.text = text
end sub

' Troca o fundo com dissolução, usando dois pôsteres alternados ("back0" e "back1").
sub setBackdrop(uri as string)
    if m.backUri = uri then return
    if m.backUri = invalid then
        m.backIndex = 0
        for i = 0 to 1
            m.top.findNode("back" + i.toStr()).observeField("loadStatus", "onBackdropLoad")
        end for
        m.top.findNode("shade").blendColor = corBase()
    end if
    m.backUri = uri
    m.backIndex = 1 - m.backIndex
    front = m.top.findNode("back" + m.backIndex.toStr())
    old = m.top.findNode("back" + (1 - m.backIndex).toStr())
    if old.opacity > 0 then glide(old, "opacity", old.opacity, 0.0, 0.5)
    if front.opacity > 0 then glide(front, "opacity", 0.0, 0.0, 0.01)
    front.opacity = 0
    front.uri = ""
    front.uri = uri
end sub

sub onBackdropLoad(event as object)
    node = event.getRoSGNode()
    if event.getData() = "ready" and node.uri = m.backUri then glide(node, "opacity", 0.0, 1.0, 0.6)
end sub

function backdropOf(meta as object) as string
    uri = toText(meta.background)
    if uri = "" and hasPrefix(meta.id, "tt") then uri = "https://images.metahub.space/background/medium/" + meta.id + "/img"
    return uri
end function

' Mostra o logo do título quando existe; o nome em texto aparece se não houver logo.
sub showTitle(meta as object, size as integer)
    if m.titleArt = invalid then
        m.titleArt = m.top.findNode("titleArt")
        m.titleArt.observeField("loadStatus", "onTitleArt")
    end if
    setHeadline(m.title, meta.name, size)
    uri = toText(meta.logo)
    if uri = "" and hasPrefix(meta.id, "tt") then uri = "https://images.metahub.space/logo/medium/" + meta.id + "/img"
    ' O mesmo endereço não é pedido de novo, então não haverá outro aviso de pronto ou de falha.
    if uri <> "" and uri = m.titleArt.uri then
        if m.titleArt.loadStatus = "ready" then
            m.title.visible = false
            return
        else if m.titleArt.loadStatus = "failed" then
            m.titleArt.visible = false
            m.title.visible = true
            return
        end if
    end if
    m.titleArt.visible = false
    m.title.visible = uri = ""
    m.titleArt.uri = uri
end sub

sub onTitleArt()
    status = m.titleArt.loadStatus
    if status = "failed" then
        m.title.visible = true
        onTitleReady()
    end if
    if status <> "ready" or m.titleArt.bitmapWidth <= 0 or m.titleArt.bitmapHeight <= 0 then return
    ' Cabe em 660 x 162, alinhado à esquerda e à base.
    share = 660 / m.titleArt.bitmapWidth
    if 162 / m.titleArt.bitmapHeight < share then share = 162 / m.titleArt.bitmapHeight
    m.titleArt.width = m.titleArt.bitmapWidth * share
    m.titleArt.height = m.titleArt.bitmapHeight * share
    m.titleArt.translation = [0, m.title.translation[1] + m.title.height - m.titleArt.height]
    m.titleArt.visible = true
    m.title.visible = false
    onTitleReady()
end sub

sub onTitleReady()
end sub

' Tela de espera com a capa do episódio, ou o fundo do título quando não há capa.
sub showLoader(loader as object, meta as object, video as object)
    loader.title = meta.name
    logo = toText(meta.logo)
    if logo = "" and hasPrefix(meta.id, "tt") then logo = "https://images.metahub.space/logo/medium/" + meta.id + "/img"
    loader.logo = logo
    picture = toText(video.thumbnail)
    if picture = "" then picture = backdropOf(meta)
    loader.picture = picture
    if episodeCode(video) <> "" then loader.line = episodeCode(video) + "     " + video.title
    loader.active = true
    announce(txt("Carregando ") + meta.name)
end sub

' ---- Aviso com botão (nó "help", items/Aviso) ----

sub offerHelp(message as string, button as string, kind = "vazio" as string)
    help = m.top.findNode("help")
    help.kind = kind
    help.message = message
    help.button = button
    help.visible = true
    m.said = ""
    announce(message + " " + button)
end sub

' Diz quais addons não responderam; com muitos, os três primeiros e o total.
function missingText(names as object) as string
    if names.count() = 0 then return ""
    if names.count() = 1 then return txt("O addon ") + names[0] + txt(" não respondeu.")
    shown = []
    for i = 0 to names.count() - 1
        if i < 3 then shown.push(names[i])
    end for
    text = txt("Não responderam: ") + shown.join(", ")
    if names.count() > 3 then text = text + txt(" e mais ") + (names.count() - 3).toStr()
    return text + "."
end function

function failText(count as integer) as string
    if count = 1 then return txt("1 addon não respondeu.")
    return count.toStr() + txt(" addons não responderam.")
end function

function formatDate(iso as string) as string
    return dateIn(iso, appLanguage())
end function

' ---- Guia de Áudio ----
' As listas da Roku têm foco próprio; o que o app desenha sozinho precisa ser falado por aqui.

sub announce(text as string)
    if text = "" or text = m.said then return
    m.said = text
    if m.voice = invalid then m.voice = CreateObject("roAudioGuide")
    if m.voice <> invalid then m.voice.Say(text, true, false)
end sub

' Muda um texto de estado e o anuncia, mesmo que repita o anterior.
sub tell(label as object, text as string)
    label.text = text
    m.said = ""
    announce(text)
end sub
