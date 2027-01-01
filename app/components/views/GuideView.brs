' Grade de programação: um canal por linha, três horas por vez. OK no que está no ar abre o canal.
sub init()
    m.top.findNode("now").color = corLuz()
    for each id in ["title", "line", "about", "clock", "times", "rows", "names", "now", "hold", "settle", "minute"]
        m[id] = m.top.findNode(id)
    end for
    m.hold.observeField("fire", "onHold")
    m.settle.observeField("fire", "askPrograms")
    m.minute.observeField("fire", "onMinute")
    m.width = 1350
    m.span = 10800
    m.tall = 93
    m.lines = 7
    m.programs = {}
    m.programs.SetModeCaseSensitive()
    m.asked = {}
    m.asked.SetModeCaseSensitive()
    m.channels = []
    m.row = 0
    m.first = 0
    m.line.font = face("strong", 30)
    for i = 0 to 5
        label = m.times.createChild("Label")
        label.font = face("strong", 27)
        label.color = corSuave()
        label.translation = [i * m.width / 6 + 6, 0]
    end for
    for i = 0 to m.lines - 1
        line = m.rows.createChild("Group")
        line.translation = [0, i * m.tall]
        logo = line.createChild("Poster")
        logo.width = 84
        logo.height = 63
        logo.loadWidth = 84
        logo.loadHeight = 63
        logo.loadDisplayMode = "scaleToFit"
        logo.translation = [0, 12]
        name = line.createChild("Label")
        name.id = "name" + i.toStr()
        name.width = 258
        name.height = 87
        name.vertAlign = "center"
        name.translation = [102, 0]
        name.font = face("strong", 27)
        cells = line.createChild("Group")
        cells.translation = [378, 0]
        ' Os nomes dos programas ficam por cima da linha de "agora", que passa por cima das células.
        names = m.names.createChild("Group")
        names.translation = [0, i * m.tall]
    end for
end sub

sub onShow(unused = invalid as dynamic)
    if m.channels.count() = 0 then
        m.channels = m.top.params.channels
        m.row = toInt(m.top.params.at)
        m.first = m.row - 3
        m.time = nowSeconds()
        home()
        clampRows()
        draw()
        askPrograms()
    end if
    m.minute.control = "start"
    onMinute()
    m.top.setFocus(true)
    failure = m.global.sourceFailed
    if failure <> invalid and failure.reason <> invalid then
        m.global.sourceFailed = {}
        showDialog(txt("Este canal não abriu"), failure.reason, [txt("Ver o guia")], "onRead")
    end if
end sub

sub onRead()
    closeDialog()
    m.top.setFocus(true)
end sub

sub onHide(unused = invalid as dynamic)
    m.minute.control = "stop"
    m.hold.control = "stop"
end sub

sub onClose(unused = invalid as dynamic)
    onHide()
    if m.task <> invalid then m.task.control = "stop"
end sub

sub onMinute()
    m.clock.text = clockAt()
    drawNow()
end sub

' A janela começa na meia hora anterior ao momento apontado.
sub home()
    m.start = m.time - (m.time mod 1800)
end sub

sub clampRows()
    if m.row < m.first then m.first = m.row
    if m.row > m.first + m.lines - 1 then m.first = m.row - m.lines + 1
    if m.first > m.channels.count() - m.lines then m.first = m.channels.count() - m.lines
    if m.first < 0 then m.first = 0
end sub

' Pede a programação do que está na tela e um pouco além.
sub askPrograms()
    if m.busy = true then return
    list = []
    for i = m.first - 3 to m.first + m.lines + 5
        if i >= 0 and i < m.channels.count() then
            channel = m.channels[i]
            if m.asked[channel.url] = invalid then
                m.asked[channel.url] = true
                list.push(guideChannel(channel))
            end if
        end if
    end for
    if list.count() = 0 then return
    m.busy = true
    m.task = startTask("guide", { channels: list }, "onPrograms")
end sub

sub onPrograms(event as object)
    m.busy = false
    found = event.getData().programs
    for each url in found
        m.programs[url] = found[url]
    end for
    draw()
    askPrograms()
end sub

' Programas do canal que tocam a janela, com os vãos preenchidos.
function cellsOf(channel as object) as object
    finish = m.start + m.span
    list = m.programs[channel.url]
    if list = invalid then return [{ title: txt("Carregando…"), start: m.start, stop: finish, empty: true }]
    cells = []
    at = m.start
    for each program in list
        if program.stop > at and program.start < finish then
            if program.start > at + 60 then cells.push({ title: txt("Sem programação"), start: at, stop: program.start, empty: true })
            cells.push(program)
            at = program.stop
        end if
    end for
    if at < finish - 60 then cells.push({ title: txt("Sem programação"), start: at, stop: finish, empty: true })
    return cells
end function

function currentCell() as dynamic
    if m.channels.count() = 0 then return invalid
    cells = cellsOf(m.channels[m.row])
    for each cell in cells
        if m.time >= cell.start and m.time < cell.stop then return cell
    end for
    return cells[0]
end function

sub draw()
    for i = 0 to 5
        m.times.getChild(i).text = clockOf(m.start + i * m.span \ 6)
    end for
    chosen = currentCell()
    for i = 0 to m.lines - 1
        line = m.rows.getChild(i)
        at = m.first + i
        line.visible = at < m.channels.count()
        m.names.getChild(i).visible = line.visible
        if line.visible then drawLine(line, m.names.getChild(i), m.channels[at], at = m.row, chosen)
    end for
    drawNow()
    showChosen(chosen)
end sub

sub drawLine(line as object, names as object, channel as object, focused as boolean, chosen as dynamic)
    if line.getChild(0).uri <> channel.logo then line.getChild(0).uri = channel.logo
    name = line.getChild(1)
    line.getChild(0).visible = channel.logo <> ""
    ' Sem logo, o nome usa o lugar dele.
    name.translation = [102, 0]
    name.width = 258
    if channel.logo = "" then
        name.translation = [0, 0]
        name.width = 360
    end if
    if name.text <> channel.name then writeText(name, "strong", 27, channel.name)
    name.color = corSuave()
    if focused then name.color = corClara()
    group = line.getChild(2)
    cells = cellsOf(channel)
    today = nowSeconds()
    for i = 0 to cells.count() - 1
        cell = cells[i]
        node = group.getChild(i)
        if node = invalid then node = newCell(group, names, line.getChild(1).id + "c" + i.toStr())
        text = names.getChild(i)
        from = cell.start
        if from < m.start then from = m.start
        finish = cell.stop
        if finish > m.start + m.span then finish = m.start + m.span
        left = Int((from - m.start) * m.width / m.span)
        wide = Int((finish - m.start) * m.width / m.span) - left - 6
        node.visible = wide > 9
        text.visible = wide > 60
        if node.visible then
            node.translation = [left, 0]
            node.width = wide
            text.translation = [left + 15, 0]
            text.width = wide - 30
            writeText(text, "text", 27, cell.title)
            node.blendColor = "0x15171CFF"
            text.color = corSuave()
            if cell.empty <> true and today >= cell.start and today < cell.stop then
                node.blendColor = "0x2D2F34FF"
                text.color = corClara()
            end if
            if focused and cell.start = chosen.start then
                node.blendColor = corFoco()
                text.color = corTinta()
            end if
        end if
    end for
    for i = cells.count() to group.getChildCount() - 1
        group.getChild(i).visible = false
        names.getChild(i).visible = false
    end for
end sub

function newCell(group as object, names as object, id as string) as object
    node = group.createChild("Poster")
    node.uri = "pkg:/images/cartao.9.png"
    node.height = 87
    text = names.createChild("Label")
    text.id = id
    text.height = 87
    text.vertAlign = "center"
    text.font = face("text", 27)
    return node
end function

sub drawNow()
    at = nowSeconds() - m.start
    m.now.visible = at >= 0 and at < m.span
    m.now.translation = [474 + at * m.width / m.span, 372]
end sub

sub showChosen(cell as dynamic)
    if cell = invalid then return
    channel = m.channels[m.row]
    title = cell.title
    line = channel.name
    about = ""
    if cell.empty = true then
        title = channel.name
        line = cell.title
    else
        line = clockOf(cell.start) + txt(" às ") + clockOf(cell.stop) + "     " + channel.name
        about = cell.about
    end if
    m.title.font = face("display", 54, title)
    m.title.text = title
    m.line.font = face("strong", 30, line)
    m.line.text = line
    m.about.font = face("text", 30, about)
    m.about.text = about
    announce(line + ". " + title)
end sub

' ---- Teclas ----

sub move(key as string)
    if key = "up" or key = "down" then
        delta = 1
        if key = "up" then delta = -1
        if m.row + delta < 0 or m.row + delta >= m.channels.count() then return
        m.row = m.row + delta
        clampRows()
        m.settle.control = "stop"
        m.settle.control = "start"
    else
        cell = currentCell()
        if key = "right" then
            ' Até 18 horas à frente, que é o que os guias trazem.
            if cell.stop > nowSeconds() + 64800 then return
            m.time = cell.stop
        else
            if cell.start <= nowSeconds() - 3600 then return
            m.time = cell.start - 60
            if m.time < nowSeconds() and nowSeconds() < cell.start then m.time = nowSeconds()
        end if
        if m.time >= m.start + m.span - 1800 or m.time < m.start then home()
    end if
    draw()
end sub

sub onHold()
    m.holdCount = m.holdCount + 1
    if m.holdCount > 2 then move(m.holdKey)
end sub

sub choose()
    cell = currentCell()
    now = nowSeconds()
    if cell.empty = true or (cell.start <= now and cell.stop > now) then
        params = liveParams(m.channels, m.row)
        params.dryRun = m.top.params.dryRun = true
        go("PlayerView", params)
        return
    end if
    m.said = ""
    message = txt("Começa às ") + clockOf(cell.start) + txt(", em ") + m.channels[m.row].name + "."
    buttons = [txt("Voltar"), txt("Abrir o canal agora")]
    m.future = invalid
    if cell.stop <= now then
        message = txt("Já terminou, às ") + clockOf(cell.stop) + "."
    else
        m.future = cell
        if hasReminder(m.channels[m.row], cell.start) then buttons.push(txt("Tirar o lembrete")) else buttons.push(txt("Lembrar quando começar"))
    end if
    showDialog(cell.title, message, buttons, "onChosen")
end sub

sub onChosen()
    button = m.top.getScene().dialog.buttonSelected
    closeDialog()
    m.top.setFocus(true)
    if button = 2 and m.future <> invalid then
        note = txt("Lembrete retirado.")
        if toggleReminder(m.channels[m.row], m.future) then note = txt("O Varanda avisa um minuto antes, se estiver aberto.")
        m.about.font = face("text", 30, note)
        tell(m.about, note)
    end if
    if button = 1 then go("PlayerView", liveParams(m.channels, m.row))
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    m.hold.control = "stop"
    if not press or m.channels.count() = 0 then return false
    if key = "up" or key = "down" or key = "left" or key = "right" then
        m.holdKey = key
        m.holdCount = 0
        m.hold.control = "start"
        move(key)
        return true
    else if key = "OK" then
        choose()
        return true
    else if key = "options" then
        ' Volta para agora.
        m.time = nowSeconds()
        home()
        draw()
        return true
    end if
    return false
end function
