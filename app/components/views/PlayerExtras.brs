' Partes do player ligadas às preferências (source/prefs.brs): faixas de áudio e legenda, legenda desenhada pelo app,
' classificação no começo, "Você ainda está assistindo?" e sugestões no fim.

sub startExtras()
    m.cues = []
    m.cueIndex = 0
    m.delay = 0.0
    m.ownTrack = ""
    m.autoSkipped = {}
    m.after.content = listRoot()
    m.after.observeField("itemSelected", "onAfterChosen")
    m.adviceTime = m.top.createChild("Timer")
    m.adviceTime.duration = 8
    m.adviceTime.observeField("fire", "hideAdvice")
    m.video.observeField("availableAudioTracks", "chooseTracks")
    m.video.observeField("availableSubtitleTracks", "chooseTracks")
end sub

' O vídeo avisa a posição 4 vezes por segundo só quando alguém precisa disso.
sub tuneClock()
    pace = 1.0
    if m.party <> invalid then pace = 0.5
    if m.ownTrack <> "" then pace = 0.25
    m.video.notificationInterval = pace
end sub

' ---- Áudio e legenda preferidos ----

' As faixas chegam aos poucos no começo; depois que a pessoa escolhe uma, o app não mexe mais.
sub chooseTracks()
    if m.started <> true or m.handpicked = true or m.leaving then return
    audio = asList(m.video.availableAudioTracks)
    voice = playingTrack(audio)
    if m.voicePicked <> true and audio.count() > 1 then
        wanted = chooseAudio(audio, pref("audio1"), pref("audio2"), langKey(appLanguage()))
        if wanted <> invalid then
            m.voicePicked = true
            if voice = invalid or toText(wanted.Track) <> toText(voice.Track) then
                print "[player] audio preferido: "; wanted.Language
                m.video.audioTrack = wanted.Track
                voice = wanted
            end if
        end if
    end if
    spoken = ""
    if voice <> invalid then spoken = toText(voice.Language)
    choice = chooseCaption(captionTracks(), pref("sub1"), pref("sub2"), pref("forced") = true, spoken)
    if choice.off = true then
        if m.captionPicked <> "off" then showCaption("")
        m.captionPicked = "off"
    else if choice.track <> invalid and m.captionPicked <> toText(choice.track.TrackName) then
        m.captionPicked = toText(choice.track.TrackName)
        print "[player] legenda preferida: "; choice.track.Language
        showCaption(m.captionPicked)
    else if choice.track = invalid and m.captionPicked = invalid then
        ' Sem preferência, a TV já pode ter ligado uma legenda: ela segue o estilo escolhido.
        m.captionPicked = ""
        if captionsOn() then showCaption(toText(m.video.currentSubtitleTrack))
    end if
end sub

function playingTrack(audio as object) as dynamic
    for each track in audio
        if toText(track.Track) = toText(m.video.currentAudioTrack) then return track
    end for
    if audio.count() > 0 then return audio[0]
    return invalid
end function

' As da Roku e, se ela ainda não listou as que o app mandou, também estas.
function captionTracks() as object
    list = []
    known = {}
    for each track in asList(m.video.availableSubtitleTracks)
        list.push(track)
        known[toText(track.TrackName)] = true
    end for
    for each track in asList(m.sentTracks)
        if known[track.TrackName] = invalid then list.push(track)
    end for
    return list
end function

function captionsOn() as boolean
    return m.ownTrack <> "" or LCase(toText(m.video.globalCaptionMode)) = "on"
end function

function currentCaption() as string
    if m.ownTrack <> "" then return m.ownTrack
    return toText(m.video.currentSubtitleTrack)
end function

' Legenda de um addon: tem endereço próprio, e o app pode desenhá-la. As de dentro do vídeo, só a Roku desenha.
function isOutside(track as string) as boolean
    return hasPrefix(track, "http://") or hasPrefix(track, "https://")
end function

sub showCaption(track as string)
    m.ownTrack = ""
    m.cues = []
    drawCaption(-1)
    if track = "" then
        m.video.globalCaptionMode = "Off"
    else if isOutside(track) and (ownCaptionStyle() or m.delay <> 0) then
        m.ownTrack = track
        m.video.globalCaptionMode = "Off"
        m.cueTask = startTask("cues", { url: track }, "onCues")
    else
        if ownCaptionStyle() and m.video.hasField("captionStyle") then m.video.captionStyle = rokuCaptionStyle()
        m.video.subtitleTrack = track
        m.video.globalCaptionMode = "On"
    end if
    tuneClock()
end sub

sub onCues(event as object)
    if m.leaving or m.ownTrack = "" then return
    m.cues = event.getData().cues
    m.cueIndex = 0
    print "[player] falas da legenda="; m.cues.count()
    if m.cues.count() > 0 then
        styleCaption()
        return
    end if
    ' O app não conseguiu ler o arquivo: a Roku tenta, com o estilo dela.
    track = m.ownTrack
    m.ownTrack = ""
    m.delay = 0.0
    m.video.subtitleTrack = track
    m.video.globalCaptionMode = "On"
    tuneClock()
end sub

' O contorno é o mesmo texto em preto, deslocado para os quatro lados.
sub styleCaption()
    m.look = captionStyle()
    m.caption.removeChildrenIndex(m.caption.getChildCount(), 0)
    m.captionBack = m.caption.createChild("Poster")
    m.captionBack.uri = "pkg:/images/cartao.9.png"
    m.captionBack.blendColor = "0x000000FF"
    m.captionLabels = []
    if m.captionRuler = invalid then m.captionRuler = CreateObject("roSGNode", "Label")
    shifts = []
    if m.look.edge = "contorno" then shifts = [[-3, -3], [3, -3], [-3, 3], [3, 3]]
    if m.look.edge = "sombra" then shifts = [[4, 4]]
    shifts.push([0, 0])
    for i = 0 to shifts.count() - 1
        label = m.caption.createChild("Label")
        label.width = 1560
        label.wrap = true
        label.horizAlign = "center"
        label.color = "0x000000FF"
        if i = shifts.count() - 1 then label.color = m.look.color
        m.captionLabels.push({ node: label, shift: shifts[i] })
    end for
    m.captionText = ""
end sub

sub drawCaption(position as float)
    text = ""
    if position >= 0 and m.cues.count() > 0 then
        at = position - m.delay
        m.cueIndex = cueAt(m.cues, at, m.cueIndex)
        if m.cueIndex < m.cues.count() and m.cues[m.cueIndex].a <= at then text = m.cues[m.cueIndex].t
    end if
    if text = toText(m.captionText) then return
    m.captionText = text
    m.caption.visible = text <> ""
    placeCaption()
end sub

' Com os controles na tela, a legenda sobe para não ficar atrás deles.
sub placeCaption()
    text = toText(m.captionText)
    if text = "" or m.look = invalid then return
    font = face("strong", m.look.size, text)
    ' A largura do texto, para o fundo: o rótulo que quebra linhas diz sempre a dele inteira.
    m.captionRuler.font = font
    wide = 0
    for each line in text.Split(Chr(10))
        m.captionRuler.text = line
        if m.captionRuler.boundingRect().width > wide then wide = m.captionRuler.boundingRect().width
    end for
    if wide > 1560 then wide = 1560
    for each entry in m.captionLabels
        entry.node.font = font
        entry.node.text = text
    end for
    tall = m.captionLabels.peek().node.boundingRect().height
    ground = m.look.floor
    if m.shown and ground > 765 then ground = 765
    top = 75
    if ground > 0 then top = ground - tall
    for each entry in m.captionLabels
        entry.node.translation = [180 + entry.shift[0], top + entry.shift[1]]
    end for
    m.captionBack.visible = m.look.back > 0
    m.captionBack.opacity = m.look.back
    m.captionBack.width = wide + 48
    m.captionBack.height = tall + 18
    m.captionBack.translation = [960 - m.captionBack.width / 2, top - 9]
end sub

' Itens do painel de legendas que mudam a que está na tela.
sub addCaptionTools(root as object)
    if not captionsOn() then return
    group = listSection(root, txt("Ajustar a legenda"))
    if isOutside(currentCaption()) then
        group.appendChild(listNode(txt("Mostrar antes"), "", { badge: delayText(m.delay), data: { action: "delay", step: -0.5 } }))
        group.appendChild(listNode(txt("Mostrar depois"), "", { badge: delayText(m.delay), data: { action: "delay", step: 0.5 } }))
        group.appendChild(listNode(txt("Altura na tela"), "", { badge: choiceName({ key: "capHeight", choices: captionHeights() }), data: { action: "look", key: "capHeight" } }))
    end if
    group.appendChild(listNode(txt("Tamanho"), "", { badge: choiceName({ key: "capSize", choices: captionSizes() }), data: { action: "look", key: "capSize" } }))
end sub

' Devolve true quando o painel continua aberto, para a pessoa ver o resultado e repetir.
function onCaptionTool(data as object) as boolean
    if data.action <> "delay" and data.action <> "look" then return false
    m.handpicked = true
    track = currentCaption()
    if data.action = "delay" then
        m.delay = m.delay + data.step
        if Abs(m.delay) < 0.05 then m.delay = 0.0
        announce(delayText(m.delay))
    else
        choices = captionSizes()
        if data.key = "capHeight" then choices = captionHeights()
        at = 0
        for i = 0 to choices.count() - 1
            if choices[i][0] = toText(pref(data.key)) then at = i
        end for
        chosen = choices[(at + 1) mod choices.count()]
        setPref(data.key, chosen[0])
        announce(chosen[1])
    end if
    if m.ownTrack <> "" and m.cues.count() > 0 and (ownCaptionStyle() or m.delay <> 0) then
        styleCaption()
        drawCaption(m.video.position)
    else
        showCaption(track)
    end if
    focused = m.tracks.itemFocused
    openDrawer(false)
    m.tracks.jumpToItem = focused
    return true
end function

' ---- Canal que caiu ----

' Devolve true quando vai tentar de novo. Só vale para um canal que já estava tocando.
function reconnect() as boolean
    if m.live <> true or not m.started or m.leaving or pref("liveRetry") <> true then return false
    pause = retryWait(toInt(m.retries))
    if pause = 0 then return false
    m.retries = toInt(m.retries) + 1
    print "[player] reconexao "; m.retries
    m.switching = true
    m.slow.control = "stop"
    m.video.control = "stop"
    setWaiting(true)
    partyNote(txt("O canal caiu. Tentando de novo, ") + m.retries.toStr() + txt(" de 5"))
    if m.retryTime = invalid then
        m.retryTime = m.top.createChild("Timer")
        m.retryTime.observeField("fire", "onRetry")
    end if
    m.retryTime.duration = pause
    m.retryTime.control = "start"
    return true
end function

sub onRetry()
    if m.leaving then return
    ' Um canal volta sempre no ao vivo.
    m.position = 0
    m.task = startTask("prepare", m.request, "onPrepared")
end sub

' Meio minuto tocando sem parar: a conta das tentativas recomeça.
sub settleLive()
    if m.live <> true or toInt(m.retries) = 0 then return
    if m.calmTime = invalid then
        m.calmTime = m.top.createChild("Timer")
        m.calmTime.duration = 30
        m.calmTime.observeField("fire", "onCalm")
    end if
    m.calmTime.control = "stop"
    m.calmTime.control = "start"
end sub

sub onCalm()
    if m.video.state = "playing" then m.retries = 0
end sub

' ---- Classificação e avisos ----

sub askAdvice()
    if pref("advice") <> true or m.live or m.top.params.saved <> invalid then return
    m.adviceTask = startTask("advice", { id: m.top.params.meta.id, age: toText(m.top.params.meta.age) }, "onAdvice")
end sub

sub onAdvice(event as object)
    m.adviceData = event.getData()
    if m.started then showAdvice()
end sub

sub showAdvice()
    if m.adviceData = invalid or m.leaving then return
    data = m.adviceData
    m.adviceData = invalid
    if data.age = "" and data.reasons = "" then return
    m.adviceAge.text = data.age
    m.adviceWhy.text = data.reasons
    left = 0
    if data.age <> "" then left = m.adviceAge.boundingRect().width + 24
    m.adviceWhy.translation = [24 + left, 0]
    m.adviceBack.width = 48 + left + m.adviceWhy.boundingRect().width
    if data.reasons = "" then m.adviceBack.width = 24 + left
    glide(m.advice, "opacity", 0.0, 1.0, 0.4)
    announce(joinText([data.age, data.reasons], ". "))
    m.adviceTime.control = "start"
end sub

sub hideAdvice()
    glide(m.advice, "opacity", m.advice.opacity, 0.0, 0.4)
end sub

' ---- Pular sozinho ----

function skipsAlone(kind as string) as boolean
    if m.autoSkipped[kind] = true or inParty() then return false
    keys = { intro: "skipIntro", recap: "skipRecap", outro: "skipCredits" }
    return keys[kind] <> invalid and pref(keys[kind]) = true
end function

sub skipAlone()
    kind = m.segment.kind
    m.autoSkipped[kind] = true
    notes = { intro: txt("Abertura pulada"), recap: txt("Resumo pulado"), outro: txt("Créditos pulados") }
    skipSegment()
    partyNote(notes[kind])
end sub

' Nos créditos finais, conta 5 segundos no próprio aviso do próximo episódio.
sub countNext()
    if pref("skipCredits") <> true or inParty() or not m.upNext.visible or not inFinalCredits() then
        m.nextClock = invalid
        return
    end if
    if m.nextClock = invalid then m.nextClock = CreateObject("roTimespan")
    left = 5 - m.nextClock.TotalSeconds()
    if left <= 0 then
        m.nextClock = invalid
        m.upNext.visible = false
        autoNext()
    else
        m.nextName.text = txt("Próximo episódio em ") + left.toStr()
    end if
end sub

' ---- Você ainda está assistindo? ----

' O próximo episódio abre sem ninguém ter tocado no controle.
sub autoNext()
    m.global.streak = m.global.streak + 1
    limit = toInt(pref("still"))
    if limit = 0 or m.global.streak < limit or inParty() then
        playNext()
        return
    end if
    m.asking = true
    if m.video.state = "playing" then m.video.control = "pause"
    showDialog(txt("Você ainda está assistindo?"), m.nextTitle.text, [txt("Continuar assistindo"), txt("Sair")], "onStill")
    m.top.getScene().dialog.observeField("wasClosed", "onStillClosed")
end sub

sub onStill()
    stay = m.top.getScene().dialog.buttonSelected = 0
    m.asking = false
    closeDialog()
    m.global.streak = 0
    if stay then playNext() else leavePlayer()
end sub

' Voltar fecha a pergunta sem responder: vale como sair.
sub onStillClosed()
    if m.asking <> true then return
    m.asking = false
    m.global.streak = 0
    leavePlayer()
end sub

sub leavePlayer()
    if m.leaving then return
    persist()
    m.leaving = true
    ' O arquivo guardado e o canal abrem sem passar pela tela de fontes.
    steps = 2
    if m.top.params.saved <> invalid then steps = 1
    m.top.nav = { pop: steps }
end sub

' ---- Sugestões no fim ----

' Pedidas perto do fim, para já estarem prontas quando o vídeo acabar.
sub askAfter()
    if m.afterTask <> invalid or m.next <> invalid or m.live or m.top.params.saved <> invalid or pref("after") <> true then return
    if m.duration < 600 or m.duration - m.position > 180 then return
    m.afterTask = CreateObject("roSGNode", "ApiTask")
    m.afterTask.action = "similar"
    m.afterTask.params = { meta: m.top.params.meta }
    m.afterTask.observeField("row", "onAfterRow")
    m.afterTask.control = "run"
end sub

' Uma grade só: primeiro a coleção do título, depois os parecidos.
sub onAfterRow(event as object)
    row = event.getData()
    for each item in row.getChildren(-1, 0)
        if m.after.content.getChildCount() < 12 then m.after.content.appendChild(item)
    end for
end sub

sub offerAfter()
    if m.after.content.getChildCount() = 0 then
        leavePlayer()
        return
    end if
    m.afterOpen = true
    if m.shown then closeControls()
    m.afterBox.visible = true
    glide(m.afterBox, "opacity", 0.0, 1.0, 0.5)
    announce(m.afterTitle.text)
    m.after.setFocus(true)
end sub

sub onAfterChosen()
    if m.leaving then return
    chosen = m.after.content.getChild(m.after.itemSelected).data
    m.leaving = true
    ' A página do título que acabou fica por baixo.
    m.top.nav = { pop: 2, to: "DetailView", params: { meta: chosen } }
end sub
