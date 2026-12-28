' Filmes e séries de alguém do elenco.
sub init()
    for each id in ["face", "name", "title", "rows", "wait", "help"]
        m[id] = m.top.findNode(id)
    end for
    m.rows.content = listRoot()
    m.rows.rowLabelFont = face("strong", 36)
    m.rows.observeField("rowItemFocused", "onFocused")
    m.rows.observeField("rowItemSelected", "onSelected")
    m.help.observeField("chosen", "onHelp")
end sub

sub onShow(unused = invalid as dynamic)
    if m.task = invalid then
        m.face.name = m.top.params.person
        m.face.uri = m.top.params.photo
        m.name.font = face("display", 54, m.top.params.person)
        m.name.text = m.top.params.person
        load()
    end if
    if m.help.visible then m.help.setFocus(true) else m.rows.setFocus(true)
end sub

sub load()
    m.help.visible = false
    showWait(true)
    m.task = CreateObject("roSGNode", "ApiTask")
    m.task.action = "person"
    m.task.params = { name: m.top.params.person }
    m.task.observeField("row", "onRow")
    m.task.observeField("result", "onDone")
    m.task.control = "run"
end sub

sub showWait(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

sub onRow(event as object)
    showWait(false)
    m.rows.content.appendChild(event.getData())
    if m.rows.content.getChildCount() = 1 then glide(m.rows, "opacity", 0.0, 1.0, 0.35)
end sub

sub onDone(event as object)
    showWait(false)
    m.shown = event.getData().shown
    if m.shown > 0 then return
    if m.shown = 0 then offerHelp(txt("Não encontrei outros títulos desta pessoa."), txt("Voltar")) else offerHelp(txt("O catálogo não respondeu. Confira a internet da TV."), txt("Tentar de novo"), "erro")
    if m.top.active then m.help.setFocus(true)
end sub

sub onHelp()
    if m.shown = 0 then
        m.top.nav = { pop: 1 }
    else
        load()
        m.rows.setFocus(true)
    end if
end sub

function itemAt(path as object) as dynamic
    if path.count() < 2 or m.rows.content.getChild(path[0]) = invalid then return invalid
    return m.rows.content.getChild(path[0]).getChild(path[1])
end function

sub onFocused()
    item = itemAt(m.rows.rowItemFocused)
    if item = invalid then return
    text = joinText([item.data.name, item.data.year], "     ")
    m.title.font = face("strong", 30, text)
    m.title.text = text
end sub

sub onSelected()
    go("DetailView", { meta: itemAt(m.rows.rowItemSelected).data })
end sub

sub onClose(unused = invalid as dynamic)
    if m.task <> invalid then
        m.task.unobserveField("row")
        m.task.unobserveField("result")
        m.task.control = "stop"
    end if
end sub
