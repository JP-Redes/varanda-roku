sub init()
    for each id in ["disc", "letter", "sign", "photo", "corners", "ring"]
        m[id] = m.top.findNode(id)
    end for
    m.letter.font = sharedFont("display", 96)
    m.photo.observeField("loadStatus", "onPhoto")
    onSize()
    ' Receber a cor que já é a inicial não dispara o aviso de mudança.
    onColor()
end sub

sub onRound()
    if not m.top.round or m.mask <> invalid then return
    m.mask = CreateObject("roSGNode", "MaskGroup")
    m.mask.maskUri = "pkg:/images/disco.png"
    ' A máscara é medida em pontos da TV, e muitas desenham em 720p esta tela feita em 1080p.
    m.maskScale = CreateObject("roDeviceInfo").GetUIResolution().height / 1080
    m.top.insertChild(m.mask, 0)
    for each node in [m.disc, m.letter, m.photo]
        node.reparent(m.mask, false)
    end for
    m.corners.uri = ""
    m.ring.uri = "pkg:/images/argola.png"
    onSize()
end sub

sub onSize()
    size = m.top.size
    m.photo.loadWidth = size * m.top.zoom
    m.photo.loadHeight = size * m.top.zoom
    for each node in [m.disc, m.letter, m.photo]
        node.width = size
        node.height = size
    end for
    ' O recorte passa 2 px da foto para não sobrar fio de cor na borda.
    m.corners.width = size + 4
    m.corners.height = size + 4
    m.corners.translation = [-2, -2]
    if m.mask <> invalid then m.mask.maskSize = [size * m.maskScale, size * m.maskScale]
    m.ring.width = size + 10
    m.ring.height = size + 10
    m.ring.translation = [-5, -5]
    m.sign.width = size * 0.36
    m.sign.height = size * 0.36
    m.sign.translation = [size * 0.32, size * 0.32]
    if m.photo.visible then insetDisc(2)
    onName()
end sub

sub onColor()
    hex = m.top.color
    if Left(hex, 1) = "#" then hex = "0x" + Mid(hex, 2, 6) + "FF"
    m.disc.blendColor = hex
    m.letter.color = inkFor(m.top.color)
end sub

sub onName()
    letter = UCase(Left(m.top.name, 1))
    m.letter.font = face("display", Int(m.top.size * 0.46), letter)
    m.letter.text = letter
end sub

sub onIcon()
    m.sign.uri = m.top.icon
    m.sign.visible = m.top.icon <> ""
    m.letter.visible = m.top.icon = ""
end sub

sub onUri()
    m.photo.visible = false
    insetDisc(0)
    m.corners.visible = false
    m.photo.uri = m.top.uri
end sub

sub onPhoto()
    if m.photo.loadStatus <> "ready" then return
    m.photo.visible = true
    insetDisc(2)
    m.corners.visible = true
end sub

' A cor fica atrás da foto, que pode ter fundo transparente, mas sem aparecer como um fio na borda.
sub insetDisc(gap as integer)
    m.disc.width = m.top.size - 2 * gap
    m.disc.height = m.top.size - 2 * gap
    m.disc.translation = [gap, gap]
end sub

sub onLevel()
    m.ring.opacity = m.top.level
end sub
