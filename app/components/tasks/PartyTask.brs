' A sala em que esta TV está. Uma só para o app inteiro, guardada em m.global.partyTask.
sub init()
    m.top.functionName = "attend"
end sub

' A Roku não abre WebSocket seguro: a TV pergunta à sala de tempos em tempos e avisa os outros por HTTP.
sub attend()
    port = CreateObject("roMessagePort")
    m.top.observeField("order", port)
    m.room = invalid
    m.lastOrder = 0
    runOrder(m.top.order)
    while true
        pause = 0
        if m.room <> invalid then
            pause = 10000
            if m.room.watching then pause = 2500
        end if
        event = wait(pause, port)
        if type(event) = "roSGNodeEvent" then runOrder(event.getData()) else beat()
    end while
end sub

sub publishRoom()
    party = {}
    if m.room <> invalid then
        party = {
            id: m.room.id, code: m.room.code, member: m.room.member, host: m.room.host, hostOnly: m.room.hostOnly, members: m.room.members, max: m.room.max
            media: m.room.media, key: keyOfMedia(m.room.media), playback: m.room.playback, offset: m.room.offset
        }
    end if
    m.top.party = party
end sub

sub tellEvent(kind as string, name = "" as string)
    print "[sala] "; kind
    m.top.event = { kind: kind, name: name }
end sub
