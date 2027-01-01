sub init()
    for each id in ["info", "title", "facts", "about", "cast", "actions", "seasons", "episodes", "wait", "status", "page", "dim", "more", "scores"]
        m[id] = m.top.findNode(id)
    end for
    m.videos = []
    m.season = -1
    m.loaded = false
    m.area = "actions"
    for each list in [m.seasons, m.episodes]
        list.content = listRoot()
    end for
    m.actions.observeField("chosen", "onAction")
    m.seasons.observeField("rowItemFocused", "onSeason")
    m.seasons.observeField("rowItemSelected", "onSeasonChosen")
    m.episodes.observeField("rowItemFocused", "onEpisodeFocused")
    m.episodes.observeField("rowItemSelected", "onEpisode")
    m.more.content = listRoot()
    m.more.rowLabelFont = face("strong", 36)
    m.more.observeField("rowItemSelected", "onMoreChosen")
    m.trailer = ""
    m.clip = ""
    m.score = 0
    m.finished = ""
    m.wait.mode = "pulse"
end sub

sub onShow(unused = invalid as dynamic)
    if m.meta = invalid then
        m.meta = m.top.params.meta
        showMeta()
        load()
    else if m.loaded then
        buildActions()
        if m.season >= 0 then
            path = m.episodes.rowItemFocused
            refreshSeasons()
            showSeason(m.season)
            if path.count() = 2 then m.episodes.jumpToRowItem = path
        end if
    end if
    setArea(m.area)
    if scoreSites(m.meta).count() > 0 then m.scoreTask = startTask("myScore", { meta: m.meta }, "onMyScore")
end sub

sub onMyScore(event as object)
    score = event.getData().score
    if score = m.score then return
    m.score = score
    if m.loaded then buildActions()
end sub

sub load()
    m.loaded = false
    m.failed = 0
    m.status.text = ""
    m.wait.visible = true
    m.wait.mode = "pulse"
    m.task = startTask("detail", { meta: m.meta }, "onDetail")
end sub

sub showMeta()
    showTitle(m.meta, 96)
    showSummary()
    if toText(m.meta.cast) <> "" then m.cast.text = txt("Com ") + m.meta.cast
    setBackdrop(backdropOf(m.meta))
end sub

sub showSummary()
    m.facts.rating = toText(m.meta.rating)
    m.facts.text = metaLine(m.meta)
    setAbout(toText(m.meta.description))
end sub

sub setAbout(text as string)
    if m.about.text = text then return
    m.about.font = face("text", 30, text)
    m.about.text = text
    glide(m.about, "opacity", 0.0, 1.0, 0.3)
end sub

sub onDetail(event as object)
    result = event.getData()
    m.meta = result.meta
    m.videos = result.videos
    m.trailer = toText(result.trailer)
    m.clip = toText(result.clip)
    if result.full = true and result.ok then askMore(result)
    if m.loaded then
        ' Tradução que chegou depois: troca os textos sem mexer no foco.
        showMeta()
        buildActions()
        if m.season >= 0 then
            path = m.episodes.rowItemFocused
            refreshSeasons()
            showSeason(m.season)
            if path.count() = 2 then m.episodes.jumpToRowItem = path
        end if
        if m.area = "episodes" then onEpisodeFocused()
        return
    end if
    m.loaded = true
    m.wait.mode = ""
    m.wait.visible = false
    print "[detalhe] ok="; result.ok; " episodios="; m.videos.count()
    showMeta()
    if not result.ok then
        m.failed = result.failed
        if m.failed > 0 then
            tell(m.status, txt("Não consegui carregar os detalhes. ") + failText(m.failed))
        else
            tell(m.status, txt("Nenhum addon instalado traz os detalhes deste título."))
        end if
    end if
    buildActions()
    if m.videos.count() > 0 and m.meta.type <> "movie" then
        buildSeasons()
        glide(m.episodes, "opacity", 0.0, 1.0, 0.4)
        glide(m.episodes, "translation", [163, 648], [85, 648], 0.4)
    end if
    if m.top.active then setArea("actions")
end sub

' Retoma o episódio em andamento; senão, o primeiro ainda não visto após o último visto.
function nextVideo() as object
    progress = findProgress(m.meta.id)
    if progress <> invalid then
        ' O progresso da conta não traz o nome do episódio.
        for each video in m.videos
            if video.id = progress.video.id then return video
        end for
        return progress.video
    end if
    if m.videos.count() = 0 or m.meta.type = "movie" then return { id: m.meta.id, season: 0, episode: 0, title: m.meta.name }
    marks = watchedMarks(m.meta.id)
    last = -1
    first = invalid
    for i = 0 to m.videos.count() - 1
        if first = invalid and m.videos[i].season > 0 then first = m.videos[i]
        if isWatched(marks, m.videos[i]) then last = i
    end for
    if last >= 0 and last + 1 < m.videos.count() then return m.videos[last + 1]
    if first = invalid then first = m.videos[0]
    return first
end function

function rowOf(list as object) as object
    row = CreateObject("roSGNode", "ContentNode")
    list.appendChild(row)
    return row
end function

sub buildActions()
    m.target = nextVideo()
    progress = findProgress(m.meta.id)
    label = txt("Assistir")
    if progress <> invalid then label = txt("Continuar")
    if episodeCode(m.target) <> "" then label = label + " " + episodeCode(m.target)
    list = [{ action: "play", label: label, icon: "play", main: true }]
    if storeRead("autoPick", false) = true then list.push({ action: "sources", label: txt("Ver as fontes"), icon: "fontes" })
    ' Faltar só os créditos não é estar pela metade. O que nem estreou não tem como ter sido visto.
    if m.loaded and m.finished <> m.target.id and (toText(m.target.released) = "" or toText(m.target.released) <= nowIso()) then
        label = txt("Marcar como visto")
        if episodeCode(m.target) <> "" then label = label + " " + episodeCode(m.target)
        list.push({ action: "finish", label: label, icon: "visto" })
    end if
    if inLibrary(m.meta.id) then
        list.push({ action: "library", label: txt("Tirar da biblioteca"), icon: "salvo" })
    else
        list.push({ action: "library", label: txt("Salvar na biblioteca"), icon: "biblioteca" })
    end if
    if scoreSites(m.meta).count() > 0 then
        label = txt("Dar nota")
        if m.score > 0 then label = txt("Sua nota: ") + m.score.toStr()
        list.push({ action: "score", label: label, icon: "estrela" })
    end if
    if m.trailer <> "" or m.clip <> "" then list.push({ action: "trailer", label: txt("Trailer"), icon: "filmes" })
    if airedVideos().count() > 1 then list.push({ action: "random", label: txt("Episódio aleatório"), icon: "aleatorio" })
    if appKeys("trakt") <> invalid and hasPrefix(m.meta.id, "tt") then list.push({ action: "comments", label: txt("Comentários"), icon: "comentarios" })
    if progress <> invalid then
        list.push({ action: "forget", label: txt("Esquecer progresso"), icon: "tirar" })
    else if findUpNext(m.meta.id) <> invalid then
        list.push({ action: "dropNext", label: txt("Tirar de Continuar assistindo"), icon: "tirar" })
    end if
    if m.failed > 0 then list.push({ action: "retry", label: txt("Tentar de novo"), icon: "repetir" })
    m.actions.items = list
end sub

' Os que já estrearam, sem os especiais.
function airedVideos() as object
    list = []
    if m.meta.type = "movie" then return list
    for each video in m.videos
        if video.season > 0 and (video.released = "" or video.released <= nowIso()) then list.push(video)
    end for
    return list
end function

sub buildSeasons()
    root = seasonRow()
    row = root.getChild(0)
    focused = 0
    for i = 0 to row.getChildCount() - 1
        if row.getChild(i).data.season = toInt(m.target.season) then focused = i
    end for
    m.seasons.content = root
    m.seasons.visible = true
    m.seasons.jumpToRowItem = [0, focused]
    showSeason(row.getChild(focused).data.season)
    items = m.episodes.content.getChild(0)
    for i = 0 to items.getChildCount() - 1
        if items.getChild(i).data.id = m.target.id then m.episodes.jumpToRowItem = [0, i]
    end for
end sub

' Cada temporada; a que tem o episódio em andamento (ou o último visto) diz qual é, e as vistas até o fim levam um visto.
function seasonRow() as object
    root = listRoot()
    row = rowOf(root)
    marks = watchedMarks(m.meta.id)
    going = findProgress(m.meta.id)
    spot = lastSeen(m.videos, marks, going)
    numbers = []
    for each video in m.videos
        if numbers.count() = 0 or numbers.peek() <> video.season then
            known = false
            for each number in numbers
                if number = video.season then known = true
            end for
            if not known then numbers.push(video.season)
        end if
    end for
    ' Os especiais ficam por último.
    if numbers.count() > 1 and numbers[0] = 0 then numbers.push(numbers.shift())
    for each number in numbers
        name = txt("Especiais")
        if number > 0 then name = txt("Temporada ") + number.toStr()
        note = ""
        thumb = ""
        if spot <> invalid and spot.season = number then
            if going <> invalid then note = txt("Vendo: ") else note = txt("Último visto: ")
            note = note + "E" + spot.episode.toStr()
        else if seasonDone(m.videos, marks, number, nowIso()) then
            thumb = "pkg:/images/ic_visto.png"
        end if
        node = pill(name, "", { season: number })
        wide = node.FHDItemWidth
        if thumb <> "" then wide = wide + 51
        if note <> "" then wide = wide + textWidth(note, 27) + 12
        node.update({ thumb: thumb, FHDItemWidth: wide })
        node.addFields({ note: note })
        row.appendChild(node)
    end for
    return root
end function

' Na volta do player: as marcas mudam sem tirar a pessoa da temporada em que estava.
sub refreshSeasons()
    root = seasonRow()
    old = m.seasons.content.getChild(0)
    row = root.getChild(0)
    same = old <> invalid and old.getChildCount() = row.getChildCount()
    for i = 0 to row.getChildCount() - 1
        if same then same = old.getChild(i).note = row.getChild(i).note and old.getChild(i).thumb = row.getChild(i).thumb and old.getChild(i).title = row.getChild(i).title
        if row.getChild(i).data.season = m.season then at = i
    end for
    if same or at = invalid then return
    ' A lista nova avisa primeiro o foco no começo dela; onSeason espera chegar na temporada certa.
    m.waiting = m.season
    m.seasons.content = root
    m.seasons.jumpToRowItem = [0, at]
end sub

function textWidth(text as string, size as integer) as float
    label = CreateObject("roSGNode", "Label")
    label.font = face("strong", size)
    label.text = text
    return label.boundingRect().width
end function

sub showSeason(season as integer)
    m.season = season
    root = listRoot()
    row = rowOf(root)
    marks = watchedMarks(m.meta.id)
    today = nowIso()
    going = findProgress(m.meta.id)
    for each video in m.videos
        if video.season = season then
            upcoming = video.released <> "" and video.released > today
            seen = isWatched(marks, video)
            badge = ""
            share = 0.0
            if going <> invalid and going.video.id = video.id and going.duration > 0 then share = going.position / going.duration
            if upcoming then badge = txt("Estreia ") + formatDate(video.released)
            veil = pref("spoilers") = true and not seen
            about = video.overview
            if veil then about = ""
            name = episodeTitle(video, seen)
            node = listNode(video.episode.toStr() + "  " + name, about, { badge: badge, seen: seen, progress: share, thumb: video.thumbnail, dim: seen or upcoming, data: video })
            node.addFields({ veil: veil, name: name })
            row.appendChild(node)
        end if
    end for
    m.episodes.content = root
    m.episodes.visible = true
end sub

sub setArea(area as string)
    if area = "more" and m.area <> "more" then
        ' A página sobe e o elenco e os títulos relacionados tomam a tela.
        slideTo(54 - m.more.translation[1], 0.62)
    else if area <> "more" and m.page.translation[1] <> 0 then
        slideTo(0, 0.0)
    end if
    m.area = area
    if area = "more" then
        m.more.setFocus(true)
    else if area = "episodes" then
        m.episodes.setFocus(true)
        onEpisodeFocused()
    else
        if area = "seasons" then m.seasons.setFocus(true) else m.actions.setFocus(true)
        showSummary()
    end if
end sub

sub slideTo(y as integer, shade as float)
    glide(m.page, "translation", m.page.translation, [0, y], 0.35)
    glide(m.dim, "opacity", m.dim.opacity, shade, 0.35)
end sub

' ---- Elenco, coleção e parecidos ----

sub askMore(result as object)
    if m.moreTask <> invalid then return
    if m.videos.count() > 0 and m.meta.type <> "movie" then m.more.translation = [85, 1086]
    root = m.more.content
    m.cast.visible = result.people.count() = 0
    if toText(storeRead("mdblist", "")) <> "" then m.scoreTask = startTask("ratings", { type: m.meta.type, id: m.meta.id }, "onScores")
    if result.people.count() > 0 then
        row = rowOf(root)
        row.title = txt("Elenco")
        for each person in result.people
            node = CreateObject("roSGNode", "ContentNode")
            node.title = person.name
            node.hdPosterUrl = person.photo
            node.addFields({ data: { person: person.name, photo: person.photo }, progress: 0.0, caption: person.name, left: person.role })
            row.appendChild(node)
        end for
    end if
    if root.getChildCount() > 0 then revealMore()
    m.moreTask = CreateObject("roSGNode", "ApiTask")
    m.moreTask.action = "more"
    m.moreTask.params = { meta: m.meta, group: result.group, groupName: result.groupName }
    m.moreTask.observeField("row", "onMoreRow")
    m.moreTask.control = "run"
end sub

' As notas ocupam a linha do elenco, que já tem a própria fileira ou perde a vez.
sub onScores(event as object)
    text = event.getData().text
    if text = "" then return
    m.cast.visible = false
    m.scores.text = text
    glide(m.scores, "opacity", 0.0, 1.0, 0.3)
end sub

sub onMoreRow(event as object)
    m.more.content.appendChild(event.getData())
    revealMore()
end sub

sub revealMore()
    if m.more.visible then return
    m.more.visible = true
    glide(m.more, "opacity", 0.0, 1.0, 0.4)
end sub

sub onMoreChosen()
    path = m.more.rowItemSelected
    data = m.more.content.getChild(path[0]).getChild(path[1]).data
    if data.person <> invalid then
        go("PersonView", data)
    else
        go("DetailView", { meta: data })
    end if
end sub

sub onClose(unused = invalid as dynamic)
    if m.moreTask <> invalid then
        m.moreTask.unobserveField("row")
        m.moreTask.control = "stop"
    end if
end sub

sub onSeason()
    path = m.seasons.rowItemFocused
    if path.count() < 2 or m.seasons.content.getChildCount() = 0 then return
    item = m.seasons.content.getChild(0).getChild(path[1])
    if item = invalid then return
    if m.waiting <> invalid then
        if item.data.season = m.waiting then m.waiting = invalid
        return
    end if
    if item.data.season = m.season then return
    showSeason(item.data.season)
    glide(m.episodes, "opacity", 0.0, 1.0, 0.3)
end sub

sub onSeasonChosen()
    setArea("episodes")
end sub

function focusedEpisode() as dynamic
    path = m.episodes.rowItemFocused
    if path.count() < 2 or m.episodes.content.getChildCount() = 0 then return invalid
    return m.episodes.content.getChild(0).getChild(path[1])
end function

' Com o foco nos episódios, o texto do topo passa a descrever o episódio.
sub onEpisodeFocused()
    if m.area <> "episodes" then return
    item = focusedEpisode()
    if item = invalid then return
    line = episodeCode(item.data) + "     " + item.name
    m.facts.rating = ""
    m.facts.text = line
    if item.detail <> "" then setAbout(item.detail) else setAbout(toText(m.meta.description))
end sub

sub onAction()
    action = m.actions.chosen
    if action = "play" then
        playAired(m.target)
    else if action = "sources" then
        playAired(m.target, true)
    else if action = "library" then
        toggleLibrary(m.meta)
        m.global.syncRequest = "push"
        buildActions()
    else if action = "forget" then
        showDialog(txt("Esquecer o progresso?"), "“" + m.meta.name + txt("” sai de Continuar assistindo e recomeça do início."), [txt("Cancelar"), txt("Esquecer")], "onForget")
    else if action = "finish" then
        name = m.meta.name
        if episodeCode(m.target) <> "" then name = name + " " + episodeCode(m.target)
        showDialog(txt("Marcar como visto?"), "“" + name + txt("” entra no histórico como se você tivesse visto até o fim."), [txt("Cancelar"), txt("Marcar")], "onFinish")
    else if action = "trailer" then
        if m.clip <> "" or serverAccounts().count() > 0 then
            go("TrailerView", { id: m.trailer, clip: m.clip, meta: m.meta })
        else
            showDialog(txt("Assistir ao trailer?"), txt("Ele abre no app YouTube. Para voltar, abra o Varanda de novo."), [txt("Cancelar"), txt("Abrir o YouTube")], "onTrailer")
        end if
    else if action = "random" then
        list = airedVideos()
        play(list[Rnd(list.count()) - 1])
    else if action = "score" then
        go("ScoreView", { meta: m.meta, score: m.score })
    else if action = "comments" then
        go("CommentsView", { meta: m.meta })
    else if action = "dropNext" then
        hideUpNext(m.meta.id)
        buildActions()
        m.actions.at = 0
    else if action = "retry" then
        load()
    end if
end sub

sub onTrailer()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    m.actions.setFocus(true)
    if confirmed then m.trailerTask = startTask("trailer", { id: m.trailer }, "onTrailerOpened")
end sub

sub onTrailerOpened(event as object)
    if not event.getData().ok then showDialog(txt("O trailer não abriu"), txt("O app YouTube não está instalado nesta Roku. Instale-o pela loja e tente de novo."))
end sub

sub onForget()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    m.actions.setFocus(true)
    if not confirmed then return
    gone = findProgress(m.meta.id)
    dropProgress(m.meta.id)
    if gone <> invalid then
        enqueue("p:" + gone.meta.id, { kind: "progressDel", key: progressKey(gone.meta.id, gone.video) })
        m.global.syncRequest = "push"
    end if
    repaint()
end sub

sub onFinish()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    m.actions.setFocus(true)
    if not confirmed then return
    video = m.target
    following = invalid
    for i = 0 to m.videos.count() - 2
        if m.videos[i].id = video.id then following = m.videos[i + 1]
    end for
    if following <> invalid and toText(following.released) > nowIso() then following = invalid
    duration = 0
    progress = findProgress(m.meta.id)
    if progress <> invalid and progress.video.id = video.id then duration = toInt(progress.duration)
    ' O Trakt e o Simkl guardam a pausa: sem retirá-la, o título voltaria a aparecer pela metade.
    notice = watchingNotice("done", m.meta, video, 1, 1)
    if notice <> invalid then
        notice.paused = true
        m.global.watching = notice
    end if
    finishTitle(m.meta, video, following, duration, duration)
    m.finished = video.id
    repaint()
end sub

sub repaint()
    buildActions()
    if m.season >= 0 then
        refreshSeasons()
        showSeason(m.season)
    end if
    m.actions.at = 0
end sub

sub onEpisode()
    playAired(m.episodes.content.getChild(0).getChild(m.episodes.rowItemSelected[1]).data)
end sub

' Depois do último episódio visto, o seguinte pode não ter estreado: avisa antes de procurar.
sub playAired(video as object, manual = false as boolean)
    if toText(video.released) <> "" and toText(video.released) > nowIso() then
        m.upcoming = video
        m.upcomingManual = manual
        showDialog(txt("Ainda não estreou"), txt("Este episódio estreia em ") + formatDate(video.released) + ".", [txt("Voltar"), txt("Procurar fontes assim mesmo")], "onUpcoming")
    else
        play(video, manual)
    end if
end sub

sub onUpcoming()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    if m.area = "actions" then m.actions.setFocus(true) else m.episodes.setFocus(true)
    if confirmed then play(m.upcoming, m.upcomingManual)
end sub

sub play(video as object, manual = false as boolean)
    queue = []
    for each entry in m.videos
        queue.push({ id: entry.id, season: entry.season, episode: entry.episode, title: entry.title, released: entry.released, thumbnail: entry.thumbnail })
    end for
    current = { id: video.id, season: toInt(video.season), episode: toInt(video.episode), title: toText(video.title), thumbnail: toText(video.thumbnail) }
    go("StreamsView", { meta: m.meta, video: current, queue: queue, manual: manual })
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "back" and m.area = "more" then
        setArea("actions")
        return true
    end if
    order = ["actions"]
    if m.seasons.visible then order.append(["seasons", "episodes"])
    if m.more.visible then order.push("more")
    move = 0
    if key = "down" then move = 1
    if key = "up" then move = -1
    if move = 0 then return false
    at = -1
    for i = 0 to order.count() - 1
        if order[i] = m.area then at = i + move
    end for
    if at < 0 or at >= order.count() then return false
    setArea(order[at])
    return true
end function
