sub init()
    for each id in ["wait", "info", "title", "facts", "about", "rows", "help", "notice", "noticeText", "noticeTime", "settle", "patience", "retryTip", "noticeBack", "clip", "clipWait"]
        m[id] = m.top.findNode(id)
    end for
    m.rows.rowLabelFont = face("strong", 36)
    ' A seção aberta: home, movie ou series.
    m.place = "home"
    useMenu(m.place)
    m.signature = ""
    m.continueJson = ""
    m.loadingMore = false
    m.rows.observeField("rowItemFocused", "onFocused")
    m.rows.observeField("rowItemSelected", "onSelected")
    m.settle.observeField("fire", "onSettle")
    m.help.observeField("chosen", "onHelp")
    m.noticeTime.observeField("fire", "hideNotice")
    m.failed = 0
    m.missing = []
    m.shown = 0
    m.noticed = false
    m.patience.observeField("fire", "onPatience")
    m.clipWait.observeField("fire", "askClip")
    m.clip.observeField("state", "onClipState")
    m.accent = m.global.accent
    m.focusId = ""
    m.waiting = false
    m.settling = false
    m.asked = {}
    m.texts = {}
    m.portuguese = storeRead("ptTexts", true)
end sub

sub onShow(unused = invalid as dynamic)
    if m.top.params.section <> invalid then
        ' Filmes ou Séries escolhido no menu de outra tela.
        if m.top.params.section <> m.place then changePlace(m.top.params.section)
        m.top.params = {}
    end if
    if storeRead("ptTexts", true) <> m.portuguese then
        m.portuguese = storeRead("ptTexts", true)
        m.texts = {}
        m.asked = {}
        m.signature = ""
    end if
    signature = homeSignature()
    if m.accent <> m.global.accent then
        m.accent = m.global.accent
        m.signature = ""
    end if
    if signature <> m.signature then
        m.signature = signature
        reload()
    else if m.failed > 0 and m.shown = 0 then
        reload(true)
    else
        refreshContinue()
    end if
    m.menu.callFunc("refresh")
    settleFocus()
    showNotice()
    waitClip()
    askOutside()
    askNext()
end sub

sub onHide(unused = invalid as dynamic)
    hideNotice()
    stopClip()
end sub

function hasContent() as boolean
    return m.rows.content.getChildCount() > 0 or m.help.visible
end function

sub settleFocus()
    if m.rows.content.getChildCount() > 0 then
        m.rows.setFocus(true)
    else if m.help.visible then
        m.help.setFocus(true)
    else
        m.menu.setFocus(true)
    end if
end sub

sub onSynced(unused = invalid as dynamic)
    if homeSignature() <> m.signature then
        m.signature = homeSignature()
        reload()
    else
        mergeContinue()
    end if
    if m.top.active then askNext()
    m.menu.callFunc("refresh")
    if m.top.active and not m.menu.hasFocus() then settleFocus()
end sub

sub reload(fresh = false as boolean)
    if m.task <> invalid then
        m.task.unobserveField("row")
        m.task.unobserveField("result")
        m.task.control = "stop"
    end if
    m.rows.content = CreateObject("roSGNode", "ContentNode")
    m.continueJson = ""
    m.focusId = ""
    m.info.opacity = 0
    m.failed = 0
    m.missing = []
    m.retryTip.visible = false
    m.help.visible = false
    hideNotice()
    refreshContinue()
    showWait(m.rows.content.getChildCount() = 0)
    m.task = CreateObject("roSGNode", "ApiTask")
    m.task.action = "home"
    m.task.params = { fresh: fresh, section: m.place }
    m.task.observeField("row", "onRow")
    m.task.observeField("result", "onLoaded")
    m.task.control = "run"
end sub

sub changePlace(id as string)
    m.place = id
    m.menu.current = id
    m.noticed = false
    m.signature = ""
end sub

sub openSection(id as string)
    if id <> m.place then
        changePlace(id)
        onShow()
    else
        settleFocus()
    end if
end sub

sub showWait(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

sub onRow(event as object)
    m.rows.content.appendChild(event.getData())
    if event.getData().hasField("shape") then sizeRows()
    if m.wait.visible then showWait(false)
    if not m.top.ready then m.top.ready = true
    if m.rows.content.getChildCount() = 1 then takeFocus()
end sub

sub onLoaded(event as object)
    result = event.getData()
    print "[home] addons="; result.addons; " catalogos="; result.catalogs; " linhas="; result.shown; " falhas="; result.failed
    showWait(false)
    m.failed = result.failed
    m.shown = result.shown
    m.missing = result.missing
    ' Sem nenhum catálogo, conta também quem não entregou nem o manifesto.
    if m.shown = 0 then m.failed = m.missing.count()
    m.retryTip.visible = m.failed > 0
    if not m.top.ready then m.top.ready = true
    if m.rows.content.getChildCount() > 0 then
        showNotice()
        return
    end if
    if m.failed > 0 then
        text = missingText(m.missing)
        if result.answered <= 0 then text = text + txt(" Confira a internet da TV.")
        offerHelp(text, txt("Tentar de novo"), "erro")
    else if result.addons = 0 then
        offerHelp(txt("Nenhum addon instalado. Os catálogos daqui vêm deles."), txt("Abrir addons"))
    else
        offerHelp(txt("Os addons instalados não têm catálogos para mostrar aqui."), txt("Abrir addons"))
    end if
    takeFocus()
end sub

' O conteúdo chegou: ele toma o foco de quem esperava no menu, mas não de quem já escolhia outra seção.
sub takeFocus()
    if m.top.active and (not m.menu.hasFocus() or m.menu.pointed = m.place) then settleFocus()
end sub

sub onHelp()
    if m.failed = 0 then
        go("AddonsView")
    else
        retry()
    end if
end sub

sub retry()
    m.noticed = false
    reload(true)
    settleFocus()
end sub

' Parte dos catálogos não veio: avisa uma vez por abertura, sem tomar o foco.
sub showNotice()
    if m.failed = 0 or m.noticed or not m.top.active or m.help.visible then return
    m.noticed = true
    m.noticeText.width = 0
    m.noticeText.text = missingText(m.missing) + txt(" Aperte * para tentar de novo.")
    ' O cartão acompanha o texto, no centro.
    wide = m.noticeText.boundingRect().width + 60
    if wide > 1500 then wide = 1500
    m.noticeText.width = wide
    m.noticeBack.width = wide
    m.notice.translation = [(1920 - wide) / 2, 132]
    announce(m.noticeText.text)
    glide(m.notice, "opacity", 0.0, 1.0, 0.3)
    m.noticeTime.control = "start"
end sub

sub hideNotice()
    m.noticeTime.control = "stop"
    if m.notice.opacity > 0 then glide(m.notice, "opacity", m.notice.opacity, 0.0, 0.3)
end sub

' keep: a mudança veio da conta; quem está em outra fileira continua nela.
sub refreshContinue(keep = false as boolean)
    entries = []
    if m.place = "home" then entries = continueList()
    json = FormatJson(entries)
    if json = m.continueJson then return
    m.continueJson = json
    content = m.rows.content
    first = content.getChild(0)
    had = first <> invalid and first.id = "continue"
    place = m.rows.rowItemFocused
    if place = invalid or place.count() < 2 then place = [0, 0]
    if had then place = [place[0] - 1, place[1]]
    ' place: a fileira em foco, sem contar Continuar assistindo; -1 é ela mesma.
    keep = keep and (place[0] > 0 or (place[0] = 0 and (had or place[1] > 0)))
    if had then content.removeChild(first)
    if entries.count() = 0 then
        sizeRows()
        if keep then m.rows.jumpToRowItem = place
        return
    end if
    row = CreateObject("roSGNode", "ContentNode")
    row.id = "continue"
    row.title = txt("Continuar assistindo")
    metas = []
    for each entry in entries
        node = metaNode(entry.meta)
        prefix = ""
        if episodeCode(entry.video) <> "" then prefix = episodeCode(entry.video) + "  "
        node.addFields({ prefix: prefix, caption: prefix + infoOf(entry.meta).name })
        metas.push(entry.meta)
        if entry.duration > 0 then
            node.progress = entry.position / entry.duration
            node.addFields({ left: txt("Restam ") + formatClock(entry.duration - entry.position) })
        end if
        if entry.up = true then node.addFields({ left: txt("Próximo episódio") })
        if entry.duration <= 0 and entry.share <> invalid then node.progress = entry.share
        if node.progress > 0 and node.progress < 0.02 then node.progress = 0.02
        row.appendChild(node)
    end for
    content.insertChild(row, 0)
    sizeRows()
    m.rowTask = startTask("translate", { list: metas }, "onTexts")
    if keep then m.rows.jumpToRowItem = [place[0] + 1, place[1]] else m.rows.jumpToRowItem = [0, 0]
end sub

' Cada fileira tem o formato dos seus cartões; o último tamanho vale para as seguintes.
sub sizeRows()
    sizes = []
    for i = 0 to m.rows.content.getChildCount() - 1
        row = m.rows.content.getChild(i)
        shape = "poster"
        if row.hasField("shape") then shape = row.shape
        if shape = "landscape" then
            sizes.push([544, 328])
        else if shape = "square" then
            sizes.push([408, 420])
        else
            sizes.push([296, 420])
        end if
    end for
    sizes.push([296, 420])
    m.rows.rowItemSize = sizes
end sub

sub onFocused()
    path = m.rows.rowItemFocused
    if path.count() < 2 then return
    row = m.rows.content.getChild(path[0])
    if row = invalid then return
    item = row.getChild(path[1])
    if item = invalid then return
    if row.hasField("catalog") and row.catalog.paged and path[1] >= row.getChildCount() - 8 then loadMore(row)
    ' A Roku repete este aviso a cada fileira que chega. Só reage se o título mudou de fato.
    if item.data.id = m.focusId then return
    stopClip()
    m.focusId = item.data.id
    if item.data.more = true then
        ' O cartão do fim da fileira não é um título.
        m.waiting = false
        m.pendingShow = false
        m.settling = false
        m.settle.control = "stop"
        m.patience.control = "stop"
        glide(m.info, "opacity", m.info.opacity, 0.0, 0.12)
        announce(item.title)
        return
    end if
    m.item = item
    m.waiting = false
    m.pendingShow = false
    m.patience.control = "stop"
    if m.info.opacity > 0 then glide(m.info, "opacity", m.info.opacity, 0.0, 0.12)
    m.settling = true
    m.settle.control = "stop"
    m.settle.control = "start"
end sub

' Cada título aparece uma única vez, já com o texto em português e o logo prontos.
sub onSettle()
    m.settling = false
    if m.texts[m.focusId] <> invalid or m.asked[m.focusId] = true then
        present()
        return
    end if
    list = [m.item.data]
    ' Adianta os três vizinhos seguintes da fileira.
    node = m.item
    for i = 1 to 3
        if node <> invalid then node = neighbor(node)
        if node <> invalid and node.data.more <> true and m.texts[node.data.id] = invalid and m.asked[node.data.id] <> true then list.push(node.data)
    end for
    for each entry in list
        m.asked[entry.id] = true
    end for
    m.waiting = true
    m.patience.control = "start"
    m.textTask = startTask("translate", { list: list }, "onTexts")
end sub

function neighbor(node as object) as dynamic
    row = node.getParent()
    if row = invalid then return invalid
    path = m.rows.rowItemFocused
    for i = path[1] to path[1] + 4
        item = row.getChild(i)
        if item <> invalid and item.isSameNode(node) then return row.getChild(i + 1)
    end for
    return invalid
end function

sub onPatience()
    if m.waiting then present() else reveal()
end sub

sub present()
    m.waiting = false
    m.patience.control = "stop"
    meta = infoOf(m.item.data)
    m.pendingShow = true
    m.facts.rating = toText(meta.rating)
    m.facts.text = metaLine(meta)
    m.about.text = toText(meta.description)
    m.about.font = face("text", 30, m.about.text)
    setBackdrop(backdropOf(meta))
    showTitle(meta, 96)
    if m.title.visible or m.titleArt.visible then reveal() else m.patience.control = "start"
end sub

sub onTitleReady()
    reveal()
end sub

sub reveal()
    if not m.pendingShow = true then return
    m.pendingShow = false
    print "[home] mostra "; m.focusId
    m.patience.control = "stop"
    if not m.title.visible and not m.titleArt.visible then m.title.visible = true
    glide(m.info, "opacity", m.info.opacity, 1.0, 0.3)
    waitClip()
end sub

' O próximo episódio das séries: procura de novo quando a lista de vistos muda ou a cada seis horas.
sub askNext()
    if m.place <> "home" then return
    mark = ownSlot() + FormatJson(storeRead("watched", {}))
    if m.nextMark = mark and m.nextClock.TotalSeconds() < 21600 then return
    m.nextMark = mark
    m.nextClock = CreateObject("roTimespan")
    m.nextTask = startTask("nextUp", {}, "onNext")
end sub

sub onNext(event as object)
    result = event.getData()
    print "[proximos] series="; result.list.count()
    m.global.upNext = result
    mergeContinue()
end sub

' O que a pessoa deixou pela metade em outro aparelho, a cada dez minutos no máximo.
sub askOutside()
    site = pref("continueFrom")
    mark = site + ownSlot()
    if site = "" and m.global.outside <> invalid then
        m.global.outside = invalid
        refreshContinue(true)
    end if
    if site = "" or (m.outsideMark = mark and m.outsideClock.TotalSeconds() < 600) then return
    m.outsideMark = mark
    m.outsideClock = CreateObject("roTimespan")
    m.outsideTask = startTask("outsideProgress", {}, "onOutside")
end sub

sub onOutside(event as object)
    result = event.getData()
    print "[fora] ok="; result.ok; " titulos="; result.list.count()
    if not result.ok then return
    m.global.outside = result
    mergeContinue()
end sub

' A fileira muda com a tela aberta. Se ela for a primeira a chegar, toma o foco como qualquer outra.
sub mergeContinue()
    empty = m.rows.content.getChildCount() = 0
    refreshContinue(true)
    if not empty or m.rows.content.getChildCount() = 0 then return
    showWait(false)
    m.help.visible = false
    if not m.top.ready then m.top.ready = true
    takeFocus()
end sub

' ---- Trailer do título em foco ----

sub waitClip()
    if pref("posterTrailer") = "" or not m.top.active or m.item = invalid then return
    m.clipWait.control = "stop"
    m.clipWait.control = "start"
end sub

sub askClip()
    meta = m.item.data
    if not m.rows.isInFocusChain() or (meta.type <> "movie" and meta.type <> "series") then return
    m.clipId = meta.id
    m.clipTask = startTask("titleTrailer", { meta: meta }, "onClip")
end sub

sub onClip(event as object)
    found = event.getData()
    if found.url = "" or found.id <> m.focusId or not m.top.active or not m.rows.isInFocusChain() then return
    m.clip.setHttpAgent(CreateObject("roHttpAgent"))
    m.clip.content = playable(found, invalid)
    m.clip.mute = pref("posterTrailer") <> "som"
    m.clip.control = "play"
end sub

' O vídeo só cobre a imagem quando já tem o que mostrar.
sub onClipState()
    m.clip.visible = m.clip.state = "playing"
end sub

sub stopClip()
    m.clipWait.control = "stop"
    if m.clipTask <> invalid then m.clipTask.unobserveField("result")
    m.clipTask = invalid
    if m.clip.state = "playing" or m.clip.state = "buffering" then m.clip.control = "stop"
    m.clip.visible = false
end sub

' Dados do addon com os textos em português, se já chegaram.
function infoOf(meta as object) as object
    texts = m.texts[meta.id]
    if texts = invalid then return meta
    out = {}
    out.append(meta)
    for each field in ["name", "description", "genres", "logo", "background"]
        if toText(texts[field]) <> "" then out[field] = texts[field]
    end for
    return out
end function

sub onTexts(event as object)
    found = event.getData().texts
    if m.texts.count() > 400 then m.texts = {}
    m.texts.append(found)
    row = m.rows.content.getChild(0)
    if row <> invalid and row.id = "continue" then
        for i = 0 to row.getChildCount() - 1
            node = row.getChild(i)
            if found[node.data.id] <> invalid then node.caption = node.prefix + infoOf(node.data).name
        end for
    end if
    if m.waiting then
        if m.texts[m.focusId] <> invalid or event.getRoSGNode().isSameNode(m.textTask) then present()
    else if found[m.focusId] <> invalid and not m.settling then
        ' Tradução atrasada: completa os textos sem apagar nem redesenhar o destaque.
        meta = infoOf(m.item.data)
        m.facts.rating = toText(meta.rating)
        m.facts.text = metaLine(meta)
        m.about.font = face("text", 30, toText(meta.description))
        m.about.text = toText(meta.description)
    end if
end sub

sub loadMore(row as object)
    if m.loadingMore then return
    ' Depois de uma falha, espera um pouco antes de pedir de novo sozinho. OK no cartão pede na hora.
    if m.moreFailed <> invalid and m.moreFailed.TotalSeconds() < 20 then return
    m.moreFailed = invalid
    m.loadingMore = true
    m.moreRow = row
    dropMoreCard(row)
    ' Conta o que o addon mandou, não o que aparece: títulos repetidos ficam de fora da fileira.
    skip = row.getChildCount()
    if toInt(row.catalog.sent) > skip then skip = row.catalog.sent
    m.moreSkip = skip
    row.appendChild(moreCard(txt("Carregando…")))
    m.moreTask = startTask("catalog", { catalog: row.catalog, skip: skip }, "onMore")
end sub

' O cartão no fim da fileira diz se ainda vêm títulos ou se faltou resposta.
function moreCard(text as string) as object
    node = CreateObject("roSGNode", "ContentNode")
    node.title = text
    node.addFields({ data: { id: "more:" + text, more: true }, progress: 0.0 })
    return node
end function

sub dropMoreCard(row as object)
    last = row.getChildCount() - 1
    if last >= 0 and row.getChild(last).data.more = true then row.removeChildIndex(last)
end sub

sub onMore(event as object)
    m.loadingMore = false
    if not event.getData().ok then
        m.moreFailed = CreateObject("roTimespan")
        m.moreRow.replaceChild(moreCard(txt("Não veio resposta. OK tenta de novo.")), m.moreRow.getChildCount() - 1)
        onFocused()
        return
    end if
    dropMoreCard(m.moreRow)
    known = {}
    for i = 0 to m.moreRow.getChildCount() - 1
        known[m.moreRow.getChild(i).data.id] = true
    end for
    added = []
    for each item in event.getData().items
        if known[item.id] = invalid then added.push(metaNode(item))
    end for
    catalog = m.moreRow.catalog
    catalog.sent = m.moreSkip + toInt(event.getData().count)
    if added.count() > 0 then
        catalog.blank = 0
        m.moreRow.appendChildren(added)
    else
        ' Página vazia é o fim. Página só de repetidos pode não ser, mas há addons que mandam sempre a mesma.
        catalog.blank = toInt(catalog.blank) + 1
        if toInt(event.getData().count) = 0 or catalog.blank >= 3 then catalog.paged = false
    end if
    m.moreRow.catalog = catalog
    ' Quem esperava no cartão agora está sobre um título.
    onFocused()
end sub

sub onSelected()
    path = m.rows.rowItemSelected
    item = m.rows.content.getChild(path[0]).getChild(path[1])
    if item.data.more = true then
        m.moreFailed = invalid
        loadMore(m.rows.content.getChild(path[0]))
        return
    end if
    if item.data.folder <> invalid then
        go("FolderView", { folder: item.data.folder })
        return
    end if
    if hasPrefix(item.data.id, "cloud:") then
        go("CloudView", { item: item.data.id })
        return
    end if
    go("DetailView", { meta: infoOf(item.data) })
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "options" and m.failed > 0 then
        retry()
        return true
    end if
    if m.menu.hasFocus() and key <> "up" and not hasContent() then return false
    if menuKey(key) then return true
    if key = "back" and m.place <> "home" then
        openSection("home")
        return true
    end if
    return false
end function
