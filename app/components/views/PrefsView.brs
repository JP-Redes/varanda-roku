' Uma página de preferências (source/prefs.brs). Com params.key, a lista das opções de uma delas.
sub init()
    for each id in ["heading", "about", "place", "list", "side", "sideTitle", "sideText"]
        m[id] = m.top.findNode(id)
    end for
    m.list.content = listRoot()
    m.list.observeField("itemSelected", "onSelected")
    m.list.observeField("itemFocused", "onFocused")
end sub

sub onShow(unused = invalid as dynamic)
    build()
    m.list.setFocus(true)
end sub

sub build()
    page = prefPage(m.top.params.page)
    root = listRoot()
    chosen = -1
    if m.top.params.key = invalid then
        heading = page.title
        m.about.text = page.about
        for each part in page.groups
            group = listSection(root, part.title)
            for each item in part.items
                group.appendChild(listNode(item.name, "", { badge: choiceName(item), about: item.about, icon: glyph(item.icon), data: { item: item } }))
            end for
        end for
    else
        item = findItem(page)
        heading = item.name
        m.about.text = page.title
        if page.about <> "" and page.groups[0].items.count() = 1 then m.about.text = page.about
        current = toText(pref(item.key))
        if item.key = "language" then current = toText(storeRead("language", ""))
        group = listSection(root, "")
        for each choice in item.choices
            badge = ""
            icon = "opcao"
            if choice[0] = current then
                badge = txt("Atual")
                icon = "atual"
                chosen = group.getChildCount()
            end if
            group.appendChild(listNode(choice[1], "", { badge: badge, about: item.about, icon: glyph(icon), data: { value: choice[0] } }))
        end for
    end if
    setHeadline(m.heading, heading, 75)
    refillGroups(m.list, root)
    if chosen > 0 and m.placed <> true then m.list.jumpToItem = chosen
    m.placed = true
    onFocused()
end sub

function findItem(page as object) as object
    for each part in page.groups
        for each item in part.items
            if item.key = m.top.params.key then return item
        end for
    end for
    return page.groups[0].items[0]
end function

sub onFocused()
    describe(itemAtIndex(m.list, m.list.itemFocused), m.list.itemFocused)
end sub

sub onSelected()
    data = itemAtIndex(m.list, m.list.itemSelected).data
    if data.item = invalid then
        if m.top.params.key = "language" then
            ' Fica fora das preferências: o app inteiro recomeça no idioma novo.
            if data.value = toText(storeRead("language", "")) then
                m.top.nav = { pop: 1 }
                return
            end if
            storeWrite("language", data.value)
            m.global.languageChanged = true
            return
        end if
        setPref(m.top.params.key, data.value)
        if m.top.params.key = "accent" then m.global.accent = data.value
        m.top.nav = { pop: 1 }
    else if data.item.action <> invalid then
        act(data.item.action)
    else if data.item.choices = invalid then
        setPref(data.item.key, pref(data.item.key) <> true)
        build()
        announce(data.item.name + ". " + choiceName(data.item))
    else
        go("PrefsView", { page: m.top.params.page, key: data.item.key })
    end if
end sub

' ---- Itens que fazem algo em vez de guardar um valor ----

sub act(action as string)
    if action = "rows" then
        go("RowsView")
    else if action = "pin" then
        title = txt("Crie um PIN de 4 números")
        if hasLivePin() then title = txt("Digite o PIN atual para tirar a proteção")
        pinDialog(title, "onPin")
    else if action = "unhide" or action = "unsort" then
        ' Um grupo protegido continua protegido.
        tune = liveTune()
        parts = ["hidden", "groupsHidden"]
        if action = "unsort" then parts = ["first", "groupsFirst", "names", "groupNames"]
        for each part in parts
            tune[part] = []
        end for
        saveTune(tune)
        build()
    end if
end sub

sub onPin()
    dialog = m.top.getScene().dialog
    pin = toText(dialog.pin)
    confirmed = dialog.buttonSelected = 0
    closeDialog()
    m.list.setFocus(true)
    if not confirmed then return
    if not hasLivePin() then
        if Len(pin) <> 4 then return
        storeWrite("livePin", pinDigest(pin))
        m.global.liveOpen = false
        tell(m.about, txt("PIN criado."))
    else if livePinIs(pin) then
        storeDelete("livePin")
        tell(m.about, txt("PIN retirado."))
    else
        tell(m.about, txt("PIN incorreto. Tente de novo."))
        return
    end if
    m.said = ""
    note = m.about.text
    build()
    m.about.text = note
end sub
