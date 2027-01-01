' Arquivos guardados no Real-Debrid, TorBox ou Premiumize. Dois níveis: os itens da conta e os vídeos de um item.
sub init()
    for each id in ["title", "path", "note", "list", "wait", "help"]
        m[id] = m.top.findNode(id)
    end for
    m.list.content = listRoot()
    m.list.observeField("itemSelected", "onSelected")
    m.help.observeField("chosen", "onHelp")
    m.items = []
    m.shown = []
    m.query = ""
    m.item = invalid
    m.problem = ""
end sub

sub onShow(unused = invalid as dynamic)
    if m.task = invalid or m.settingUp = true then
        m.settingUp = false
        load()
    end if
    if m.item <> invalid then showFiles()
    ' Antes do aviso: depois dele, a lista tomaria o foco por baixo.
    settleFocus()
    failure = m.global.sourceFailed
    if failure <> invalid and failure.reason <> invalid then
        m.global.sourceFailed = {}
        showDialog(txt("Este vídeo não abriu"), failure.reason, [txt("Ver os arquivos")], "onFailRead")
    end if
end sub

sub settleFocus()
    if m.help.visible then m.help.setFocus(true) else m.list.setFocus(true)
end sub

sub onFailRead()
    closeDialog()
    settleFocus()
end sub

sub load()
    account = debridAccount()
    m.title.text = txt("Meus arquivos")
    if account <> invalid then m.title.text = txt("Meus arquivos no ") + debridName(account.service)
    m.help.visible = false
    showWait(true)
    m.task = startTask("savedItems", {}, "onItems")
end sub

sub showWait(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

sub onItems(event as object)
    result = event.getData()
    showWait(false)
    m.items = result.list
    m.service = toText(result.service)
    m.problem = toText(result.problem)
    showItems()
    ' Vindo de Continuar assistindo: abre direto o item daquele vídeo.
    wanted = toText(m.top.params.item)
    m.top.params = {}
    if wanted = "" then return
    for each item in m.items
        if savedId(m.service, item.id) = wanted then
            openItem(item)
            return
        end if
    end for
    if m.problem = "" then showDialog(txt("Este vídeo não está mais aqui"), txt("Ele saiu da sua conta ou está em outro serviço."), ["OK"], "onFailRead")
end sub

sub showItems()
    m.item = invalid
    m.shown = []
    root = listRoot()
    for each item in m.items
        if m.query = "" or Instr(1, LCase(item.name), LCase(m.query)) > 0 then
            m.shown.push(item)
            badge = item.size
            if item.files <> invalid and item.files.count() > 1 then badge = item.files.count().toStr() + txt(" vídeos") + "     " + badge
            root.appendChild(listNode(plainText(item.name), "", { badge: badge, icon: glyph("filme") }))
        end if
    end for
    m.list.content = root
    m.path.text = ""
    if m.items.count() > 0 then m.path.text = countText(m.shown.count())
    if m.query <> "" then m.path.text = txt("Busca: ") + m.query + "     " + m.path.text
    m.note.text = txt("* busca pelo nome")
    m.note.visible = m.items.count() > 0
    m.help.visible = false
    if m.items.count() = 0 then
        if m.problem = "" then
            offerHelp(txt("Ainda não há vídeos guardados na sua conta. O que você abrir pelo serviço aparece aqui."), txt("Atualizar"))
        else if debridAccount() = invalid then
            offerHelp(m.problem, txt("Abrir serviços"), "erro")
        else
            offerHelp(m.problem, txt("Tentar de novo"), "erro")
        end if
    else if m.shown.count() = 0 then
        offerHelp(txt("Nenhum arquivo com esse nome."), txt("Ver todos"))
    end if
    if m.top.active then settleFocus()
end sub

function countText(count as integer) as string
    if count = 1 then return txt("1 item")
    return count.toStr() + txt(" itens")
end function

sub onHelp()
    if m.items.count() > 0 then
        m.query = ""
        showItems()
    else if debridAccount() = invalid then
        m.settingUp = true
        go("ServicesView", { pick: "realdebrid", look: true })
    else
        load()
    end if
end sub

sub onSelected()
    if m.item = invalid then
        m.back = m.list.itemSelected
        openItem(m.shown[m.back])
    else
        play(m.list.itemSelected)
    end if
end sub

sub openItem(item as object)
    if item.files <> invalid then
        enter(item)
        return
    end if
    showWait(true)
    m.opening = item
    m.fileTask = startTask("savedFiles", { item: item }, "onFiles")
end sub

sub onFiles(event as object)
    ' A pessoa já escolheu outro item: vale só a resposta do último.
    if not event.getRoSGNode().isSameNode(m.fileTask) then return
    showWait(false)
    if not m.top.active then return
    result = event.getData()
    if result.problem <> invalid then
        showDialog(txt("Não consegui abrir"), result.problem, ["OK"], "onFailRead")
        return
    end if
    m.opening.files = result.files
    if result.files.count() = 0 then
        showDialog(txt("Nenhum vídeo aqui"), txt("Este item só tem outros tipos de arquivo."), ["OK"], "onFailRead")
        return
    end if
    enter(m.opening)
end sub

' Com um vídeo só, não há o que escolher.
sub enter(item as object)
    m.item = item
    if item.files.count() = 1 then
        play(0)
        m.item = invalid
        return
    end if
    showFiles()
    progress = findProgress(savedId(m.service, item.id))
    if progress = invalid then return
    for i = 0 to item.files.count() - 1
        if fileId(item, item.files[i]) = progress.video.id then m.list.jumpToItem = i
    end for
end sub

sub showFiles()
    root = listRoot()
    progress = findProgress(savedId(m.service, m.item.id))
    marks = watchedMarks(savedId(m.service, m.item.id))
    for each file in m.item.files
        badge = file.size
        video = videoOf(m.item, file)
        seen = isWatched(marks, video)
        if seen then badge = txt("Visto")
        if progress <> invalid and progress.video.id = video.id then badge = txt("Continuar")
        root.appendChild(listNode(plainText(file.name), "", { badge: badge, icon: glyph("player"), dim: seen }))
    end for
    focused = m.list.itemFocused
    same = m.list.content.getChildCount() = root.getChildCount() and m.level = m.item.id
    m.level = m.item.id
    m.list.content = root
    if same and focused >= 0 then m.list.jumpToItem = focused
    m.path.text = plainText(m.item.name)
    m.note.visible = false
end sub

function fileId(item as object, file as object) as string
    return savedId(m.service, item.id) + ":" + file.id
end function

function videoOf(item as object, file as object) as object
    return { id: fileId(item, file), season: file.season, episode: file.episode, title: file.name, thumbnail: "", released: "" }
end function

sub play(at as integer)
    go("PlayerView", savedParams(m.service, m.item, at))
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "back" and m.item <> invalid then
        showItems()
        if m.back <> invalid and m.back < m.shown.count() then m.list.jumpToItem = m.back
        return true
    else if key = "back" and m.query <> "" then
        m.query = ""
        showItems()
        return true
    else if key = "options" and m.item = invalid and m.items.count() > 0 then
        dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
        dialog.title = txt("Buscar nos meus arquivos")
        dialog.buttons = [txt("Buscar"), txt("Cancelar")]
        dialog.text = m.query
        dialog.observeField("buttonSelected", "onQuery")
        m.top.getScene().dialog = dialog
        return true
    end if
    return false
end function

sub onQuery()
    dialog = m.top.getScene().dialog
    if dialog.buttonSelected = 0 then m.query = dialog.text.Trim()
    closeDialog()
    showItems()
end sub
