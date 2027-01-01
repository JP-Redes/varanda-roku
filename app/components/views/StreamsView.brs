sub init()
    for each id in ["loader", "title", "episode", "filter", "list", "help", "note"]
        m[id] = m.top.findNode(id)
    end for
    m.groups = []
    m.filterIndex = 0
    m.skipped = 0
    m.failed = 0
    m.missing = []
    m.hidden = 0
    m.torrents = "off"
    m.done = false
    m.list.content = listRoot()
    m.list.observeField("itemSelected", "onSelected")
    m.help.observeField("chosen", "onHelp")
    m.tried = {}
    m.broken = {}
    m.attempts = 0
    m.retryTime = m.top.createChild("Timer")
    m.retryTime.duration = 0.7
    m.retryTime.observeField("fire", "openNext")
    m.pickTime = m.top.createChild("Timer")
    m.pickTime.duration = 3
    m.pickTime.observeField("fire", "pickBest")
    m.choosing = false
end sub

sub onShow(unused = invalid as dynamic)
    ' Antes de abrir qualquer aviso: depois dele, a lista tomaria o foco por baixo.
    if m.help.visible then m.help.setFocus(true) else m.list.setFocus(true)
    if m.task = invalid then
        params = m.top.params
        ' auto {group, addon, name}: troca de episódio pelo player, que escolhe a fonte sozinha.
        m.auto = params.auto
        if m.auto = invalid then m.global.streak = 0
        m.choosing = m.auto = invalid and params.manual <> true and storeRead("autoPick", false) = true
        showLoader(m.loader, params.meta, params.video)
        m.loader.status = txt("Procurando fontes")
        if m.choosing then m.loader.status = txt("Escolhendo a melhor fonte")
        if m.auto <> invalid then m.loader.status = txt("Abrindo o episódio")
        setHeadline(m.title, params.meta.name, 75)
        setBackdrop(backdropOf(params.meta))
        if episodeCode(params.video) <> "" then m.episode.text = episodeCode(params.video) + "     " + params.video.title
        m.episode.font = face("strong", 30, m.episode.text)
        m.loader.late = txt("Ainda procurando. Voltar cancela.")
        findStreams()
        ' Adianta as legendas enquanto a pessoa escolhe a fonte.
        m.subtitleTask = startTask("subtitles", { type: params.meta.type, id: params.video.id }, "onSubtitles")
    else if m.settingUp = true then
        retry()
    else if m.global.sourceFailed <> invalid and m.global.sourceFailed.stream <> invalid then
        failure = m.global.sourceFailed
        m.global.sourceFailed = {}
        if failure.waiting = true then
            m.loader.active = false
            showDialog(txt("Ainda não está pronto"), failure.reason, [txt("Ver as fontes")], "onFailRead")
        else
            onSourceFailed(failure.reason, failure.stream)
        end if
    else
        m.loader.active = false
    end if
    m.settingUp = false
end sub

sub findStreams()
    params = m.top.params
    m.task = CreateObject("roSGNode", "ApiTask")
    m.task.action = "streams"
    m.task.params = { type: params.meta.type, id: params.video.id }
    m.task.observeField("chunk", "onChunk")
    m.task.observeField("result", "onDone")
    m.task.control = "run"
end sub

sub onHelp()
    if m.addonCount = 0 and m.missing.count() = 0 then
        m.settingUp = true
        go("AddonsView")
        return
    end if
    if onlyTorrents() then
        m.settingUp = true
        go("TorrentView")
        return
    end if
    retry()
end sub

function onlyTorrents() as boolean
    return m.hidden > 0
end function

sub retry()
    m.help.visible = false
    m.hidden = 0
    m.skipped = 0
    m.failed = 0
    m.missing = []
    m.done = false
    m.loader.status = txt("Procurando fontes")
    m.list.setFocus(true)
    refreshText()
    findStreams()
end sub

sub onSubtitles(event as object)
    m.subtitles = event.getData().list
end sub

sub onHide(unused = invalid as dynamic)
    ' Voltar do player não deve abrir outra fonte sozinho.
    m.auto = invalid
    m.choosing = false
    m.pickTime.control = "stop"
end sub

sub onClose(unused = invalid as dynamic)
    m.retryTime.control = "stop"
    m.pickTime.control = "stop"
    m.global.sourceFailed = {}
    if m.task = invalid then return
    m.task.unobserveField("chunk")
    m.task.unobserveField("result")
    m.task.control = "stop"
end sub

sub onChunk(event as object)
    chunk = event.getData()
    print "[fontes] "; chunk.addon; " tocaveis="; chunk.streams.count(); " omitidas="; chunk.skipped; " torrents="; chunk.hidden; " falhou="; chunk.failed
    m.skipped = m.skipped + chunk.skipped
    m.hidden = m.hidden + chunk.hidden
    m.torrents = chunk.torrents
    if chunk.failed then
        m.failed = m.failed + 1
        m.missing.push(chunk.addon)
    end if
    if chunk.streams.count() > 0 then
        m.groups.push(chunk)
        if m.filterIndex = 0 then appendStreams(chunk.streams)
        if m.groups.count() = 1 then glide(m.list, "opacity", 0.0, 1.0, 0.35)
    end if
    refreshText()
    ' As outras fontes têm três segundos para chegar depois da primeira que serve.
    if m.choosing and m.pickTime.control <> "start" and bestStream(chunk.streams, wishes()) <> invalid then m.pickTime.control = "start"
    if m.auto = invalid then return
    choice = invalid
    for each stream in chunk.streams
        if stream.bingeGroup <> "" and stream.bingeGroup = m.auto.group then
            choice = stream
            exit for
        end if
        if chunk.addon = m.auto.addon and stream.warning = "" then
            if choice = invalid or (stream.name = m.auto.name and choice.name <> m.auto.name) then choice = stream
        end if
    end for
    if choice <> invalid then
        print "[fontes] mesma fonte do episodio anterior"
        openPlayer(choice)
    end if
end sub

function wishes() as object
    voice = toText(storeRead("autoVoice", ""))
    return { quality: toText(storeRead("autoQuality", "")), voice: voice, last: lastSource(m.top.params.meta.id) }
end function

function allStreams() as object
    list = []
    for each group in m.groups
        list.append(group.streams)
    end for
    return list
end function

sub pickBest()
    if not m.choosing and m.auto = invalid then return
    choice = bestStream(allStreams(), wishes())
    m.choosing = false
    m.pickTime.control = "stop"
    if choice <> invalid and m.top.active then
        print "[fontes] escolha automatica: "; choice.quality; " de "; choice.addon
        openPlayer(choice)
    else
        m.auto = invalid
        refreshText()
    end if
end sub

' A fonte falhou: marca na lista e tenta outra parecida, até três vezes por escolha.
sub onSourceFailed(reason as string, failed as object)
    key = streamKey(failed)
    m.tried[key] = true
    m.broken[key] = true
    root = m.list.content
    for i = 0 to root.getChildCount() - 1
        if streamKey(root.getChild(i).data) = key then root.replaceChild(streamNode(root.getChild(i).data), i)
    end for
    m.following = invalid
    if storeRead("autoSource", true) = true and m.attempts < 3 then
        m.following = nextStream(allStreams(), m.tried, failed)
    end if
    if m.following = invalid then
        m.loader.active = false
        title = txt("Esta fonte não tocou")
        if m.attempts > 0 then title = txt("Nenhuma das ") + (m.attempts + 1).toStr() + txt(" fontes tocou")
        showDialog(title, reason + txt(" Escolha outra na lista."), [txt("Ver as fontes")], "onFailRead")
        return
    end if
    m.attempts = m.attempts + 1
    print "[fontes] tentativa "; m.attempts; " depois de falha"
    m.loader.active = true
    m.loader.status = txt("Essa fonte falhou. Abrindo outra (") + m.attempts.toStr() + txt(" de 3)")
    announce(m.loader.status)
    m.retryTime.control = "start"
end sub

sub onFailRead()
    closeDialog()
    m.list.setFocus(true)
end sub

sub openNext()
    if m.following = invalid or not m.top.active then return
    chosen = m.following
    m.following = invalid
    openPlayer(chosen)
end sub

function streamNode(stream as object) as object
    ' O nome costuma vir com quebras de linha; o título da linha tem só uma.
    title = CreateObject("roRegex", "\s+", "").ReplaceAll(stream.name, " ")
    detail = CreateObject("roRegex", "\s*\n\s*", "").ReplaceAll(stream.detail, "     ")
    if stream.warning <> "" then detail = stream.warning + Chr(10) + detail
    badge = stream.addon
    broken = m.broken[streamKey(stream)] = true
    if broken then badge = txt("Não tocou")
    return listNode(title, detail, { badge: badge, mark: stream.quality, dim: broken or stream.warning <> "", data: stream })
end function

sub appendStreams(streams as object)
    nodes = []
    for each stream in streams
        nodes.push(streamNode(stream))
    end for
    m.list.content.appendChildren(nodes)
end sub

sub onDone(event as object)
    m.done = true
    m.addonCount = event.getData().addons
    m.answered = m.addonCount - m.failed
    if m.groups.count() = 0 then m.missing.append(event.getData().silent)
    if m.choosing or m.auto <> invalid then
        pickBest()
        return
    end if
    refreshText()
end sub

sub refreshText()
    names = txt("Todos os addons")
    if m.filterIndex > 0 then names = m.groups[m.filterIndex - 1].addon
    m.filter.text = ""
    if m.groups.count() > 1 then m.filter.text = "‹   " + names + "   ›"
    notes = []
    if m.skipped > 0 then notes.push(txt("Usenet, YouTube e links externos não tocam na Roku. Fontes omitidas: ") + m.skipped.toStr() + ".")
    ' Só com torrents, o aviso no centro da tela já explica.
    if m.done and m.groups.count() = 0 and onlyTorrents() then
        m.note.text = ""
    else if m.hidden > 0 and m.torrents = "down" then
        notes.push(txt("O servidor de torrents não respondeu. Torrents omitidos: ") + m.hidden.toStr() + ".")
    else if m.hidden > 0 then
        notes.push(txt("Para usar torrents, abra Ajustes e depois Torrents. Torrents omitidos: ") + m.hidden.toStr() + ".")
    end if
    if m.done and m.missing.count() > 0 and m.groups.count() > 0 then notes.push(missingText(m.missing))
    m.note.text = joinText(notes, "  ")
    m.loader.active = (m.groups.count() = 0 and not m.done) or m.auto <> invalid or m.choosing
    if not m.done or m.groups.count() > 0 then return
    if m.missing.count() > 0 and m.answered <= 0 then
        offerHelp(missingText(m.missing) + txt(" Confira a internet da TV."), txt("Tentar de novo"), "erro")
    else if m.addonCount = 0 then
        offerHelp(txt("Nenhum addon instalado oferece fontes para este título."), txt("Abrir addons"))
    else if onlyTorrents() then
        reason = txt("Este título só tem torrents, e a Roku precisa de ajuda para tocá-los.")
        if m.torrents = "down" then reason = txt("Este título só tem torrents, e o servidor não respondeu.")
        offerHelp(reason, txt("Configurar torrents"))
    else if m.missing.count() > 0 then
        offerHelp(txt("Nenhuma fonte encontrada para este título.") + Chr(10) + missingText(m.missing), txt("Tentar de novo"))
    else
        offerHelp(txt("Os addons responderam, mas nenhuma fonte deste título toca na Roku."), txt("Procurar de novo"))
    end if
    if m.top.active then m.help.setFocus(true)
end sub

sub onSelected()
    ' Com outra fonte já a caminho, a lista está coberta pelo carregamento.
    if m.following <> invalid then return
    print "[fontes] escolhida na lista: "; m.list.itemSelected
    m.attempts = 0
    openPlayer(m.list.content.getChild(m.list.itemSelected).data)
end sub

sub openPlayer(stream as object)
    m.auto = invalid
    m.choosing = false
    m.pickTime.control = "stop"
    m.tried[streamKey(stream)] = true
    if m.top.params.dryRun <> true then rememberSource(m.top.params.meta.id, stream)
    params = m.top.params
    go("PlayerView", { meta: params.meta, video: params.video, queue: params.queue, stream: stream, subtitles: m.subtitles, dryRun: params.dryRun = true })
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press or m.groups.count() < 2 then return false
    if key <> "left" and key <> "right" then return false
    move = 1
    if key = "left" then move = -1
    total = m.groups.count() + 1
    m.filterIndex = (m.filterIndex + move + total) mod total
    m.list.content = listRoot()
    for i = 0 to m.groups.count() - 1
        if m.filterIndex = 0 or m.filterIndex = i + 1 then appendStreams(m.groups[i].streams)
    end for
    refreshText()
    return true
end function
