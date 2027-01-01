' Assistir junto dentro do player: segue o ponto da sala e avisa a sala do que a pessoa faz aqui.

sub startPartySync()
    params = m.top.params
    m.partyKey = partyKey(params.meta.type, params.meta.id, params.video.season, params.video.episode)
    m.partyMark = ""
    m.partyLead = 0
    m.partyMisses = 0
    m.partyTimer = m.top.createChild("Timer")
    m.partyTimer.duration = 0.5
    m.partyTimer.repeat = true
    m.partyTimer.observeField("fire", "onPartyTick")
    if m.global.partyTask <> invalid then watchParty()
end sub

sub watchParty()
    if m.partyWatched = true then return
    m.partyWatched = true
    partyTask().observeFieldScoped("party", "onParty")
    partyTask().observeFieldScoped("event", "onPartyEvent")
    onParty()
end sub

sub onParty()
    m.party = currentParty()
    if m.party = invalid then
        m.partyTimer.control = "stop"
        m.partyLine.text = ""
        m.partyOwn = invalid
        m.partyMark = ""
        m.partyStatus = ""
        tuneClock()
    else
        tuneClock()
        m.partyLine.text = txt("Sala ") + showCode(m.party.code) + "     " + peopleText(m.party)
        m.partyTimer.control = "start"
    end if
    if m.partyOpen = true and m.drawerOpen then fillPartyDrawer()
end sub

sub onPartyEvent(event as object)
    if m.leaving then return
    news = event.getData()
    if news.kind = "media" then
        followParty()
        return
    end if
    if news.kind = "entered" and not (m.partyOpen = true and m.drawerOpen) then partyNote(m.partyLine.text)
    text = partyNews(news)
    if text <> "" then partyNote(text)
end sub

sub partyNote(text as string)
    m.partyText.font = face("strong", 30, text)
    m.partyText.text = text
    ' Com o painel aberto, o aviso fica ao lado dele: atrás, só o começo aparecia.
    m.partyNote.translation = [1104, 150]
    if m.drawerOpen then m.partyNote.translation = [456, 210]
    announce(text)
    glide(m.partyNote, "opacity", m.partyNote.opacity, 1.0, 0.25)
    ' O aviso também serve a um canal ao vivo, que não tem sala.
    if m.partyNoteTime = invalid then
        m.partyNoteTime = m.top.createChild("Timer")
        m.partyNoteTime.duration = 4
        m.partyNoteTime.observeField("fire", "hidePartyNote")
    end if
    m.partyNoteTime.control = "stop"
    m.partyNoteTime.control = "start"
end sub

sub hidePartyNote()
    glide(m.partyNote, "opacity", m.partyNote.opacity, 0.0, 0.25)
end sub

' A sala está neste mesmo vídeo.
function inParty() as boolean
    return m.party <> invalid and m.party.key = m.partyKey
end function

' O que esta TV acabou de mandar vale até a sala responder.
function partyPlayback() as dynamic
    playback = m.party.playback
    if m.partyOwn <> invalid and newerPlayback(m.partyOwn, playback) then playback = m.partyOwn
    return playback
end function

function partyNow() as longinteger
    return localMs() + toLong(m.party.offset)
end function

' false, com um aviso na tela, quando só quem criou a sala controla.
function mayControl() as boolean
    if not inParty() or canControlParty(m.party) then return true
    partyNote(txt("Só quem criou a sala controla o vídeo."))
    return false
end function

sub publishParty(paused as boolean, seconds as float, waiting = false as boolean)
    if not inParty() then return
    playback = partyPlayback()
    seq = 0&
    if playback <> invalid then seq = toLong(playback.seq)
    m.partyOwn = {
        seq: seq + 1, member_id: m.party.member, paused: paused, position_ms: 0& + Int(seconds * 1000), rate: 1, at: partyNow(), media_key: m.partyKey, waiting: waiting
    }
    m.partyMark = markOf(m.partyOwn)
    m.partyMisses = 0
    sendParty({ action: "playback", playback: m.partyOwn })
end sub

function markOf(playback as object) as string
    return toText(playback.seq) + "|" + toText(playback.member_id)
end function

sub partyStatus(status as string)
    if m.partyStatus = status then return
    m.partyStatus = status
    key = m.partyKey
    if status = "browsing" then key = invalid
    sendParty({ action: "status", status: status, key: key })
end sub

sub onPartyTick()
    if m.party = invalid or m.leaving then return
    if not inParty() then
        ' Quem criou a sala passou de episódio: os outros vão junto.
        if m.started and isPartyHost(m.party) and m.party.media.meta_id = m.top.params.meta.id then
            movePartyHere()
        else
            partyStatus("browsing")
        end if
        return
    end if
    state = m.video.state
    if not m.started then
        partyStatus("loading")
        return
    end if
    if state = "buffering" then
        if m.partyStall = invalid then m.partyStall = CreateObject("roTimespan")
        if m.partyStall.TotalMilliseconds() > 1000 then partyStatus("buffering")
        return
    end if
    m.partyStall = invalid
    partyStatus("ready")
    playback = partyPlayback()
    if playback = invalid then
        if isPartyHost(m.party) then publishParty(state = "paused", m.video.position)
        return
    end if
    holdForOthers(playback)
    if m.seekTarget >= 0 or m.settling >= 0 then return
    followPlayback(playback, state)
end sub

sub followPlayback(playback as object, state as string)
    expected = expectedMs(playback, partyNow(), 1000& * m.duration)
    drift = 0& + Int(m.video.position * 1000) - expected
    fresh = markOf(playback) <> m.partyMark
    if fresh then
        m.partyMark = markOf(playback)
        m.partyMisses = 0
    end if
    if isTrue(playback.paused) then
        m.partyMeasure = false
        if fresh and Abs(drift) > 1500 then
            ' Saltar em pausa faz a Roku tocar; a próxima volta pausa de novo.
            partyJump(expected)
        else if state = "playing" then
            m.video.control = "pause"
        end if
        return
    end if
    if state = "paused" then
        m.video.control = "resume"
        return
    end if
    if state <> "playing" or (m.duration > 0 and expected > 1000& * m.duration - 3000) then return
    waited = 99999
    if m.partyJumped <> invalid then waited = m.partyJumped.TotalMilliseconds()
    if waited < 4000 then return
    if m.partyMeasure = true then
        ' Quanto a Roku demora para voltar a tocar depois de um salto: o próximo já cai mais à frente.
        m.partyMeasure = false
        if Abs(drift) < 8000 then m.partyLead = m.partyLead - drift
        if m.partyLead < 0 then m.partyLead = 0
        if m.partyLead > 8000 then m.partyLead = 8000
    end if
    ' Um salto que não acerta alarga a tolerância, para o vídeo não ficar pulando.
    limit = 2000 * (1 + m.partyMisses)
    if Abs(drift) <= limit then return
    if not fresh then m.partyMisses = m.partyMisses + 1
    print "[sala] diferenca de "; drift; " ms, acertando"
    m.partyMeasure = true
    partyJump(expected + m.partyLead)
end sub

sub partyJump(position as longinteger)
    m.position = position \ 1000
    m.settling = m.position
    m.settleClock = CreateObject("roTimespan")
    m.partyJumped = CreateObject("roTimespan")
    m.video.seek = secondsOf(position)
end sub

' O campo seek ignora números do tipo Double, que é o que a divisão de um LongInteger dá.
function secondsOf(position as longinteger) as float
    return position / 1000
end function

' Alguém está carregando e a sala parou para esperar. Quem criou retoma depois de 15 segundos.
sub holdForOthers(playback as object)
    if not isTrue(playback.waiting) then
        m.partyWait = invalid
        return
    end if
    if m.partyWait = invalid then
        m.partyWait = CreateObject("roTimespan")
        partyNote(txt("Esperando os outros carregarem."))
    else if m.partyWait.TotalSeconds() > 15 and isPartyHost(m.party) then
        m.partyWait = invalid
        publishParty(false, secondsOf(toLong(playback.position_ms)))
    end if
end sub

sub movePartyHere()
    params = m.top.params
    m.partyOwn = invalid
    playback = { seq: 1&, member_id: m.party.member, paused: m.video.state = "paused", position_ms: 0& + Int(m.video.position * 1000), rate: 1, at: partyNow(), media_key: m.partyKey, waiting: false }
    if m.party.playback <> invalid then playback.seq = toLong(m.party.playback.seq) + 1
    m.partyMark = markOf(playback)
    sendParty({ action: "media", media: partyMedia(params.meta, params.video, params.stream), playback: playback })
    ' A resposta demora um instante; até lá a sala já conta como estando aqui.
    m.party.key = m.partyKey
    m.party.playback = playback
end sub

' A sala trocou de vídeo.
sub followParty()
    if inParty() or isPartyHost(m.party) then return
    media = m.party.media
    if m.next <> invalid and media.meta_id = m.top.params.meta.id and toInt(media.season) = m.next.season and toInt(media.episode) = m.next.episode then
        playNext()
        return
    end if
    partyNote(txt("A sala mudou para ") + plainText(toText(media.title)) + ".")
end sub

sub goToParty()
    title = partyTitle(m.party.media)
    if title = invalid then return
    persist()
    m.leaving = true
    queue = [title.video]
    if title.meta.id = m.top.params.meta.id then queue = m.top.params.queue
    m.top.nav = { pop: 2, to: "StreamsView", params: { meta: title.meta, video: title.video, queue: queue } }
end sub

sub leavePartyPlayer()
    if m.partyWatched = true then
        partyTask().unobserveFieldScoped("party")
        partyTask().unobserveFieldScoped("event")
    end if
    if m.party = invalid then return
    ' Sozinho na sala, o vídeo para onde esta TV parou.
    if inParty() and m.party.members.count() = 1 and m.started then publishParty(true, m.position)
    partyStatus("browsing")
    m.partyTimer.control = "stop"
end sub

' ---- Gaveta ----

sub openParty()
    m.episodesOpen = false
    m.partyOpen = true
    m.drawerTitle.text = txt("Assistir junto")
    fillPartyDrawer()
    m.drawerOpen = true
    m.hideTimer.control = "stop"
    glide(m.drawer, "translation", [1920, 0], [1200, 0], 0.3)
    drawSkip()
    m.tracks.setFocus(true)
end sub

sub fillPartyDrawer()
    root = listRoot()
    if m.party = invalid then
        if signedIn() then
            root.appendChild(listNode(txt("Criar uma sala"), "", { data: { action: "create" } }))
            root.appendChild(listNode(txt("Os outros usam um código."), "", { dim: true, data: { action: "" } }))
        else
            root.appendChild(listNode(txt("Pede uma conta Nuvio"), "", { data: { action: "" } }))
            root.appendChild(listNode(txt("Entre nela em Ajustes."), "", { dim: true, data: { action: "" } }))
        end if
    else
        host = isPartyHost(m.party)
        root.appendChild(listNode(txt("Código"), "", { badge: showCode(m.party.code), data: { action: "" } }))
        if not inParty() then
            if host then
                root.appendChild(listNode(txt("Trazer a sala para este vídeo"), "", { data: { action: "move" } }))
            else
                root.appendChild(listNode(txt("Ir para o vídeo da sala"), "", { data: { action: "go" } }))
            end if
        end if
        for each member in m.party.members
            badge = ""
            if member.id = m.party.host then badge = txt("Criou a sala")
            if member.id = m.party.member then badge = txt("Você")
            root.appendChild(listNode(member.name, "", { badge: badge, dim: true, data: { action: "" } }))
        end for
        if host then
            badge = txt("Todos")
            if m.party.hostOnly then badge = txt("Só eu")
            root.appendChild(listNode(txt("Quem controla o vídeo"), "", { badge: badge, data: { action: "control" } }))
            root.appendChild(listNode(txt("Encerrar a sala"), "", { data: { action: "leave" } }))
        else
            root.appendChild(listNode(txt("Sair da sala"), "", { data: { action: "leave" } }))
        end if
    end if
    focused = m.tracks.itemFocused
    fitRows(m.tracks, root)
    m.tracks.content = root
    if focused > 0 and focused < root.getChildCount() then m.tracks.jumpToItem = focused
end sub

sub leaveParty()
    sendParty({ action: "leave" })
    closeDrawer()
end sub

sub onLeaveParty()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    m.tracks.setFocus(true)
    if confirmed then leaveParty()
end sub

sub onPartyChosen(action as string)
    if action = "create" then
        watchParty()
        partyNote(txt("Criando a sala…"))
        params = m.top.params
        sendParty({ action: "create", media: partyMedia(params.meta, params.video, params.stream) })
    else if action = "control" then
        sendParty({ action: "hostOnly", value: not m.party.hostOnly })
    else if action = "leave" then
        if m.party.members.count() < 2 then
            leaveParty()
        else if isPartyHost(m.party) then
            showDialog(txt("Encerrar a sala?"), txt("Ela termina para todos os que estão assistindo. O seu vídeo continua."), [txt("Cancelar"), txt("Encerrar a sala")], "onLeaveParty")
        else
            showDialog(txt("Sair da sala?"), txt("Os outros continuam. O seu vídeo deixa de acompanhar o deles."), [txt("Cancelar"), txt("Sair da sala")], "onLeaveParty")
        end if
    else if action = "move" then
        movePartyHere()
        closeDrawer()
    else if action = "go" then
        goToParty()
    end if
end sub
