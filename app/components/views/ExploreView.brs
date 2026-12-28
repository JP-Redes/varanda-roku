' Todos os catálogos dos addons, por tipo e gênero.
sub init()
    for each id in ["name", "kinds", "catalogs", "genres", "genresLabel", "grid", "wait", "help", "settle"]
        m[id] = m.top.findNode(id)
    end for
    useMenu("buscar")
    m.lists = [m.kinds, m.catalogs, m.genres]
    for each list in m.lists
        list.content = listRoot()
        list.observeField("rowItemSelected", "enterGrid")
    end for
    m.kinds.observeField("rowItemFocused", "onKind")
    m.catalogs.observeField("rowItemFocused", "onCatalog")
    m.genres.observeField("rowItemFocused", "onGenre")
    m.grid.content = listRoot()
    m.grid.observeField("itemFocused", "onFocused")
    m.grid.observeField("itemSelected", "onSelected")
    m.settle.observeField("fire", "load")
    m.help.observeField("chosen", "onHelp")
    m.area = 0
    m.kind = ""
    m.catalogAt = -1
    m.genreAt = -1
    m.serial = 0
end sub

sub onShow(unused = invalid as dynamic)
    if m.entries = invalid then
        showWait(true)
        m.kinds.setFocus(true)
        m.listTask = startTask("explore", {}, "onManifests")
        return
    end if
    setArea(m.area)
end sub

sub onManifests(event as object)
    m.entries = []
    names = {}
    for each manifest in event.getData().list
        for each catalog in manifest.catalogs
            ' Entra tudo o que abre sem texto de busca; o gênero obrigatório é escolhido na tela.
            if not catalog.needsExtra or (catalog.needsGenre and not catalog.needsOtherThanGenre and catalog.genres.count() > 0) then
                key = catalog.type + "|" + LCase(catalog.name)
                names[key] = toInt(names[key]) + 1
                m.entries.push({ base: manifest.url, addon: manifest.name, type: catalog.type, id: catalog.id, name: catalog.name, genres: catalog.genres, needsGenre: catalog.needsGenre, canSkip: catalog.canSkip, key: key })
            end if
        end for
    end for
    for each entry in m.entries
        entry.label = entry.name
        if names[entry.key] > 1 then entry.label = entry.name + " (" + entry.addon + ")"
    end for
    showWait(false)
    if m.entries.count() = 0 then
        offerHelp(txt("Nenhum addon instalado tem catálogos para explorar."), txt("Abrir addons"))
        m.help.setFocus(true)
        return
    end if
    row = pills(m.kinds)
    seen = {}
    ' Filmes e séries primeiro; depois os outros tipos, na ordem dos addons.
    for each wanted in ["movie", "series", ""]
        for each entry in m.entries
            if seen[entry.type] = invalid and (wanted = "" or entry.type = wanted) then
                seen[entry.type] = true
                row.appendChild(pill(typeLabel(entry.type), "tab", { type: entry.type }))
            end if
        end for
    end for
    m.kinds.jumpToRowItem = [0, 0]
    setKind(row.getChild(0).data.type)
    if m.top.active and not m.menu.hasFocus() then setArea(0)
end sub

function pills(list as object) as object
    root = listRoot()
    row = CreateObject("roSGNode", "ContentNode")
    root.appendChild(row)
    list.content = root
    return row
end function

function focusedPill(list as object) as dynamic
    path = list.rowItemFocused
    if path.count() < 2 or list.content.getChildCount() = 0 then return invalid
    return list.content.getChild(0).getChild(path[1])
end function

sub onKind()
    item = focusedPill(m.kinds)
    if item <> invalid and item.data.type <> m.kind then setKind(item.data.type)
end sub

sub setKind(kind as string)
    m.kind = kind
    row = pills(m.catalogs)
    for i = 0 to m.entries.count() - 1
        if m.entries[i].type = kind then row.appendChild(pill(m.entries[i].label, "", { at: i }))
    end for
    m.catalogs.jumpToRowItem = [0, 0]
    setCatalog(row.getChild(0).data.at)
end sub

sub onCatalog()
    item = focusedPill(m.catalogs)
    if item <> invalid and item.data.at <> m.catalogAt and m.entries[item.data.at].type = m.kind then setCatalog(item.data.at)
end sub

sub setCatalog(at as integer)
    m.catalogAt = at
    m.entry = m.entries[at]
    row = pills(m.genres)
    if not m.entry.needsGenre then row.appendChild(pill(txt("Todos"), "", { genre: "" }))
    for each genre in m.entry.genres
        row.appendChild(pill(genreName(genre), "", { genre: genre }))
    end for
    m.genres.visible = row.getChildCount() > 1
    m.genresLabel.visible = m.genres.visible
    m.genres.jumpToRowItem = [0, 0]
    setGenre(row.getChild(0).data.genre)
end sub

sub onGenre()
    item = focusedPill(m.genres)
    if item <> invalid and item.data.genre <> m.genre then setGenre(item.data.genre)
end sub

sub setGenre(genre as string)
    m.genre = genre
    m.settle.control = "stop"
    m.settle.control = "start"
end sub

sub load()
    m.serial = m.serial + 1
    m.grid.content = listRoot()
    m.known = {}
    m.skip = 0
    m.misses = 0
    m.ended = not m.entry.canSkip
    m.busy = true
    m.help.visible = false
    m.name.text = ""
    showWait(true)
    fetch()
end sub

sub fetch()
    m.busy = true
    m.task = startTask("catalog", { catalog: m.entry, skip: m.skip, genre: m.genre, serial: m.serial }, "onItems")
end sub

sub onItems(event as object)
    ' Resposta de um filtro que a pessoa já trocou.
    if event.getRoSGNode().params.serial <> m.serial then return
    result = event.getData()
    m.busy = false
    m.skip = m.skip + toInt(result.count)
    nodes = []
    for each item in result.items
        if m.known[item.id] = invalid then
            m.known[item.id] = true
            nodes.push(metaNode(item))
        end if
    end for
    first = m.grid.content.getChildCount() = 0
    if nodes.count() > 0 then m.misses = 0 else m.misses = m.misses + 1
    ' Página sem nada novo depois do filtro: tenta mais algumas antes de desistir.
    if result.ok and toInt(result.count) = 0 or m.misses >= 4 then m.ended = true
    if result.ok and nodes.count() = 0 and not m.ended then
        fetch()
        return
    end if
    showWait(false)
    if nodes.count() = 0 then
        ' Em falha de rede numa página seguinte, a próxima movimentação tenta de novo.
        if result.ok then m.ended = true
        if first and result.ok then offerHelp(txt("Este catálogo não tem títulos com esse filtro."), txt("Tentar de novo"))
        if first and not result.ok then offerHelp(txt("O addon não respondeu. Confira a internet da TV."), txt("Tentar de novo"), "erro")
        return
    end if
    m.grid.content.appendChildren(nodes)
    if first then glide(m.grid, "opacity", 0.0, 1.0, 0.3)
    ' Com o filtro, uma página pode não encher a tela.
    if not m.ended and m.grid.content.getChildCount() < 24 then fetch()
end sub

' No menu, "Buscar" está marcado porque Explorar sai dele: escolhê-lo de novo volta para a busca.
sub onMenu()
    if m.menu.chosen = m.menu.current then m.top.nav = { pop: 1 } else leaveByMenu()
end sub

sub settleFocus()
    if m.entries = invalid then
        m.kinds.setFocus(true)
    else if m.entries.count() = 0 then
        m.help.setFocus(true)
    else
        setArea(m.area)
    end if
end sub

sub showWait(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

sub onHelp()
    if m.entries.count() = 0 then
        go("AddonsView")
        return
    end if
    setArea(1)
    load()
end sub

sub enterGrid()
    setArea(3)
end sub

' 0 a 2 são as fileiras de filtros; 3 são os títulos.
sub setArea(area as integer)
    if area = 3 then
        if m.help.visible then
            m.help.setFocus(true)
        else if m.grid.content.getChildCount() > 0 then
            m.grid.setFocus(true)
        else
            return
        end if
    else
        m.lists[area].setFocus(true)
        m.name.text = ""
    end if
    m.area = area
end sub

sub onFocused()
    item = m.grid.content.getChild(m.grid.itemFocused)
    if item = invalid then return
    if m.area = 3 then
        m.name.text = joinText([item.data.name, item.data.year], "     ")
        m.name.font = face("strong", 36, m.name.text)
    end if
    if not m.ended and not m.busy and m.grid.itemFocused >= m.grid.content.getChildCount() - 16 then
        fetch()
    end if
end sub

sub onSelected()
    go("DetailView", { meta: m.grid.content.getChild(m.grid.itemSelected).data })
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.menu.hasFocus() or m.entries = invalid then return menuKey(key)
    if key = "back" and m.area = 3 then
        setArea(1)
        return true
    end if
    if key <> "up" and key <> "down" then return false
    move = 1
    if key = "up" then move = -1
    area = m.area + move
    if area = 2 and not m.genres.visible then area = area + move
    if area < 0 or area > 3 then return menuKey(key)
    setArea(area)
    if m.area = 3 then onFocused()
    return true
end function
