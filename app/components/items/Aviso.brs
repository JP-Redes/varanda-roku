' Tela vazia ou com erro: um desenho ao lado do que houve e do botão que resolve. A posição é o centro do topo.
sub init()
    for each id in ["art", "words", "title", "text", "action", "back", "name"]
        m[id] = m.top.findNode(id)
    end for
    m.top.observeField("focusedChild", "paint")
    onText()
    paint()
end sub

' A primeira frase vira o título, quando é curta.
function splitNotice(message as string) as object
    at = Instr(1, message, ". ")
    if at = 0 then at = Instr(1, message, "." + Chr(10))
    first = message
    if at > 0 then first = Left(message, at - 1)
    if Right(first, 1) = "." then first = Left(first, Len(first) - 1)
    if Len(first) > 60 then return { title: "", text: message }
    if at = 0 then return { title: first, text: "" }
    return { title: first, text: Mid(message, at + 2) }
end function

sub onText()
    size = 300
    if m.top.width < 1200 then size = 210
    gap = 72
    wide = m.top.width - size - gap
    if wide > 820 then wide = 820
    parts = splitNotice(m.top.message)
    m.title.font = face("display", 54, parts.title)
    m.text.font = face("text", 30, parts.text)
    m.title.width = wide
    m.text.width = wide
    m.title.text = parts.title
    m.text.text = parts.text
    top = 0
    if parts.title <> "" then top = m.title.boundingRect().height + 18
    m.text.translation = [0, top]
    if parts.text <> "" then top = top + m.text.boundingRect().height + 18
    m.name.width = 0
    m.name.text = m.top.button
    label = m.name.boundingRect().width + 72
    if label < 210 then label = 210
    m.name.width = label
    m.back.width = label
    m.action.visible = m.top.button <> ""
    m.action.translation = [0, top + 12]
    if m.action.visible then top = top + 78
    m.art.width = size
    m.art.height = size
    m.art.uri = "pkg:/images/aviso_" + m.top.kind + ".png"
    tall = size
    if top > tall then tall = top
    left = -(size + gap + wide) / 2
    m.art.translation = [left, (tall - size) / 2]
    m.words.translation = [left + size + gap, (tall - top) / 2]
end sub

sub paint()
    focused = m.top.hasFocus()
    m.back.blendColor = corPainel()
    m.name.color = corClara()
    if focused then
        m.back.blendColor = corClara()
        m.name.color = corTinta()
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press or key <> "OK" then return false
    m.top.chosen = true
    return true
end function
