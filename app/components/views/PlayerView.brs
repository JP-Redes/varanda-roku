sub init()
    for each id in ["video", "loader", "episodesDrawer", "seasonName", "episodeList", "skip", "skipBack", "skipIcon", "skipText", "upNext", "nextBack", "nextIcon", "nextName", "nextTitle", "drawerTip", "controls", "title", "episode", "fill", "knob", "now", "total", "rail", "buttons", "tip", "liveTip", "wait", "drawer", "drawerTitle", "partyLine", "partyNote", "partyText", "drawerBack", "tracks", "hideTimer", "seekTimer", "holdTimer"]
        m[id] = m.top.findNode(id)
    end for
    m.slow = m.top.createChild("Timer")
    m.slow.duration = 20
    m.slow.observeField("fire", "onSlow")
    m.shown = false
    m.drawerOpen = false
    m.seekTarget = -1
    m.started = false
    m.drawerBack.color = "0x15171CFF"
    m.zone = "buttons"
    m.settling = -1
    m.holdTimer.observeField("fire", "onHold")
    m.tracks.content = listRoot()
    m.tracks.observeField("itemSelected", "onTrack")
    m.episodeList.content = listRoot()
    m.episodeList.observeField("itemSelected", "onEpisodePicked")
    m.hideTimer.observeField("fire", "hideControls")
    m.seekTimer.observeField("fire", "commitSeek")
    m.lastSaved = 0
    m.position = 0
    m.duration = 0
    m.completed = false
    m.leaving = false
    m.segments = []
    m.segment = invalid
    m.skipShown = false
    ' Sem um agente próprio, os cabeçalhos do vídeo ficariam no agente do app e iriam junto com as capas.
    m.video.setHttpAgent(CreateObject("roHttpAgent"))
    m.video.observeField("state", "onState")
    m.video.observeField("position", "onPosition")
end sub

sub onShow(unused = invalid as dynamic)
    if m.task = invalid then
        params = m.top.params
        m.live = params.live = true
        m.next = invalid
        if not m.live then m.next = findNext()
        showLoader(m.loader, params.meta, params.video)
        m.loader.status = txt("Preparando vídeo e legendas")
        m.loader.late = txt("A fonte está demorando. Voltar cancela.")
        setHeadline(m.title, params.meta.name, 54)
        if episodeCode(params.video) <> "" then
            m.episode.text = episodeCode(params.video) + "     " + params.video.title
            m.episode.font = face("strong", 30, m.episode.text)
        end if
        if m.live then
            m.episode.text = txt("Ao vivo     ") + params.video.title
            m.episode.font = face("strong", 30, m.episode.text)
            m.loader.status = txt("Abrindo o canal")
            m.loader.late = txt("O canal está demorando. Voltar cancela.")
            for each part in [m.rail, m.fill, m.knob, m.now, m.total]
                part.visible = false
            end for
            m.liveTip.visible = params.channels.count() > 1
        end if
        if m.live then
            channel = params.channels[params.at]
            m.guideTask = startTask("guide", { channels: [guideChannel(channel)] }, "onGuide")
        end if
        ' Canais e arquivos só desta pessoa não vão para uma sala.
        m.shareable = not m.live and params.saved = invalid and canShareTitle(params.meta)
        if m.shareable then startPartySync()
        if m.next <> invalid then m.nextTitle.text = episodeCode(m.next) + "  " + m.next.title
        buildButtons()
        resume = 0.0
        progress = findProgress(params.meta.id)
        if progress <> invalid and progress.video.id = params.video.id and toInt(progress.duration) > 0 then resume = progress.position / progress.duration
        about = { title: joinText([params.meta.name, episodeCode(params.video)], "  "), art: toText(params.meta.background) }
        if about.art = "" and Left(params.meta.id, 2) = "tt" then about.art = "https://images.metahub.space/background/medium/" + params.meta.id + "/img"
        m.request = { about: about, type: params.meta.type, id: params.video.id, stream: params.stream, subtitles: params.subtitles, resume: resume, video: { season: toInt(params.video.season), episode: toInt(params.video.episode) } }
        m.task = startTask("prepare", m.request, "onPrepared")
        if params.saved <> invalid then
            m.loader.status = txt("Abrindo no ") + params.stream.name
            m.slow.duration = 40
        end if
        if params.stream.torrent <> invalid then
            ' O servidor já tem o começo, mas o ponto em que a pessoa parou ainda precisa chegar.
            m.slow.duration = 120
            m.loader.status = txt("Procurando quem tem o arquivo")
            if params.stream.service <> "" then
                m.slow.duration = 40
                m.loader.status = txt("Abrindo no ") + params.stream.service
            end if
            m.loader.late = ""
            m.task.observeField("chunk", "onTorrent")
        end if
        if not m.live then m.segmentTask = startTask("segments", { type: params.meta.type, id: params.video.id, metaId: params.meta.id, season: toInt(params.video.season), episode: toInt(params.video.episode) }, "onSegments")
    end if
    m.top.setFocus(true)
end sub

sub onGuide(event as object)
    m.programs = event.getData().programs[m.top.params.channels[m.top.params.at].url]
    showProgram()
end sub

sub showProgram()
    line = programLine(m.programs, nowSeconds())
    if line = "" then line = txt("Ao vivo     ") + m.top.params.video.title
    m.episode.font = face("strong", 30, line)
    m.episode.text = line
end sub

sub onTorrent(event as object)
    if m.leaving then return
    m.loader.status = event.getData().status
    ' A cena mantém o torrent aberto no servidor e o encerra ao sair daqui.
    m.global.torrentSession = event.getData().session
end sub

sub onSegments(event as object)
    m.segments = event.getData().list
    print "[player] trechos="; m.segments.count()
end sub

function findNext() as dynamic
    params = m.top.params
    for i = 0 to params.queue.count() - 2
        if params.queue[i].id = params.video.id then
            candidate = params.queue[i + 1]
            if candidate.released <> "" and candidate.released > nowIso() then return invalid
            return candidate
        end if
    end for
    return invalid
end function

sub onPrepared(event as object)
    if m.leaving then return
    result = event.getData()
    if result.problem <> invalid then
        giveUp(result.problem, result.waiting = true)
        return
    end if
    m.more = result.more = true
    m.switching = false
    params = m.top.params
    content = CreateObject("roSGNode", "ContentNode")
    content.url = result.url
    content.streamFormat = result.format
    if hasPrefix(result.url, "https://") then
        content.HttpCertificatesFile = "common:/certs/ca-bundle.crt"
    end if
    headers = []
    for each list in [params.stream.headers, result.headers]
        if list <> invalid then
            for each name in list
                headers.push(name + ":" + toText(list[name]))
            end for
        end if
    end for
    ' Mesmo vazia: sem o campo, a Roku repete os cabeçalhos do vídeo anterior.
    content.HttpHeaders = headers
    tracks = safeTracks(result.subtitles, params.stream.headers, result.url)
    if tracks.count() > 0 then content.SubtitleTracks = tracks
    progress = findProgress(params.meta.id)
    if progress <> invalid and progress.video.id = params.video.id and progress.position > 0 then m.position = progress.position
    ' No Jellyfin, vale o ponto mais recente: o desta TV ou o de outro aparelho.
    m.playing = result.playing
    if toInt(result.start) > 0 and (m.position = 0 or toInt(result.startAt) > toInt(progress.at)) then m.position = result.start
    if inParty() and partyPlayback() <> invalid then m.position = expectedMs(partyPlayback(), partyNow()) \ 1000
    if m.position > 0 then content.PlayStart = m.position
    print "[player] formato="; result.format; " legendas="; tracks.count(); " inicio="; m.position
    if not m.live then m.loader.status = txt("Abrindo o vídeo")
    m.video.content = content
    m.video.control = "play"
    m.slow.control = "start"
end sub

sub onState()
    state = m.video.state
    print "[player] estado="; state; " posicao="; m.video.position
    ' Depois de um erro, a Roku ainda avisa que a fonte antiga terminou.
    if m.leaving or m.switching = true then return
    if state = "playing" then
        m.slow.control = "stop"
        setWaiting(false)
        paintButtons()
        if m.shown then showControls()
        if not m.started then
            m.started = true
            m.loader.active = false
            showControls()
            report("start")
        end if
    else if state = "buffering" then
        setWaiting(m.started)
    else if state = "paused" then
        setWaiting(false)
        paintButtons()
        showControls()
        persist()
    else if state = "finished" then
        finish()
    else if state = "error" then
        ' errorStr pode trazer o endereço do vídeo, com chave ou senha.
        print "[player] erro "; m.video.errorCode
        giveUp(txt("A Roku não conseguiu abrir o vídeo (código ") + m.video.errorCode.toStr() + txt("). O formato pode não ser aceito ou o link expirou."))
    end if
end sub

sub onSlow()
    if m.leaving then return
    if m.live then
        giveUp(txt("O canal não começou em ") + Int(m.slow.duration).toStr() + txt(" segundos. Ele pode estar fora do ar."))
        return
    end if
    giveUp(txt("O vídeo não começou em ") + Int(m.slow.duration).toStr() + txt(" segundos. O link pode ter expirado."))
end sub

' Volta para a tela de fontes, que tenta outra ou explica o que houve. O ponto do vídeo fica guardado.
' waiting: a fonte ainda vai ficar pronta; não vale abrir outra no lugar dela sem perguntar.
sub giveUp(reason as string, waiting = false as boolean)
    print "[player] desistiu: "; reason
    if m.more = true then
        tryNextSource()
        return
    end if
    persist()
    m.leaving = true
    m.slow.control = "stop"
    m.global.sourceFailed = { reason: reason, stream: m.top.params.stream, waiting: waiting }
    m.top.nav = { pop: 1 }
end sub

' O addon mandou mais de uma fonte para o canal: tenta a próxima sem sair daqui.
sub tryNextSource()
    m.more = false
    m.switching = true
    m.slow.control = "stop"
    m.video.control = "stop"
    if m.started then setWaiting(true) else m.loader.status = txt("Tentando outra fonte do canal")
    m.request.skip = toInt(m.request.skip) + 1
    m.task = startTask("prepare", m.request, "onPrepared")
end sub

sub onPosition()
    if m.leaving then return
    reported = Int(m.video.position)
    ' Logo após um salto a Roku ainda informa a posição antiga.
    if m.settling >= 0 then
        if Abs(reported - m.settling) > 15 and m.settleClock.TotalSeconds() < 8 then return
        m.settling = -1
    end if
    m.position = reported
    if m.live then return
    m.duration = Int(m.video.duration)
    if Abs(m.position - m.lastSaved) >= 15 then persist()
    if m.shown and m.seekTarget < 0 then drawTime(m.position)
    offer = m.next <> invalid and m.duration > 300 and (m.duration - m.position <= 40 or inFinalCredits())
    trackSegment(offer)
    if offer and not m.offered = true then
        m.offered = true
        m.upNext.visible = true
        glide(m.upNext, "opacity", 0.0, 1.0, 0.3)
        drawNext()
        announce(txt("Próximo episódio. ") + m.nextTitle.text)
    end if
    if not offer then
        m.offered = false
        m.upNext.visible = false
        if m.zone = "next" then
            m.zone = "bar"
            paintButtons()
        end if
    end if
end sub

' ---- Pular abertura, resumo e créditos ----

' Créditos que vão até o fim: ali o útil é o próximo episódio, não um salto.
function untilEnd(segment as object) as boolean
    return segment.kind = "outro" and m.duration > 0 and m.duration - segment.finish < 20
end function

function inFinalCredits() as boolean
    for each segment in m.segments
        if untilEnd(segment) and segment.start > m.duration / 2 and m.position >= segment.start then return true
    end for
    return false
end function

sub trackSegment(offeringNext as boolean)
    found = invalid
    if m.started and not offeringNext then
        for each segment in m.segments
            if m.position >= segment.start and m.position < segment.finish - 1 and not untilEnd(segment) then found = segment
        end for
    end if
    id = ""
    if found <> invalid then id = found.kind
    if id <> toText(m.segmentId) then
        m.segmentId = id
        m.segment = found
        m.skipDismissed = false
        m.skipClock = CreateObject("roTimespan")
        if found <> invalid then
            m.skipText.text = found.label
            ' O botão tem o tamanho do texto, encostado na margem direita.
            m.skipText.width = 0
            m.skipBack.width = 84 + m.skipText.boundingRect().width + 36
            m.skip.translation = [1824 - m.skipBack.width, 660]
            announce(found.label)
        else if m.zone = "skip" then
            m.zone = "bar"
            paintButtons()
        end if
    end if
    drawSkip()
end sub

' Aparece por 10 segundos; depois disso, só junto com os controles.
sub drawSkip()
    drawNext()
    visible = m.segment <> invalid and not m.drawerOpen
    if visible and not m.shown then visible = not m.skipDismissed and m.skipClock.TotalSeconds() < 10
    if visible then
        focused = not m.shown or m.zone = "skip"
        m.skipBack.blendColor = corPainel()
        m.skipText.color = corClara()
        m.skipIcon.blendColor = corClara()
        if focused then
            m.skipBack.blendColor = corClara()
            m.skipText.color = corTinta()
            m.skipIcon.blendColor = corTinta()
        end if
    end if
    if visible = m.skipShown then return
    m.skipShown = visible
    if visible then glide(m.skip, "opacity", m.skip.opacity, 1.0, 0.25) else glide(m.skip, "opacity", m.skip.opacity, 0.0, 0.2)
end sub

' Branco só quando OK de fato abre o próximo episódio.
sub drawNext()
    focused = not m.shown or m.zone = "next"
    m.nextBack.blendColor = corPainel()
    ink = corClara()
    if focused then
        m.nextBack.blendColor = corClara()
        ink = corTinta()
    end if
    m.nextIcon.blendColor = ink
    m.nextName.color = ink
    m.nextTitle.color = ink
end sub

sub skipSegment()
    if not mayControl() then return
    target = m.segment.finish
    if m.duration > 0 and target > m.duration - 5 then target = m.duration - 5
    print "[player] pulou "; m.segment.kind; " de "; m.position; " para "; target
    m.seekTimer.control = "stop"
    m.seekTarget = -1
    m.segment = invalid
    m.segmentId = ""
    m.position = target
    m.settling = target
    m.settleClock = CreateObject("roTimespan")
    m.video.seek = target
    publishParty(false, target)
    if m.shown then closeControls()
    drawSkip()
end sub

' O servidor Jellyfin também guarda o ponto; quem envia é a cena, que continua viva quando o player fecha.
sub report(stage as string)
    if m.playing = invalid or m.top.params.dryRun = true then return
    m.global.playReport = { stage: stage, playing: m.playing, position: m.position, paused: m.video.state = "paused" }
end sub

' Mesma regra do NuvioTV: a partir de 90% conta como visto.
sub persist()
    if m.top.params.dryRun = true or m.live = true then return
    if not m.leaving then report("progress")
    if m.completed or m.position < 5 or m.duration <= 0 then return
    m.lastSaved = m.position
    params = m.top.params
    if m.position >= m.duration * 0.9 then
        complete()
    else
        saveProgress(params.meta, params.video, m.position, m.duration)
    end if
end sub

sub complete()
    if m.completed then return
    m.completed = true
    if m.top.params.dryRun = true then return
    params = m.top.params
    if episodeCode(params.video) <> "" then markWatched(params.meta.id, params.video)
    dropProgress(params.meta.id)
    ' A conta precisa da posição final e do registro de visto.
    queueProgress({ meta: compactMeta(params.meta), video: compactVideo(params.video), position: m.position, duration: m.duration })
    enqueue("w:" + params.meta.id + ":" + params.video.id, { kind: "watched", meta: compactMeta(params.meta), video: compactVideo(params.video) })
    if queueHistory(params.meta, params.video) then m.global.historyRequest = true
    m.global.syncRequest = "push"
end sub

sub finish()
    if m.live then
        giveUp(txt("A transmissão deste canal terminou."))
        return
    end if
    if m.duration > 0 then complete()
    if m.next <> invalid then
        playNext()
    else
        m.leaving = true
        ' O arquivo guardado e o canal abrem sem passar pela tela de fontes.
        steps = 2
        if m.top.params.saved <> invalid then steps = 1
        m.top.nav = { pop: steps }
    end if
end sub

' Avançar no meio do episódio guarda o ponto; só conta como visto nos créditos finais ou a partir de 90%.
sub playNext()
    if m.offered = true then complete()
    openEpisode(m.next)
end sub

' Troca de episódio sem sair do player: a tela de fontes escolhe a mesma fonte e reabre aqui.
sub openEpisode(video as object)
    persist()
    m.leaving = true
    params = m.top.params
    if params.saved <> invalid then
        for i = 0 to params.saved.item.files.count() - 1
            if savedId(params.saved.service, params.saved.item.id) + ":" + params.saved.item.files[i].id = video.id then m.top.nav = { pop: 1, to: "PlayerView", params: savedParams(params.saved.service, params.saved.item, i) }
        end for
        return
    end if
    current = { id: video.id, season: video.season, episode: video.episode, title: video.title, thumbnail: toText(video.thumbnail) }
    auto = { group: params.stream.bingeGroup, addon: params.stream.addon, name: params.stream.name }
    m.top.nav = { pop: 2, to: "StreamsView", params: { meta: params.meta, video: current, queue: params.queue, auto: auto, dryRun: params.dryRun = true } }
end sub

sub onClose(unused = invalid as dynamic)
    m.hideTimer.control = "stop"
    m.seekTimer.control = "stop"
    m.holdTimer.control = "stop"
    m.slow.control = "stop"
    if not m.leaving then persist()
    leavePartyPlayer()
    if m.started then report("stop")
    m.leaving = true
    if m.task <> invalid then m.task.control = "stop"
    if m.global.torrentSession <> "" then m.global.torrentSession = ""
    m.global.syncRequest = "push"
    m.video.control = "stop"
    m.video.content = invalid
end sub

' ---- Controles ----
' Duas zonas: a barra de tempo e a fila de botões. m.zone diz onde está o foco.

sub setWaiting(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

function clockText(seconds as integer) as string
    hours = seconds \ 3600
    minutes = ((seconds mod 3600) \ 60).toStr()
    rest = (seconds mod 60).toStr()
    if Len(rest) = 1 then rest = "0" + rest
    if hours = 0 then return minutes + ":" + rest
    if Len(minutes) = 1 then minutes = "0" + minutes
    return hours.toStr() + ":" + minutes + ":" + rest
end function

' Canal vizinho na mesma lista, dando a volta no fim.
sub zap(move as integer)
    params = m.top.params
    total = params.channels.count()
    if total < 2 then return
    m.leaving = true
    m.top.nav = { pop: 1, to: "PlayerView", params: liveParams(params.channels, (params.at + move + total) mod total) }
end sub

sub buildLiveButtons()
    m.actions = [{ id: "play", icon: "pausa", tip: txt("Pausar"), x: 195 }]
    if m.top.params.channels.count() > 1 then
        m.actions.push({ id: "before", icon: "anterior", tip: txt("Canal anterior"), x: 97 })
        m.actions.push({ id: "after", icon: "proximo", tip: txt("Próximo canal"), x: 293 })
    end if
    m.actions.push({ id: "tracks", icon: "legendas", tip: txt("Áudio e legendas"), x: 1641 })
    m.actions.push({ id: "sources", icon: "fontes", tip: txt("Sair e escolher outro canal"), x: 1739 })
end sub

sub buildButtons()
    if m.live then
        buildLiveButtons()
    else
        buildVideoButtons()
    end if
    m.actions.SortBy("x")
    m.button = playIndex()
    for each action in m.actions
        node = m.buttons.createChild("Group")
        node.translation = [action.x, 0]
        glow = node.createChild("Poster")
        glow.uri = "pkg:/images/disco.png"
        glow.width = 84
        glow.height = 84
        icon = node.createChild("Poster")
        icon.uri = "pkg:/images/ic_" + action.icon + ".png"
        icon.width = 42
        icon.height = 42
        icon.translation = [21, 21]
    end for
    paintButtons()
end sub

function leaveTip() as string
    if m.top.params.saved <> invalid then return txt("Voltar aos arquivos")
    return txt("Sair e escolher outra fonte")
end function

sub buildVideoButtons()
    m.actions = [
        { id: "back", icon: "volta10", tip: txt("Voltar 10 segundos"), x: 97 }
        { id: "play", icon: "pausa", tip: txt("Pausar"), x: 195 }
        { id: "ahead", icon: "avanca10", tip: txt("Avançar 10 segundos"), x: 293 }
    ]
    x = 1739
    if m.next <> invalid then
        m.actions.push({ id: "next", icon: "proximo", tip: txt("Próximo episódio"), x: x })
        x = x - 98
    end if
    m.actions.push({ id: "sources", icon: "fontes", tip: leaveTip(), x: x })
    m.actions.push({ id: "tracks", icon: "legendas", tip: txt("Áudio e legendas"), x: x - 98 })
    x = x - 196
    if m.top.params.queue.count() > 1 then
        m.actions.push({ id: "episodes", icon: "episodios", tip: txt("Episódios"), x: x })
        x = x - 98
    end if
    if m.shareable then m.actions.push({ id: "party", icon: "junto", tip: txt("Assistir junto"), x: x })
end sub

sub paintButtons()
    if m.actions = invalid then return
    paused = m.video.state = "paused"
    for i = 0 to m.actions.count() - 1
        action = m.actions[i]
        node = m.buttons.getChild(i)
        focused = m.zone = "buttons" and i = m.button
        if action.id = "play" then
            action.icon = "pausa"
            action.tip = txt("Pausar")
            if paused then
                action.icon = "play"
                action.tip = txt("Continuar")
            end if
            uri = "pkg:/images/ic_" + action.icon + ".png"
            if node.getChild(1).uri <> uri then node.getChild(1).uri = uri
        end if
        node.getChild(0).opacity = 0.17
        node.getChild(1).blendColor = corClara()
        if focused then
            node.getChild(0).opacity = 1
            node.getChild(1).blendColor = corTinta()
            m.tip.text = action.tip
            left = action.x + 42 - 210
            m.tip.horizAlign = "center"
            if left < 97 then
                left = action.x
                m.tip.horizAlign = "left"
            else if left > 1404 then
                left = 1404
                m.tip.horizAlign = "right"
            end if
            m.tip.translation = [left, 1005]
        end if
    end for
    m.tip.visible = m.zone = "buttons"
    if m.shown then
        if m.zone = "buttons" then
            announce(m.tip.text)
        else if m.zone = "bar" then
            announce(txt("Barra de tempo"))
        else if m.zone = "next" then
            announce(txt("Próximo episódio. ") + m.nextTitle.text)
        else
            announce(m.skipText.text)
        end if
    end if
    ' Com o foco na barra, ela engrossa e o marcador cresce e se acende.
    thick = 10
    size = 0.54
    m.knob.blendColor = corClara()
    if m.zone = "bar" then
        thick = 14
        size = 0.8
        m.knob.blendColor = corLuz()
    end if
    m.rail.height = thick
    m.fill.height = thick
    m.knob.scale = [size, size]
    drawSkip()
    drawTime(shownPosition())
end sub

function shownPosition() as integer
    if m.seekTarget >= 0 then return m.seekTarget
    return m.position
end function

sub drawTime(position as integer)
    share = 0.0
    if m.duration > 0 then share = position / m.duration
    if share > 1 then share = 1
    width = 1726 * share
    half = 24 * m.knob.scale[0]
    ' Abaixo disso, os cantos arredondados não cabem.
    m.fill.visible = width >= 10 and m.rail.visible
    m.fill.width = width
    m.knob.translation = [97 + width - half, 852 + m.rail.height / 2 - half]
    m.now.text = clockText(position)
    m.total.text = clockText(m.duration)
    if m.duration > 0 then m.total.text = txt("Termina às ") + clockAt(m.duration - position) + "     " + m.total.text
    ' Durante a escolha, o tempo acompanha o ponto da barra. Perto do fim, o total dá lugar a ele.
    left = 97.0
    seeking = m.seekTarget >= 0
    size = m.now.boundingRect().width
    if seeking then left = 97 + width - size / 2
    if left > 1823 - size then left = 1823 - size
    if left < 97 then left = 97.0
    m.now.translation = [left, 789]
    right = 1823 - m.total.boundingRect().width
    m.total.translation = [right, 789]
    if m.live <> true then m.total.visible = not seeking or left + size + 30 < right
end sub

' Some sozinho após 4 s tocando; pausado ou durante um salto, permanece.
sub showControls()
    if m.live then showProgram()
    if not m.shown then
        m.shown = true
        glide(m.controls, "opacity", m.controls.opacity, 1.0, 0.2)
    end if
    drawTime(shownPosition())
    m.hideTimer.control = "stop"
    m.hideTimer.control = "start"
    drawSkip()
end sub

sub hideControls()
    if not m.shown or m.drawerOpen then return
    if m.video.state = "paused" or m.seekTarget >= 0 or m.holding = true then return
    closeControls()
end sub

sub closeControls()
    m.shown = false
    m.hideTimer.control = "stop"
    glide(m.controls, "opacity", m.controls.opacity, 0.0, 0.25)
    m.zone = "buttons"
    m.button = playIndex()
    drawSkip()
end sub

function playIndex() as integer
    for i = 0 to m.actions.count() - 1
        if m.actions[i].id = "play" then return i
    end for
    return 0
end function

sub togglePlay()
    if not mayControl() then return
    if m.video.state = "paused" then
        m.video.control = "resume"
        publishParty(false, m.video.position)
    else if m.video.state = "playing" then
        m.video.control = "pause"
        publishParty(true, m.video.position)
    end if
end sub

' Leva o ponto escolhido adiante; o vídeo só salta quando o controle para.
sub nudge(seconds as integer)
    m.seekTarget = shownPosition() + seconds
    if m.seekTarget > m.duration - 5 then m.seekTarget = m.duration - 5
    if m.seekTarget < 0 then m.seekTarget = 0
    showControls()
    m.seekTimer.control = "stop"
    m.seekTimer.control = "start"
end sub

sub commitSeek()
    if m.seekTarget < 0 or m.holding = true then return
    m.seekTimer.control = "stop"
    m.position = m.seekTarget
    m.settling = m.seekTarget
    m.settleClock = CreateObject("roTimespan")
    m.video.seek = m.seekTarget
    publishParty(false, m.seekTarget)
    m.seekTarget = -1
    showControls()
end sub

' Cada toque seguido anda mais que o anterior; segurar percorre o vídeo cada vez mais rápido.
sub startHold(seconds as integer)
    if m.duration <= 0 or not mayControl() then return
    if m.seekTarget >= 0 and m.holdStep = seconds then m.taps = m.taps + 1 else m.taps = 1
    m.holding = true
    m.holdStep = seconds
    m.holdCount = 0
    nudge(tapJump(seconds, m.taps, m.duration))
    m.holdTimer.control = "start"
end sub

sub onHold()
    m.holdCount = m.holdCount + 1
    if m.holdCount < 3 then return
    nudge(holdJump(m.holdStep, m.holdCount - 2, m.duration))
end sub

sub stopHold()
    if m.holding <> true then return
    m.holding = false
    m.holdTimer.control = "stop"
    m.seekTimer.control = "stop"
    ' Um toque só salta logo; quem está procurando um ponto tem mais tempo para acertar. OK salta na hora.
    m.seekTimer.duration = 0.6
    if m.taps > 1 or m.holdCount > 2 then m.seekTimer.duration = 1
    m.seekTimer.control = "start"
end sub

sub activate()
    id = m.actions[m.button].id
    if id = "back" then
        startHold(-10)
    else if id = "ahead" then
        startHold(10)
    else if id = "play" then
        togglePlay()
    else if id = "tracks" then
        openDrawer()
    else if id = "party" then
        openParty()
    else if id = "episodes" then
        openEpisodes()
    else if id = "sources" then
        m.top.nav = { pop: 1 }
    else if id = "next" then
        playNext()
    else if id = "before" then
        zap(-1)
    else if id = "after" then
        zap(1)
    end if
end sub

' ---- Áudio e legendas ----

function languageName(code as string) as string
    names = {
        por: "Português", pt: "Português", pob: "Português (Brasil)", "pt-br": "Português (Brasil)", eng: "Inglês", en: "Inglês"
        spa: "Espanhol", es: "Espanhol", "es-419": "Espanhol (América Latina)", jpn: "Japonês", ja: "Japonês", fre: "Francês", fra: "Francês", fr: "Francês"
        ger: "Alemão", deu: "Alemão", de: "Alemão", ita: "Italiano", it: "Italiano", kor: "Coreano", ko: "Coreano"
        chi: "Chinês", zho: "Chinês", zh: "Chinês", rus: "Russo", ru: "Russo", ara: "Árabe", ar: "Árabe", hin: "Hindi", hi: "Hindi"
        tur: "Turco", tr: "Turco", pol: "Polonês", pl: "Polonês", dut: "Holandês", nld: "Holandês", nl: "Holandês"
        swe: "Sueco", sv: "Sueco", nor: "Norueguês", nob: "Norueguês", no: "Norueguês", nb: "Norueguês", dan: "Dinamarquês", da: "Dinamarquês"
        fin: "Finlandês", fi: "Finlandês", gre: "Grego", ell: "Grego", el: "Grego", heb: "Hebraico", he: "Hebraico"
        hun: "Húngaro", hu: "Húngaro", cze: "Tcheco", ces: "Tcheco", cs: "Tcheco", rum: "Romeno", ron: "Romeno", ro: "Romeno"
        ukr: "Ucraniano", uk: "Ucraniano", tha: "Tailandês", th: "Tailandês", vie: "Vietnamita", vi: "Vietnamita", ind: "Indonésio", id: "Indonésio"
        bul: "Búlgaro", bg: "Búlgaro", hrv: "Croata", hr: "Croata", srp: "Sérvio", sr: "Sérvio", slo: "Eslovaco", slk: "Eslovaco", sk: "Eslovaco"
        cat: "Catalão", ca: "Catalão", may: "Malaio", msa: "Malaio", ms: "Malaio", fil: "Filipino", tgl: "Filipino"
    }
    key = LCase(code)
    if names[key] <> invalid then return txt(names[key])
    ' "en-US" vale como "en".
    base = key.Split("-")[0]
    if base <> invalid and names[base] <> invalid then return txt(names[base])
    if key = "" or key = "und" then return txt("Idioma não informado")
    return code
end function

sub openEpisodes()
    m.seasonList = []
    for each video in m.top.params.queue
        known = false
        for each season in m.seasonList
            if season = video.season then known = true
        end for
        if not known then m.seasonList.push(video.season)
    end for
    m.seasonAt = 0
    for i = 0 to m.seasonList.count() - 1
        if m.seasonList[i] = m.top.params.video.season then m.seasonAt = i
    end for
    fillEpisodes()
    m.drawerOpen = true
    m.episodesOpen = true
    m.hideTimer.control = "stop"
    glide(m.episodesDrawer, "translation", [1920, 0], [1056, 0], 0.3)
    drawSkip()
    m.episodeList.setFocus(true)
end sub

sub fillEpisodes()
    season = m.seasonList[m.seasonAt]
    name = txt("Temporada ") + season.toStr()
    if season = 0 then name = txt("Especiais")
    if m.seasonList.count() > 1 then name = "‹   " + name + "   ›"
    ' Com várias temporadas, esquerda troca a temporada e só Voltar fecha.
    m.drawerTip.visible = m.seasonList.count() > 1
    m.seasonName.text = name
    announce(name)
    params = m.top.params
    marks = watchedMarks(params.meta.id)
    today = nowIso()
    root = listRoot()
    focused = 0
    for each video in params.queue
        if video.season = season then
            seen = isWatched(marks, video)
            upcoming = video.released <> "" and video.released > today
            note = ""
            share = 0.0
            if seen then note = txt("Visto")
            if upcoming then note = txt("Estreia em ") + formatDate(video.released)
            if video.id = params.video.id then
                note = txt("Assistindo agora")
                focused = root.getChildCount()
                if m.duration > 0 then share = m.position / m.duration
                seen = false
            end if
            root.appendChild(listNode(video.episode.toStr() + "  " + video.title, "", { badge: note, seen: seen, progress: share, thumb: toText(video.thumbnail), dim: seen or upcoming, data: { video: video, upcoming: upcoming } }))
        end if
    end for
    m.episodeList.content = root
    m.episodeList.jumpToItem = focused
end sub

sub onEpisodePicked()
    data = m.episodeList.content.getChild(m.episodeList.itemSelected).data
    if data.upcoming then
        showDialog(txt("Ainda não estreou"), txt("Este episódio estreia em ") + formatDate(data.video.released) + ".", ["OK"], "onUpcoming")
        return
    end if
    if data.video.id = m.top.params.video.id then
        closeDrawer()
    else
        openEpisode(data.video)
    end if
end sub

sub onUpcoming()
    closeDialog()
    m.episodeList.setFocus(true)
end sub

sub openDrawer()
    m.episodesOpen = false
    m.partyOpen = false
    m.drawerTitle.text = txt("Áudio e legendas")
    root = listRoot()
    captionsOn = LCase(toText(m.video.globalCaptionMode)) = "on"
    current = toText(m.video.currentSubtitleTrack)
    group = listSection(root, txt("Legendas"))
    badge = ""
    if not captionsOn then badge = txt("Atual")
    group.appendChild(listNode(txt("Sem legenda"), "", { badge: badge, data: { action: "off" } }))
    at = 0
    totals = {}
    for each track in asList(m.video.availableSubtitleTracks)
        badge = ""
        if captionsOn and current <> "" and toText(track.TrackName) = current then
            badge = txt("Atual")
            at = group.getChildCount()
        end if
        group.appendChild(listNode(trackTitle(track, "", totals), "", { badge: badge, data: { action: "subtitle", track: toText(track.TrackName) } }))
    end for
    audio = asList(m.video.availableAudioTracks)
    if audio.count() > 1 then
        group = listSection(root, txt("Áudio"))
        playing = toText(m.video.currentAudioTrack)
        totals = {}
        for each track in audio
            badge = ""
            if toText(track.Track) = playing then badge = txt("Atual")
            group.appendChild(listNode(trackTitle(track, toText(track.Name), totals), "", { badge: badge, data: { action: "audio", track: toText(track.Track) } }))
        end for
    end if
    fillGroups(m.tracks, root)
    ' Abre na legenda em uso: um OK distraído não a desliga.
    m.tracks.jumpToItem = at
    m.drawerOpen = true
    m.hideTimer.control = "stop"
    glide(m.drawer, "translation", [1920, 0], [1200, 0], 0.3)
    drawSkip()
    m.tracks.setFocus(true)
end sub

' "Inglês", "Inglês: Comentários do diretor" e, quando nada as distingue, "Inglês 2".
function trackTitle(track as object, name as string, totals as object) as string
    title = languageName(toText(track.Language))
    name = plainText(name).Trim()
    ' "English" ao lado de "Inglês" não acrescenta nada.
    own = "|english|portuguese|português|portugues|spanish|español|castellano|french|français|german|deutsch|italian|italiano|japanese|日本語|korean|한국어|russian|русский|chinese|中文|"
    plain = Instr(1, own, "|" + LCase(name) + "|") > 0
    if name <> "" and not plain and LCase(name) <> LCase(title) and LCase(name) <> LCase(toText(track.Language)) then title = title + ": " + name
    if totals[title] = invalid then totals[title] = 0
    totals[title] = totals[title] + 1
    if totals[title] > 1 then return title + " " + totals[title].toStr()
    return title
end function

sub closeDrawer()
    m.drawerOpen = false
    panel = m.drawer
    if m.episodesOpen = true then panel = m.episodesDrawer
    glide(panel, "translation", panel.translation, [1920, 0], 0.25)
    m.top.setFocus(true)
    showControls()
end sub

sub onTrack()
    data = itemAtIndex(m.tracks, m.tracks.itemSelected).data
    if m.partyOpen = true then
        onPartyChosen(data.action)
        return
    end if
    if data.action = "off" then
        m.video.globalCaptionMode = "Off"
    else if data.action = "subtitle" then
        m.video.subtitleTrack = data.track
        m.video.globalCaptionMode = "On"
    else if data.action = "audio" then
        m.video.audioTrack = data.track
    end if
    closeDrawer()
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then
        stopHold()
        return false
    end if
    if m.leaving then return false
    ' Ao vivo, cima e baixo trocam de canal, mesmo enquanto o atual ainda abre. Com os controles na tela, não:
    ' ali a pessoa espera mover o foco.
    if m.live = true and not m.drawerOpen and not (m.started and m.shown) and (key = "up" or key = "down") then
        if key = "up" then zap(1) else zap(-1)
        return true
    end if
    if not m.started then return key <> "back"
    if m.drawerOpen then
        if m.episodesOpen and m.seasonList.count() > 1 and (key = "left" or key = "right") then
            move = 1
            if key = "left" then move = -1
            total = m.seasonList.count()
            m.seasonAt = (m.seasonAt + move + total) mod total
            fillEpisodes()
            return true
        end if
        if key = "back" or key = "left" then
            closeDrawer()
            return true
        end if
        return false
    end if
    if key = "play" then
        togglePlay()
        showControls()
        return true
    else if key = "options" then
        openDrawer()
        return true
    else if m.live and (key = "fastforward" or key = "rewind" or key = "replay") then
        return true
    else if key = "fastforward" or key = "rewind" then
        m.zone = "bar"
        paintButtons()
        if key = "rewind" then startHold(-30) else startHold(30)
        return true
    else if key = "replay" then
        startHold(-10)
        return true
    end if

    if not m.shown then
        if m.skipShown and (key = "OK" or key = "back") then
            if key = "OK" then
                skipSegment()
            else
                m.skipDismissed = true
                drawSkip()
            end if
            return true
        end if
        if m.upNext.visible and (key = "OK" or key = "back") then
            ' O aviso é um botão: OK avança, voltar dispensa.
            if key = "OK" then playNext() else m.upNext.visible = false
            return true
        end if
        if key = "back" then return false
        m.zone = "buttons"
        if (key = "left" or key = "right") and not m.live then m.zone = "bar"
        m.button = playIndex()
        paintButtons()
        showControls()
        if key = "left" and not m.live then startHold(-10)
        if key = "right" and not m.live then startHold(10)
        if key = "OK" then togglePlay()
        return true
    end if

    showControls()
    if key = "back" then
        if m.seekTarget >= 0 then
            m.seekTimer.control = "stop"
            m.seekTarget = -1
        end if
        closeControls()
    else if key = "up" then
        if m.zone = "bar" then
            if m.skipShown then
                m.zone = "skip"
            else if m.upNext.visible then
                m.zone = "next"
            end if
        else if m.zone = "buttons" and not m.live then
            m.zone = "bar"
        end if
        paintButtons()
    else if key = "down" then
        if m.zone = "skip" or m.zone = "next" then m.zone = "bar" else m.zone = "buttons"
        paintButtons()
    else if key = "left" or key = "right" then
        move = 1
        if key = "left" then move = -1
        if m.zone = "bar" then
            startHold(move * 10)
        else if m.zone = "buttons" and m.button + move >= 0 and m.button + move < m.actions.count() then
            m.button = m.button + move
            paintButtons()
        end if
    else if key = "OK" then
        if m.zone = "skip" then
            skipSegment()
        else if m.zone = "next" then
            playNext()
        else if m.zone = "bar" then
            if m.seekTarget >= 0 then commitSeek() else togglePlay()
        else
            activate()
        end if
    else
        return false
    end if
    return true
end function
