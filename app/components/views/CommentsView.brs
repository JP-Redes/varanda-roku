' Comentários do Trakt. O que conta a história só aparece depois do OK.
sub init()
    for each id in ["place", "list", "side", "sideTitle", "sideText", "wait", "help"]
        m[id] = m.top.findNode(id)
    end for
    m.list.content = listRoot()
    m.list.observeField("itemSelected", "onSelected")
    m.list.observeField("itemFocused", "onFocused")
    m.help.observeField("chosen", "onHelp")
    m.sideText.height = 620
    m.side.visible = false
end sub

sub onShow(unused = invalid as dynamic)
    if m.task = invalid then load()
    if m.help.visible then m.help.setFocus(true) else m.list.setFocus(true)
end sub

sub load()
    m.help.visible = false
    m.wait.visible = true
    m.wait.mode = "pulse"
    m.task = startTask("comments", { meta: m.top.params.meta }, "onComments")
end sub

sub onComments(event as object)
    result = event.getData()
    m.wait.mode = ""
    m.wait.visible = false
    m.ok = result.ok
    if result.list.count() = 0 then
        if m.ok then offerHelp(txt("Ninguém comentou este título no Trakt ainda."), txt("Voltar")) else offerHelp(txt("O Trakt não respondeu. Confira a internet da TV."), txt("Tentar de novo"), "erro")
        if m.top.active then m.help.setFocus(true)
        return
    end if
    root = listRoot()
    group = listSection(root, "")
    for each comment in result.list
        badge = ""
        if comment.rating > 0 then badge = txt("Nota ") + comment.rating.toStr()
        about = comment.text
        if comment.spoiler then about = txt("Este comentário conta partes da história. OK para ler.")
        group.appendChild(listNode(comment.name, joinText([formatDate(comment.date), txt("Curtidas: ") + comment.likes.toStr()], "     "), { badge: badge, icon: "", about: about, data: comment }))
    end for
    fillGroups(m.list, root)
    m.side.visible = true
    if m.top.active then m.list.setFocus(true)
    onFocused()
end sub

sub onFocused()
    item = itemAtIndex(m.list, m.list.itemFocused)
    describe(item, m.list.itemFocused)
    if item <> invalid then m.sideText.font = face("text", 30, item.about)
end sub

sub onSelected()
    comment = itemAtIndex(m.list, m.list.itemSelected).data
    showDialog(comment.name, comment.text, [txt("Fechar")])
end sub

sub onHelp()
    if m.ok then m.top.nav = { pop: 1 } else load()
end sub
