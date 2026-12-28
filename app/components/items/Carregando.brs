' Capa do episódio ao fundo, desfocada por tasks/blur.brs.
sub init()
    for each id in ["blur", "art", "title", "line", "wait", "status", "limit", "reveal"]
        m[id] = m.top.findNode(id)
    end for
    m.blur.observeField("loadStatus", "onBlur")
    m.art.observeField("loadStatus", "onArt")
    m.limit.observeField("fire", "onLate")
end sub

sub onActive()
    m.wait.mode = ""
    if m.top.active then m.wait.mode = "pulse"
    m.top.visible = m.top.active
    m.limit.control = "stop"
    if m.top.active then m.limit.control = "start"
end sub

sub onPicture()
    m.blur.opacity = 0
    m.blur.uri = ""
    if m.top.picture = "" then return
    ready = m.global.blur
    if ready.uri = m.top.picture then
        ' A tela anterior já preparou este fundo: entra pronto, sem novo efeito.
        m.quick = true
        m.blur.uri = ready.file
        return
    end if
    m.quick = false
    m.task = CreateObject("roSGNode", "ApiTask")
    m.task.action = "blur"
    m.task.params = { uri: m.top.picture }
    m.task.observeField("result", "onBlurred")
    m.task.control = "run"
end sub

sub onBlurred(event as object)
    result = event.getData()
    print "[desfoque] pronto="; result.file <> ""
    if result.uri = m.top.picture then m.blur.uri = result.file
end sub

sub onBlur()
    if m.blur.loadStatus <> "ready" then return
    if m.quick then m.blur.opacity = 0.8 else m.reveal.control = "start"
end sub

sub onTitle()
    size = 75
    if Len(m.top.title) > 30 then size = 54
    m.title.font = face("display", size, m.top.title)
    m.title.text = m.top.title
    m.title.visible = m.top.logo = ""
end sub

sub onLogo()
    m.art.visible = false
    m.title.visible = m.top.logo = ""
    m.art.uri = m.top.logo
end sub

sub onArt()
    if m.art.loadStatus = "failed" then m.title.visible = true
    if m.art.loadStatus <> "ready" or m.art.bitmapWidth <= 0 or m.art.bitmapHeight <= 0 then return
    share = 720 / m.art.bitmapWidth
    if 210 / m.art.bitmapHeight < share then share = 210 / m.art.bitmapHeight
    m.art.width = m.art.bitmapWidth * share
    m.art.height = m.art.bitmapHeight * share
    m.art.translation = [960 - m.art.width / 2, 540 - m.art.height]
    m.art.visible = true
    m.title.visible = false
end sub

sub onLine()
    m.line.font = face("strong", 36, m.top.line)
    m.line.text = m.top.line
end sub

sub onStatus()
    m.status.text = m.top.status
end sub

sub onLate()
    if m.top.late <> "" then m.status.text = m.top.late
end sub
