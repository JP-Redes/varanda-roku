sub init()
    m.global.addFields({ manifests: {}, blur: { uri: "", file: "", keep: "" } })
    m.global.addField("syncRequest", "string", true)
    m.global.addFields({ syncBusy: false, syncHold: false })
    ' Quantos episódios seguidos abriram sozinhos.
    m.global.addFields({ streak: 0, liveOpen: false, accent: toText(pref("accent")) })
    m.global.observeField("accent", "paintDialogs")
    ' { slot, list }: o que ficou pela metade em outros aparelhos (tasks/outside.brs).
    m.global.addField("outside", "assocarray", false)
    ' O mesmo formato, com o próximo episódio das séries vistas (tasks/nextup.brs).
    m.global.addField("upNext", "assocarray", false)
    m.global.observeField("syncRequest", "onSyncRequest")
    m.global.observeField("syncHold", "onSyncHold")
    m.global.addField("torrentSession", "string", false)
    ' { reason, stream } da última fonte que falhou; a tela de fontes lê e tenta outra.
    m.global.addField("sourceFailed", "assocarray", false)
    m.global.observeField("torrentSession", "onTorrentSession")
    m.global.addField("playReport", "assocarray", true)
    m.global.observeField("playReport", "onPlayReport")
    m.global.addField("historyRequest", "boolean", true)
    m.global.observeField("historyRequest", "onHistoryRequest")
    ' O que o player está tocando, para o Trakt e o Simkl (watchingNotice, em source/services.brs).
    m.notices = []
    m.global.addField("watching", "assocarray", true)
    m.global.observeField("watching", "onWatching")
    m.global.addField("partyTask", "node", false)
    m.global.addField("partyOrder", "integer", false)
    m.global.addField("languageChanged", "boolean", true)
    m.global.observeField("languageChanged", "onLanguage")
    m.torrent = ""
    m.torrentTimer = m.top.createChild("Timer")
    m.torrentTimer.duration = 45
    m.torrentTimer.repeat = true
    m.torrentTimer.observeField("fire", "onTorrentTick")
    m.stage = m.top.findNode("stage")
    m.stack = []
    m.leaving = invalid
    m.serial = 0
    paintDialogs()
    startIntro()
    m.swap = m.top.findNode("swap")
    m.swap.observeField("state", "onSwapState")
    m.queued = ""
    openView("HomeView", {})
    ' O início já carrega por trás; a sincronização espera a escolha do perfil.
    if signedIn() then
        if knownProfile() then m.global.syncRequest = "sync" else openView("ProfilesView", { startup: true })
    end if
    m.updateTask = CreateObject("roSGNode", "ApiTask")
    m.updateTask.action = "update"
    m.updateTask.params = { force: false }
    m.updateTask.observeField("result", "onUpdateChecked")
    m.updateTask.control = "run"
    onHistoryRequest()
    m.remindTime = m.top.createChild("Timer")
    m.remindTime.duration = 30
    m.remindTime.repeat = true
    m.remindTime.observeField("fire", "onHalfMinute")
    m.remindTime.control = "start"
    startAutopilot()
end sub

' Entrar direto no último perfil: só se a pessoa pediu e ele não tem PIN.
function knownProfile() as boolean
    profile = currentProfile()
    return pref("rememberProfile") = true and profile <> invalid and profile.locked <> true
end function

' ---- Modo ambiente ----

sub checkAmbient()
    minutes = toInt(pref("ambient"))
    if minutes = 0 or m.introEnded <> true or m.top.dialog <> invalid or m.leaving <> invalid then return
    if CreateObject("roDeviceInfo").TimeSinceLastKeypress() < minutes * 60 then return
    ' Só sobre telas de escolher: um vídeo, um código à espera ou uma configuração não podem sumir.
    if Instr(1, " HomeView DetailView LibraryView ExploreView FolderView PersonView SearchView ", " " + m.stack.peek().subtype() + " ") = 0 then return
    list = []
    rows = m.stack[0].findNode("rows").content
    for i = 0 to rows.getChildCount() - 1
        for j = 0 to rows.getChild(i).getChildCount() - 1
            meta = rows.getChild(i).getChild(j).data
            if j < 8 and toText(meta.background) <> "" and toText(meta.name) <> "" then list.push({ name: meta.name, background: meta.background })
        end for
    end for
    if list.count() > 0 then openView("AmbientView", { list: shuffled(list) })
end sub

function shuffled(list as object) as object
    for i = list.count() - 1 to 1 step -1
        other = Rnd(i + 1) - 1
        kept = list[i]
        list[i] = list[other]
        list[other] = kept
    end for
    return list
end function

' ---- Lembretes de programas ----

sub onHalfMinute()
    checkAmbient()
    checkReminders()
end sub

sub checkReminders()
    list = asList(storeRead("reminders", []))
    ' Um diálogo aberto ou a abertura do app têm a vez; o lembrete espera.
    if list.count() = 0 or m.top.dialog <> invalid or m.introEnded <> true then return
    turn = nextReminder(list, nowSeconds())
    if turn.left.count() <> list.count() then storeWrite("reminders", turn.left)
    if turn.due = invalid then return
    m.due = turn.due
    m.focusBefore = focusedNode()
    dialog = CreateObject("roSGNode", "StandardMessageDialog")
    dialog.title = m.due.title
    dialog.message = [txt("Começa às ") + clockOf(m.due.start) + txt(", em ") + m.due.channel.name + "."]
    dialog.buttons = [txt("Assistir"), txt("Agora não")]
    dialog.observeField("buttonSelected", "onReminder")
    dialog.observeField("wasClosed", "onReminderClosed")
    m.top.dialog = dialog
end sub

function focusedNode() as object
    node = m.top
    while node.focusedChild <> invalid and not node.focusedChild.isSameNode(node)
        node = node.focusedChild
    end while
    return node
end function

sub onReminder()
    m.openDue = m.top.dialog.buttonSelected = 0
    m.top.dialog.close = true
end sub

sub onReminderClosed()
    if m.openDue = true then
        m.openDue = false
        navigate({ pop: 9, to: "PlayerView", params: liveParams([m.due.channel], 0) })
    else if m.focusBefore <> invalid then
        m.focusBefore.setFocus(true)
    end if
end sub

' Avisos ao servidor da pessoa, um de cada vez e na ordem: um "parou" não pode chegar antes do último ponto.
sub onPlayReport()
    if m.reports = invalid then m.reports = []
    m.reports.push(m.global.playReport)
    if m.reportTask = invalid then sendReport()
end sub

sub sendReport()
    m.reportTask = invalid
    if m.reports.count() = 0 then return
    m.reportTask = CreateObject("roSGNode", "ApiTask")
    m.reportTask.action = "serverReport"
    m.reportTask.params = m.reports.shift()
    m.reportTask.observeField("state", "onReported")
    m.reportTask.control = "run"
end sub

sub onReported(event as object)
    if event.getData() = "stop" then sendReport()
end sub

' O player pode já ter fechado quando o aviso sai. Do mesmo vídeo, só o último interessa.
sub onWatching()
    notice = m.global.watching
    kept = []
    for each other in m.notices
        if other.video.id <> notice.video.id then kept.push(other)
    end for
    kept.push(notice)
    m.notices = kept
    onHistoryRequest()
end sub

' Um envio por vez: dois ao mesmo tempo renovariam a mesma chave e um derrubaria o outro.
sub onHistoryRequest()
    if m.notices.count() + historyQueue("simkl").count() + historyQueue("trakt").count() = 0 then return
    m.historyAgain = m.historyTask <> invalid
    if m.historyAgain then return
    m.historyTask = CreateObject("roSGNode", "ApiTask")
    m.historyTask.action = "historyPush"
    m.historyTask.params = { notices: m.notices }
    m.notices = []
    m.historyTask.observeField("result", "onHistoryPushed")
    m.historyTask.control = "run"
end sub

sub onHistoryPushed()
    m.historyTask = invalid
    if m.historyAgain then onHistoryRequest()
end sub

sub onUpdateChecked(event as object)
    m.update = event.getData()
    print "[atualizacao] ok="; m.update.ok; " nova="; m.update.newer
    offerUpdate()
end sub

' O aviso aparece uma vez por abertura, só com o início na tela e nada em andamento.
sub offerUpdate()
    if m.update = invalid or not m.update.newer or m.updateOffered = true then return
    if m.introEnded <> true or m.stack.count() <> 1 or m.leaving <> invalid then return
    put = storeRead("update", {})
    if toText(put.version) = m.update.version and toInt(put.until) > nowSeconds() then return
    m.updateOffered = true
    openView("UpdateView", { update: m.update })
end sub

' Uma sincronização por vez; pedidos durante a execução viram mais uma rodada.
sub onSyncRequest()
    request = m.global.syncRequest
    if request = "" or not signedIn() then return
    if m.syncTask <> invalid or m.global.syncHold then
        if m.queued <> "sync" then m.queued = request
        return
    end if
    m.queued = ""
    m.syncKind = request
    m.global.syncBusy = true
    m.syncTask = CreateObject("roSGNode", "ApiTask")
    m.syncTask.action = request
    m.syncTask.observeField("result", "onSynced")
    m.syncTask.control = "run"
end sub

sub onSynced(event as object)
    result = event.getData()
    m.syncTask = invalid
    m.global.syncBusy = false
    print "[conta] "; m.syncKind; " ok="; result.ok
    if m.syncKind = "sync" then
        name = m.stack.peek().subtype()
        if name = "HomeView" or name = "ProfilesView" or name = "LibraryView" or name = "AccountView" then m.stack.peek().callFunc("onSynced", result.ok)
    end if
    if m.queued <> "" then m.global.syncRequest = m.queued
end sub

sub onSyncHold()
    if not m.global.syncHold and m.queued <> "" and m.syncTask = invalid then m.global.syncRequest = m.queued
end sub

' ---- Torrent aberto no servidor ----
' O servidor apaga o vídeo quando a TV some; o aviso periódico o mantém durante uma pausa longa.

sub onTorrentSession()
    if m.torrent <> "" then m.torrentClose = keepTorrent(m.torrent, "DELETE")
    m.torrent = m.global.torrentSession
    m.torrentTimer.control = "stop"
    if m.torrent <> "" then m.torrentTimer.control = "start"
end sub

sub onTorrentTick()
    m.torrentTouch = keepTorrent(m.torrent, "GET")
end sub

function keepTorrent(id as string, method as string) as object
    task = CreateObject("roSGNode", "ApiTask")
    task.action = "torrentKeep"
    task.params = { id: id, method: method }
    task.control = "run"
    return task
end function

' Cores dos diálogos e teclados padrão da Roku.
sub paintDialogs()
    palette = CreateObject("roSGNode", "RSGPalette")
    palette.colors = {
        DialogBackgroundColor: "0x1A1D24FF", DialogItemColor: corClara(), DialogTextColor: corClara(), DialogFocusColor: corFoco()
        DialogFocusItemColor: corTinta(), DialogSecondaryTextColor: corSuave(), DialogSecondaryItemColor: "0xFFFFFF40"
        DialogInputFieldColor: "0xFFFFFF2E", DialogKeyboardColor: "0xFFFFFF1F", DialogFootprintColor: "0xFFFFFF4D"
    }
    m.top.palette = palette
end sub

sub startIntro()
    m.intro = m.top.findNode("intro")
    m.introPlayed = false
    m.homeReady = false
    m.top.findNode("introMin").observeField("fire", "onIntroPlayed")
    m.top.findNode("introMax").observeField("fire", "endIntro")
    m.top.findNode("introOut").observeField("state", "onIntroGone")
    m.top.findNode("bloom").observeField("state", "onBloomed")
    m.top.findNode("bloom").control = "start"
    m.top.findNode("introMin").control = "start"
    m.top.findNode("introMax").control = "start"
end sub

' Com o nome escrito, a logo segue girando até o play e voltando enquanto o app carrega.
sub onBloomed()
    if m.top.findNode("bloom").state <> "stopped" or m.introEnded = true then return
    m.top.findNode("beat").control = "start"
end sub

sub onIntroPlayed()
    m.introPlayed = true
    if m.homeReady then endIntro()
end sub

sub onHomeReady()
    m.homeReady = true
    if m.introPlayed then endIntro()
end sub

sub endIntro()
    if m.introEnded = true then return
    m.introEnded = true
    m.top.findNode("introOut").control = "start"
end sub

sub onIntroGone()
    if m.top.findNode("introOut").state = "stopped" and m.introEnded = true then
        m.top.findNode("beat").control = "stop"
        m.top.removeChild(m.intro)
        m.top.findNode("introOut").unobserveField("state")
        offerUpdate()
    end if
end sub

' A tela nova entra deslizando; a antiga se dissolve. O foco muda na hora, sem esperar a animação.
sub transition(entering as object, leaving as dynamic, discard as boolean, direction as integer)
    if m.swap.state = "running" then m.swap.control = "finish"
    finishSwap()
    entering.visible = true
    if leaving = invalid then return
    m.leaving = leaving
    m.discard = discard
    ' O aviso de atualização flutua: a tela de baixo não se move nem se apaga.
    opening = isPopup(entering)
    closing = isPopup(leaving)
    if not closing then entering.opacity = 0
    m.top.findNode("fadeIn").keyValue = [entering.opacity, 1]
    m.top.findNode("fadeOut").keyValue = [1, 0]
    if opening then m.top.findNode("fadeOut").keyValue = [1, 1]
    m.top.findNode("fadeIn").fieldToInterp = entering.id + ".opacity"
    slide = m.top.findNode("slideIn")
    slide.keyValue = [[direction * 72, 0], [0, 0]]
    if opening or closing then slide.keyValue = [[0, 0], [0, 0]]
    slide.fieldToInterp = entering.id + ".translation"
    m.top.findNode("fadeOut").fieldToInterp = leaving.id + ".opacity"
    m.entering = entering
    m.swap.control = "start"
end sub

function isPopup(view as object) as boolean
    return view.subtype() = "UpdateView"
end function

sub onSwapState()
    if m.swap.state <> "stopped" then return
    finishSwap()
    offerUpdate()
end sub

sub finishSwap()
    if m.leaving = invalid then return
    leaving = m.leaving
    m.leaving = invalid
    m.entering.opacity = 1
    m.entering.translation = [0, 0]
    if m.discard then
        m.stage.removeChild(leaving)
    else
        leaving.opacity = 1
    end if
    ' Só a tela do topo aparece. Exceções: o que fica atrás do aviso de atualização e o início atrás da
    ' escolha de perfil (que é opaca), onde ele já monta os cartões.
    last = m.stack.count() - 1
    for i = 0 to last - 1
        view = m.stack[i]
        above = m.stack[i + 1]
        view.visible = i = last - 1 and (isPopup(above) or (view.subtype() = "HomeView" and above.subtype() = "ProfilesView"))
    end for
end sub

' Os textos já desenhados não mudam sozinhos: as telas são refeitas, e a pessoa volta para Ajustes.
sub onLanguage()
    m.dictionary = invalid
    m.clearTask = CreateObject("roSGNode", "ApiTask")
    m.clearTask.action = "clearCache"
    m.clearTask.observeField("result", "onLanguageReady")
    m.clearTask.control = "run"
end sub

sub onLanguageReady()
    while m.stack.count() > 0
        m.stage.removeChild(closeTop())
    end while
    openView("HomeView", {})
    openView("AccountView", { pick: "language" })
end sub

' Os textos fixos dos arquivos XML.
sub translateTree(node as object)
    if node.hasField("text") and GetInterface(node.text, "ifString") <> invalid and node.text <> "" then node.text = txt(node.text)
    for each child in node.getChildren(-1, 0)
        translateTree(child)
    end for
end sub

sub openView(name as string, params as object)
    previous = invalid
    if m.stack.count() > 0 then
        previous = m.stack.peek()
        previous.active = false
        previous.callFunc("onHide")
    end if
    view = makeView(name)
    transition(view, previous, false, 1)
    view.params = params
    view.active = true
    view.callFunc("onShow")
end sub

function makeView(name as string) as object
    m.serial = m.serial + 1
    view = CreateObject("roSGNode", name)
    view.id = "view" + m.serial.toStr()
    if appLanguage() <> "pt" then translateTree(view)
    view.visible = false
    m.stage.appendChild(view)
    view.observeField("nav", "onNav")
    if name = "ProfilesView" or (name = "HomeView" and (not signedIn() or knownProfile())) then view.observeField("ready", "onHomeReady")
    m.stack.push(view)
    return view
end function

function closeTop() as object
    view = m.stack.pop()
    view.unobserveField("nav")
    view.active = false
    view.callFunc("onClose")
    return view
end function

sub showTop(closed as object)
    view = m.stack.peek()
    transition(view, closed, true, -1)
    view.active = true
    view.callFunc("onShow")
end sub

' nav: {to, params, pop}. Sem "to", apenas volta.
sub onNav(event as object)
    navigate(event.getData())
end sub

sub navigate(nav as object)
    count = toInt(nav.pop)
    if nav.to = invalid and count = 0 then count = 1
    closed = invalid
    for i = 1 to count
        if m.stack.count() > 1 then
            if closed <> invalid then m.stage.removeChild(closed)
            closed = closeTop()
        end if
    end for
    if nav.to = invalid then
        if nav.section <> invalid then m.stack.peek().params = { section: nav.section }
        showTop(closed)
        return
    end if
    if closed <> invalid then
        ' Troca direta: a tela que fecha dá lugar à nova.
        view = makeView(nav.to)
        transition(view, closed, true, 1)
        view.params = nav.params
        view.active = true
        view.callFunc("onShow")
    else
        openView(nav.to, nav.params)
    end if
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if press and key = "back" and m.stack.count() > 1 then
        showTop(closeTop())
        return true
    end if
    return false
end function

' Roteiro de teste: só existe quando tools/deploy.py inclui autopilot.json no pacote.
sub startAutopilot()
    text = ReadAsciiFile("pkg:/autopilot.json")
    if text = "" then return
    m.steps = ParseJson(text, "i")
    m.pilot = m.top.createChild("Timer")
    m.pilot.observeField("fire", "onPilotStep")
    nextPilotStep()
end sub

sub nextPilotStep()
    if m.steps.count() = 0 then return
    m.pilot.duration = m.steps[0].wait
    m.pilot.control = "start"
end sub

sub onPilotStep()
    pilotStep = m.steps.shift()
    print "[autopilot] "; FormatJson(pilotStep)
    if pilotStep.choose <> invalid then
        if m.top.dialog <> invalid then
            if pilotStep.text <> invalid then m.top.dialog.text = pilotStep.text
            m.top.dialog.buttonSelected = pilotStep.choose
        end if
    else if pilotStep.dismiss = true then
        if m.top.dialog <> invalid then m.top.dialog.buttonSelected = 0
    else if pilotStep.reset = true then
        CreateObject("roRegistry").Delete("varanda")
        CreateObject("roRegistry").Flush()
    else if pilotStep.open <> invalid then
        openView(pilotStep.open, pilotStep.params)
    else if pilotStep.key <> invalid then
        m.stack.peek().callFunc("pressKey", pilotStep.key)
    else if pilotStep.back = true then
        onKeyEvent("back", true)
    else if pilotStep.node <> invalid then
        target = m.stack.peek().findNode(pilotStep.node)
        if target = invalid then
            print "[autopilot] no ausente em "; m.stack.peek().subtype()
        else
            target.setField(pilotStep.field, pilotStep.value)
        end if
    end if
    nextPilotStep()
end sub
