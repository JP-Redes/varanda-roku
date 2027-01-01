' Modo ambiente: depois de um tempo sem tocar no controle, imagens dos títulos do Início e a hora.
' params.list: [{ name, background }]
sub init()
    for each id in ["clock", "title", "turn", "words"]
        m[id] = m.top.findNode(id)
    end for
    m.at = -1
    m.turn.observeField("fire", "nextPicture")
end sub

sub onShow(unused = invalid as dynamic)
    m.top.setFocus(true)
    nextPicture()
    m.turn.control = "start"
end sub

sub nextPicture()
    list = m.top.params.list
    m.at = (m.at + 1) mod list.count()
    setBackdrop(list[m.at].background)
    m.title.font = face("strong", 36, list[m.at].name)
    m.title.text = list[m.at].name
    m.clock.text = clockOf(nowSeconds())
    ' As letras mudam de lugar para não marcar telas OLED.
    m.words.translation = [96 + 24 * (m.at mod 4), 822 - 18 * (m.at mod 3)]
end sub

sub onClose(unused = invalid as dynamic)
    m.turn.control = "stop"
end sub

' Qualquer tecla volta para onde a pessoa estava.
function onKeyEvent(key as string, press as boolean) as boolean
    if press then m.top.nav = { pop: 1 }
    return true
end function
