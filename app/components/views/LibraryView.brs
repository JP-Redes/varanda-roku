sub init()
    for each id in ["name", "grid", "help", "cloud"]
        m[id] = m.top.findNode(id)
    end for
    useMenu("biblioteca")
    m.json = ""
    m.outside = []
    m.cloud.observeField("itemSelected", "onCloud")
    m.grid.content = listRoot()
    m.grid.observeField("itemFocused", "onFocused")
    m.grid.observeField("itemSelected", "onSelected")
    m.help.observeField("chosen", "onHelp")
end sub

sub onHelp()
    m.top.nav = { pop: 1 }
end sub

sub onShow(unused = invalid as dynamic)
    entries = storeRead("library", [])
    if pref("libraryFrom") = "" then
        m.outside = []
    else if m.task = invalid then
        m.task = startTask("outsideLibrary", {}, "onOutside")
    end if
    known = {}
    for each entry in entries
        known[entry.meta.id] = true
    end for
    for each meta in m.outside
        if known[meta.id] = invalid then entries.push({ meta: meta })
    end for
    if FormatJson(entries) <> m.json then
        m.json = FormatJson(entries)
        root = listRoot()
        for each entry in entries
            root.appendChild(metaNode(entry.meta))
        end for
        m.grid.content = root
        m.help.visible = false
        if entries.count() = 0 then
            m.name.text = ""
            offerHelp(txt("Sua biblioteca está vazia. Abra um título e escolha “Salvar na biblioteca” para ele aparecer aqui."), txt("Ir para o início"))
        end if
    end if
    ' O que já está no serviço pago conectado.
    account = debridAccount()
    m.cloud.visible = account <> invalid
    if account <> invalid then
        root = listRoot()
        root.appendChild(listNode(txt("Meus arquivos no ") + debridName(account.service), ""))
        m.cloud.content = root
    end if
    settleFocus()
end sub

sub onOutside(event as object)
    m.outside = event.getData().list
    if m.menu.hasFocus() or not m.top.active then return
    onShow()
end sub

sub settleFocus()
    if m.help.visible then m.help.setFocus(true) else m.grid.setFocus(true)
end sub

sub onCloud()
    go("CloudView")
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.menu.hasFocus() or not m.cloud.visible then return menuKey(key)
    onCloudButton = m.cloud.hasFocus()
    if key = "up" and not onCloudButton then
        m.cloud.setFocus(true)
        return true
    else if key = "down" and onCloudButton then
        settleFocus()
        return true
    end if
    return menuKey(key)
end function

sub onSynced(unused = invalid as dynamic)
    m.menu.callFunc("refresh")
    if not m.menu.hasFocus() then onShow()
end sub

sub onFocused()
    item = m.grid.content.getChild(m.grid.itemFocused)
    if item = invalid then return
    m.name.text = joinText([item.data.name, item.data.year], "     ")
    m.name.font = face("strong", 36, m.name.text)
end sub

sub onSelected()
    go("DetailView", { meta: m.grid.content.getChild(m.grid.itemSelected).data })
end sub
