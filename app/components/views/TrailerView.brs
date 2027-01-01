' O trailer em tela cheia. Se ele não vier, oferece o app YouTube.
sub init()
    m.video = m.top.findNode("video")
    m.wait = m.top.findNode("wait")
    m.video.observeField("state", "onState")
    m.wait.mode = "pulse"
end sub

sub onShow(unused = invalid as dynamic)
    m.video.setFocus(true)
    if m.task = invalid then m.task = startTask("findTrailer", { meta: m.top.params.meta, clip: m.top.params.clip }, "onStream")
end sub

sub onStream(event as object)
    if not m.top.active then return
    found = event.getData()
    if found.url = "" then
        askYoutube()
        return
    end if
    m.video.setHttpAgent(CreateObject("roHttpAgent"))
    m.video.content = playable(found, invalid)
    m.video.control = "play"
end sub

sub onState()
    state = m.video.state
    print "[trailer] estado="; state
    if state = "playing" then
        m.wait.mode = ""
        m.wait.visible = false
    else if state = "finished" then
        m.top.nav = { pop: 1 }
    else if state = "error" then
        askYoutube()
    end if
end sub

sub askYoutube()
    if m.top.params.id = "" then
        m.top.nav = { pop: 1 }
        return
    end if
    m.wait.mode = ""
    m.wait.visible = false
    showDialog(txt("Assistir ao trailer?"), txt("Ele abre no app YouTube. Para voltar, abra o Varanda de novo."), [txt("Cancelar"), txt("Abrir o YouTube")], "onYoutube")
    m.top.getScene().dialog.observeField("wasClosed", "onAnswered")
end sub

sub onYoutube()
    m.confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
end sub

sub onAnswered()
    if m.confirmed = true then
        m.openTask = startTask("trailer", { id: m.top.params.id }, "onOpened")
    else
        m.top.nav = { pop: 1 }
    end if
end sub

sub onOpened(event as object)
    if event.getData().ok then return
    m.confirmed = false
    showDialog(txt("O trailer não abriu"), txt("O app YouTube não está instalado nesta Roku. Instale-o pela loja e tente de novo."))
    m.top.getScene().dialog.observeField("wasClosed", "onAnswered")
end sub

sub onClose(unused = invalid as dynamic)
    m.video.control = "stop"
end sub
