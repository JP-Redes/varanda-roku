' Pedidos às salas do Nuvio (watch_party_*), com a sessão da própria pessoa.

' A resposta da sala, com error preenchido quando algo falhou.
function askRoom(name as string, params as object) as object
    result = rpc("watch_party_" + name, params)
    json = result.json
    if isArray(json) then json = json[0]
    if requestOk(result) and isMap(json) then return json
    text = ""
    if isMap(json) then
        if toText(json.code) = "PGRST202" then return { error: "missing" }
        text = LCase(toText(json.message) + " " + toText(json.details))
    end if
    for each code in ["party_not_found", "party_full", "party_ended", "not_member", "removed", "rate_limited", "unavailable"]
        if Instr(1, text, code) > 0 then return { error: code }
    end for
    return { error: "network" }
end function

' Como a pessoa aparece para os outros: o nome e a foto do perfil em uso.
function roomIdentity() as object
    profile = currentProfile()
    name = "Varanda"
    params = { p_device_id: clientId(), p_avatar_url: invalid, p_avatar_color: invalid }
    if profile <> invalid then
        name = Left(plainText(toText(profile.name, name)), 40)
        if hasPrefix(toText(profile.uri), "https://") and Len(profile.uri) <= 512 then params.p_avatar_url = profile.uri
        color = toText(profile.color)
        if CreateObject("roRegex", "^#[0-9A-F]{6}$", "i").IsMatch(color) then params.p_avatar_color = color
    end if
    params.p_display_name = name
    return params
end function

function enterRoom(name as string, extra as object) as object
    params = roomIdentity()
    params.append(extra)
    params.p_profile_index = toInt(storeRead("session", {}).profile, 1)
    snapshot = askRoom(name, params)
    if toText(snapshot.error) = "missing" then
        ' Servidor que ainda não conhece perfis.
        params.Delete("p_profile_index")
        snapshot = askRoom(name, params)
    end if
    return snapshot
end function

sub runOrder(order as dynamic)
    if not isMap(order) or toInt(order.id) <= m.lastOrder then return
    m.lastOrder = toInt(order.id)
    action = toText(order.action)
    if action = "create" or action = "join" then
        if not signedIn() then
            tellEvent("failed", "signin")
            return
        end if
        if m.room <> invalid then leaveRoom()
        sent = localMs()
        if action = "create" then
            snapshot = enterRoom("create", { p_media: order.media, p_playback: invalid })
        else
            snapshot = enterRoom("join", { p_code: order.code })
        end if
        back = localMs()
        if not openRoom(snapshot) then
            tellEvent("failed", toText(snapshot.error, "network"))
            return
        end if
        if snapshot.server_time_ms <> invalid then m.room.offset = toLong(snapshot.server_time_ms) + (back - sent) \ 2 - back
        tuneClock()
        publishRoom()
        tellEvent("entered")
    else if m.room = invalid then
        return
    else if action = "leave" then
        leaveRoom()
        publishRoom()
    else if action = "playback" then
        if not canControlParty(m.room) or not newerPlayback(order.playback, m.room.playback) then return
        m.room.playback = order.playback
        publishRoom()
        shout("state", order.playback)
        applySnapshot(askRoom("update", { p_party_id: m.room.id, p_device_id: clientId(), p_playback: order.playback }))
    else if action = "media" then
        if not isPartyHost(m.room) then return
        m.room.media = order.media
        m.room.playback = order.playback
        publishRoom()
        applySnapshot(askRoom("update", { p_party_id: m.room.id, p_device_id: clientId(), p_media: order.media, p_playback: order.playback }))
    else if action = "status" then
        m.room.watching = order.status <> "browsing"
        shout("status", { member_id: m.room.member, status: order.status, media_key: order.key })
    else if action = "hostOnly" then
        applySnapshot(askRoom("set_host_only", { p_party_id: m.room.id, p_device_id: clientId(), p_host_only: order.value }))
    end if
end sub

function openRoom(snapshot as object) as boolean
    info = snapshot.party
    if toText(snapshot.error) <> "" or not isMap(info) or toText(info.id) = "" or toText(snapshot.member_id) = "" then return false
    offset = 0&
    watching = false
    if m.room <> invalid then
        offset = m.room.offset
        watching = m.room.watching
    end if
    m.room = { id: toText(info.id), code: toText(info.code), member: toText(snapshot.member_id), host: "", hostOnly: false, members: [], max: 0, media: {}, playback: invalid, offset: offset, watching: watching }
    fillRoom(snapshot)
    return true
end function

sub fillRoom(snapshot as object)
    info = snapshot.party
    m.room.host = toText(info.host_member_id)
    m.room.hostOnly = isTrue(info.host_only)
    m.room.max = toInt(info.max_members)
    m.room.members = []
    for each entry in asList(snapshot.members)
        if isMap(entry) then m.room.members.push({ id: toText(entry.id), name: plainText(toText(entry.display_name, "Nuvio")) })
    end for
    changed = isMap(info.media) and keyOfMedia(info.media) <> keyOfMedia(m.room.media)
    if isMap(info.media) then m.room.media = info.media
    if changed then m.room.playback = invalid
    candidate = info.playback
    if not isMap(candidate) then return
    if toText(candidate.media_key) <> "" and toText(candidate.media_key) <> keyOfMedia(m.room.media) then return
    if newerPlayback(candidate, m.room.playback) then m.room.playback = candidate
end sub

' Compara com o que se sabia e conta o que mudou.
sub applySnapshot(snapshot as object)
    problem = toText(snapshot.error)
    if problem = "not_member" then
        ' Caiu da lista por falta de sinal: volta com o mesmo código. Quem foi retirado recebe outra resposta.
        snapshot = enterRoom("join", { p_code: m.room.code })
        problem = toText(snapshot.error)
        if problem = "" and not openRoom(snapshot) then problem = "party_ended"
        if problem = "" then publishRoom()
        if problem = "" or problem = "network" then return
    end if
    if problem = "party_ended" or problem = "removed" or problem = "party_not_found" or problem = "unavailable" then
        m.room = invalid
        publishRoom()
        if problem = "removed" then tellEvent("removed") else tellEvent("ended")
        return
    end if
    if problem <> "" or not isMap(snapshot.party) or toText(snapshot.party.id) <> m.room.id then return
    old = {}
    old.append(m.room)
    before = FormatJson([old.host, old.hostOnly, old.members, old.media, old.playback])
    fillRoom(snapshot)
    if FormatJson([m.room.host, m.room.hostOnly, m.room.members, m.room.media, m.room.playback]) = before then return
    publishRoom()
    for each entry in m.room.members
        if memberName(old, entry.id) = "" and entry.id <> m.room.member then tellEvent("joined", entry.name)
    end for
    for each entry in old.members
        if memberName(m.room, entry.id) = "" then tellEvent("left", entry.name)
    end for
    if keyOfMedia(old.media) <> keyOfMedia(m.room.media) then
        tellEvent("media", toText(m.room.media.title))
    else if m.room.playback <> invalid and toText(m.room.playback.member_id) <> m.room.member and newerPlayback(m.room.playback, old.playback) then
        change = partyMove(old.playback, m.room.playback)
        if change <> "" then tellEvent(change, memberName(m.room, m.room.playback.member_id))
    end if
    if old.hostOnly <> m.room.hostOnly and not isPartyHost(m.room) then
        if m.room.hostOnly then tellEvent("locked") else tellEvent("unlocked")
    end if
end sub

sub beat()
    if not signedIn() then
        m.room = invalid
        publishRoom()
        return
    end if
    applySnapshot(askRoom("heartbeat", { p_party_id: m.room.id, p_device_id: clientId() }))
end sub

' Quem criou a sala encerra para todos; os outros só saem.
sub leaveRoom()
    name = "leave"
    if isPartyHost(m.room) then name = "end"
    askRoom(name, { p_party_id: m.room.id, p_device_id: clientId() })
    m.room = invalid
end sub

' A melhor de três medidas do relógio do servidor é a de resposta mais rápida.
sub tuneClock()
    best = 0
    for i = 1 to 3
        sent = localMs()
        result = rpc("watch_party_clock", {})
        back = localMs()
        trip = back - sent
        if requestOk(result) and toLong(result.json) > 0 and (i = 1 or trip < best) then
            best = trip
            m.room.offset = toLong(result.json) + trip \ 2 - back
        end if
    end for
    print "[sala] relogio: ida e volta="; best
end sub

' Aviso na hora para quem está com o canal aberto (o app oficial). Sem ele, os outros ainda sabem pela sala.
sub shout(event as string, payload as object)
    if m.shoutOff = true then return
    body = { messages: [{ topic: "watch-party:" + m.room.id, event: event, payload: payload, private: true }] }
    if not requestOk(cloudCall("/realtime/v1/api/broadcast?nuvio_realtime=1", body)) then
        m.shoutFails = toInt(m.shoutFails) + 1
        if m.shoutFails >= 3 then m.shoutOff = true
    else
        m.shoutFails = 0
    end if
end sub
