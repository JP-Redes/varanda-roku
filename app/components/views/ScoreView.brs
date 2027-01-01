' Nota de 1 a 10 para um título, enviada ao Trakt e ao Simkl do perfil.
sub init()
    for each id in ["title", "numbers", "status", "actions"]
        m[id] = m.top.findNode(id)
    end for
    m.score = 0
    m.at = 7
    m.sending = false
    m.cards = []
    m.actions.observeField("chosen", "onRemove")
    for i = 0 to 9
        card = m.numbers.createChild("Group")
        card.translation = [i * 173, 0]
        back = card.createChild("Poster")
        back.uri = "pkg:/images/cartao.9.png"
        back.width = 161
        back.height = 156
        number = card.createChild("Label")
        number.font = sharedFont("display", 75)
        number.text = (i + 1).toStr()
        number.width = 161
        number.height = 156
        number.horizAlign = "center"
        number.vertAlign = "center"
        m.cards.push({ back: back, number: number })
    end for
end sub

sub onShow(unused = invalid as dynamic)
    meta = m.top.params.meta
    setHeadline(m.title, meta.name, 75)
    setBackdrop(backdropOf(meta))
    m.score = toInt(m.top.params.score)
    if m.score > 0 then m.at = m.score - 1
    names = []
    for each site in scoreSites(meta)
        names.push(historyName(site))
    end for
    m.usual = txt("OK envia a nota para: ") + joinText(names, ", ") + "."
    ' O Simkl guarda na lista da pessoa todo título que recebe nota.
    for each site in scoreSites(meta)
        if site = "simkl" then m.usual = m.usual + " " + txt("No Simkl, o título também entra na sua lista.")
    end for
    m.status.text = m.usual
    offerRemove()
    m.top.setFocus(true)
    paint()
end sub

sub offerRemove()
    m.actions.visible = m.score > 0
    if m.score > 0 then m.actions.items = [{ action: "remove", label: txt("Tirar a nota"), icon: "tirar", main: true }]
end sub

' A nota dada fica clara na fila; a em foco leva a cor de destaque.
sub paint()
    here = m.top.hasFocus()
    for i = 0 to 9
        card = m.cards[i]
        card.back.blendColor = corPainel()
        card.number.color = corClara()
        if i < m.score then card.back.blendColor = "0x4A4D55FF"
        if here and i = m.at then
            card.back.blendColor = corFoco()
            card.number.color = corTinta()
        end if
    end for
    if here then announce((m.at + 1).toStr() + txt(" de ") + "10")
end sub

sub send(score as integer)
    if m.sending then return
    m.sending = true
    m.wanted = score
    m.status.text = txt("Enviando…")
    m.task = startTask("saveScore", { meta: m.top.params.meta, score: score }, "onSaved")
end sub

sub onRemove()
    send(0)
end sub

sub onSaved(event as object)
    m.sending = false
    if not m.top.active then return
    result = event.getData()
    if result.failed.count() = 0 and result.saved > 0 then
        m.top.nav = { pop: 1 }
        return
    end if
    if result.saved > 0 then
        m.score = m.wanted
        offerRemove()
        if m.score = 0 then m.top.setFocus(true)
        paint()
    end if
    tell(m.status, txt("Não aceitaram a nota: ") + joinText(result.failed, ", ") + ". " + txt("Confira a internet da TV e a conta em Serviços."))
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.actions.hasFocus() then
        if key <> "up" then return false
        m.top.setFocus(true)
        paint()
        return true
    end if
    if key = "left" or key = "right" then
        move = 1
        if key = "left" then move = -1
        if m.at + move < 0 or m.at + move > 9 then return true
        m.at = m.at + move
        paint()
        return true
    else if key = "down" and m.actions.visible then
        m.actions.setFocus(true)
        paint()
        return true
    else if key = "OK" then
        send(m.at + 1)
        return true
    end if
    return false
end function
