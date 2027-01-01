sub init()
    for each id in ["wait", "keyboard", "rows", "name", "help", "status", "debounce", "recent"]
        m[id] = m.top.findNode(id)
    end for
    useMenu("buscar")
    m.inResults = false
    m.rows.content = CreateObject("roSGNode", "ContentNode")
    m.rows.rowLabelFont = face("strong", 36)
    m.keyboard.observeField("text", "onText")
    m.debounce.observeField("fire", "search")
    m.rows.observeField("rowItemSelected", "onSelected")
    m.rows.observeField("rowItemFocused", "showName")
    m.help.observeField("chosen", "onHelp")
    m.recent.content = listRoot()
    m.recent.observeField("itemSelected", "onRecent")
    m.missing = []
    m.jump = false
    offerExplore()
end sub

sub onShow(unused = invalid as dynamic)
    focusResults(m.inResults)
end sub

' Antes de digitar, o lado direito leva aos catálogos: é a outra forma de achar um título.
sub offerExplore()
    m.exploring = true
    m.status.visible = false
    searches = recentSearches()
    if searches.count() > 0 then
        showRecent(searches)
        return
    end if
    offerHelp(txt("Digite pelo menos duas letras. A busca usa os catálogos dos seus addons.") + Chr(10) + txt("Ou explore por tipo, catálogo e gênero."), txt("Explorar"))
end sub

sub showRecent(searches as object)
    root = listRoot()
    group = listSection(root, txt("Buscas recentes"))
    for each query in searches
        group.appendChild(listNode(query, "", { icon: glyph("buscar"), data: { query: query } }))
    end for
    group = listSection(root, txt("Opções"))
    group.appendChild(listNode(txt("Explorar"), "", { icon: glyph("fileiras"), data: { action: "explore" } }))
    group.appendChild(listNode(txt("Apagar buscas recentes"), "", { icon: glyph("limpar"), data: { action: "erase" } }))
    fillGroups(m.recent, root)
    m.recent.visible = true
end sub

sub onRecent()
    data = itemAtIndex(m.recent, m.recent.itemSelected).data
    if data.action = "explore" then
        go("ExploreView")
    else if data.action = "erase" then
        saveSearches([])
        m.recent.visible = false
        offerExplore()
        focusResults(true)
    else
        m.keyboard.text = data.query
        m.keyboard.textEditBox.cursorPosition = Len(data.query)
        search()
        m.debounce.control = "stop"
        ' Quem escolheu na lista já está do lado direito: o foco espera os resultados.
        m.jump = true
    end if
end sub

sub settleFocus()
    focusResults(m.inResults)
end sub

sub focusResults(value as boolean)
    m.inResults = value and (m.rows.content.getChildCount() > 0 or m.help.visible or m.recent.visible)
    m.jump = false
    if not m.inResults then
        m.keyboard.setFocus(true)
    else if m.help.visible then
        m.help.setFocus(true)
    else if m.recent.visible then
        m.recent.setFocus(true)
    else
        m.rows.setFocus(true)
        noteSearch(m.keyboard.text)
    end if
    showName()
end sub

' As capas não trazem o nome escrito: o do título em foco aparece acima dos resultados.
sub showName()
    text = ""
    if m.missing.count() > 0 and not m.help.visible then text = missingText(m.missing)
    path = m.rows.rowItemFocused
    if m.inResults and path.count() = 2 and m.rows.content.getChild(path[0]) <> invalid then
        item = m.rows.content.getChild(path[0]).getChild(path[1])
        if item <> invalid then text = joinText([item.data.name, item.data.year], "     ")
    end if
    m.name.font = face("strong", 36, text)
    m.name.text = text
end sub

sub onText()
    m.debounce.control = "stop"
    m.debounce.control = "start"
end sub

sub stopTask()
    if m.task = invalid then return
    m.task.unobserveField("row")
    m.task.unobserveField("result")
    m.task.control = "stop"
    m.task = invalid
end sub

sub search()
    query = m.keyboard.text.trim()
    stopTask()
    m.rows.content = CreateObject("roSGNode", "ContentNode")
    m.status.visible = true
    m.help.visible = false
    m.recent.visible = false
    m.missing = []
    m.exploring = false
    if m.inResults then focusResults(false) else showName()
    showWait(false)
    if Len(query) < 2 then
        offerExplore()
        return
    end if
    m.status.text = txt("Buscando “") + query + "”…"
    showWait(true)
    m.task = CreateObject("roSGNode", "ApiTask")
    m.task.action = "search"
    m.task.params = { query: query }
    m.task.observeField("row", "onRow")
    m.task.observeField("result", "onDone")
    m.task.control = "run"
end sub

sub onRow(event as object)
    m.status.visible = false
    if m.wait.visible then showWait(false)
    m.rows.content.appendChild(event.getData())
    if m.jump and m.top.active then focusResults(true)
end sub

sub showWait(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

sub onDone(event as object)
    showWait(false)
    result = event.getData()
    print "[busca] linhas="; result.shown; " falhas="; result.failed
    m.missing = result.missing
    m.answered = result.answered
    if result.shown > 0 then
        showName()
    else if m.missing.count() > 0 and m.answered <= 0 then
        m.status.visible = false
        offerHelp(missingText(m.missing) + txt(" Confira a internet da TV."), txt("Tentar de novo"), "erro")
    else if m.missing.count() > 0 then
        ' Alguém respondeu: a internet está bem, e o título pode estar só no addon que faltou.
        m.status.visible = false
        offerHelp(txt("Nada encontrado para “") + m.keyboard.text.trim() + "”." + Chr(10) + missingText(m.missing), txt("Abrir addons"))
    else
        tell(m.status, txt("Nada encontrado para “") + m.keyboard.text.trim() + txt("”. Tente só uma parte do nome."))
    end if
end sub

sub onHelp()
    if m.exploring then
        go("ExploreView")
    else if m.answered > 0 then
        go("AddonsView")
    else
        search()
    end if
end sub

sub onSelected()
    path = m.rows.rowItemSelected
    go("DetailView", { meta: m.rows.content.getChild(path[0]).getChild(path[1]).data })
end sub

sub onClose(unused = invalid as dynamic)
    m.debounce.control = "stop"
    stopTask()
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.menu.hasFocus() then return menuKey(key)
    if key = "right" and not m.inResults then
        focusResults(true)
        return m.inResults
    else if key = "left" and m.inResults then
        focusResults(false)
        return true
    end if
    return menuKey(key)
end function
