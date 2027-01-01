' Assistir junto, fora do player: entrar com um código e ver em que sala esta TV está.
sub init()
    for each id in ["about", "code", "codeLabel", "list", "wait"]
        m[id] = m.top.findNode(id)
    end for
    m.list.observeField("itemSelected", "onSelected")
    m.opening = false
end sub

sub onShow(unused = invalid as dynamic)
    if m.watching <> true then
        m.watching = true
        partyTask().observeFieldScoped("party", "build")
        partyTask().observeFieldScoped("event", "onNews")
    end if
    showWait(false)
    m.opening = false
    build()
    m.list.setFocus(true)
end sub

sub onClose(unused = invalid as dynamic)
    partyTask().unobserveFieldScoped("party")
    partyTask().unobserveFieldScoped("event")
end sub

sub showWait(value as boolean)
    m.wait.visible = value
    m.wait.mode = ""
    if value then m.wait.mode = "pulse"
end sub

sub build()
    root = listRoot()
    party = currentParty()
    m.code.visible = party <> invalid
    m.codeLabel.visible = m.code.visible
    m.about.width = 1728
    if m.code.visible then m.about.width = 1080
    if party = invalid then
        if signedIn() then
            root.appendChild(listNode(txt("Entrar com um código"), txt("Quem criou a sala tem um código de seis letras e números."), { icon: glyph("entrar"), data: { action: "join" } }))
            root.appendChild(listNode(txt("Como criar uma sala"), txt("Abra um filme ou episódio e use o botão Assistir junto, no player."), { dim: true, icon: glyph("pergunta"), data: { action: "how" } }))
        else
            root.appendChild(listNode(txt("Entrar com a conta Nuvio"), txt("As salas são do Nuvio e pedem a sua conta."), { icon: glyph("perfil"), data: { action: "login" } }))
        end if
        if m.about.text = "" then m.about.text = txt("Cada um vê na própria TV, no mesmo ponto. Vale também para quem usa o app do Nuvio.")
    else
        m.code.text = showCode(party.code)
        title = partyTitle(party.media)
        if title <> invalid then
            name = title.meta.name
            if episodeCode(title.video) <> "" then name = name + "  " + episodeCode(title.video)
            root.appendChild(listNode(txt("Abrir ") + name, txt("Escolha a sua fonte. O vídeo vai para o ponto em que a sala está."), { badge: peopleText(party), icon: glyph("player"), data: { action: "open" } }))
        end if
        for each member in party.members
            badge = ""
            if member.id = party.host then badge = txt("Criou a sala")
            if member.id = party.member then badge = txt("Você")
            root.appendChild(listNode(member.name, "", { badge: badge, dim: true, icon: glyph("perfil"), data: { action: "" } }))
        end for
        if isPartyHost(party) then
            root.appendChild(listNode(txt("Encerrar a sala"), txt("Termina para todos."), { icon: glyph("sair"), data: { action: "leave" } }))
        else
            root.appendChild(listNode(txt("Sair da sala"), txt("Os outros continuam."), { icon: glyph("sair"), data: { action: "leave" } }))
        end if
        if m.about.text = "" then m.about.text = txt("Passe o código para quem vai assistir com você.")
    end if
    focused = m.list.itemFocused
    m.list.content = root
    if focused > 0 and focused < root.getChildCount() then m.list.jumpToItem = focused
end sub

sub onNews(event as object)
    news = event.getData()
    if not m.top.active then return
    if news.kind = "entered" then
        tell(m.about, txt("Você entrou na sala."))
        openTitle()
        return
    end if
    showWait(false)
    text = partyNews(news)
    if text <> "" then tell(m.about, text)
end sub

sub onSelected()
    action = m.list.content.getChild(m.list.itemSelected).data.action
    if m.opening then return
    if action = "join" then
        dialog = CreateObject("roSGNode", "StandardKeyboardDialog")
        dialog.title = txt("Código da sala")
        dialog.message = [txt("O teclado do app Roku no celular também escreve aqui.")]
        dialog.buttons = [txt("Entrar"), txt("Cancelar")]
        dialog.observeField("buttonSelected", "onCode")
        m.top.getScene().dialog = dialog
    else if action = "how" then
        tell(m.about, txt("Abra um filme ou episódio e use o botão Assistir junto, no player."))
    else if action = "login" then
        m.top.nav = { pop: 1 }
    else if action = "open" then
        openTitle()
    else if action = "leave" then
        party = currentParty()
        if party = invalid then return
        if party.members.count() < 2 then
            leaveParty()
        else if isPartyHost(party) then
            showDialog(txt("Encerrar a sala?"), txt("Ela termina para todos os que estão assistindo."), [txt("Cancelar"), txt("Encerrar a sala")], "onLeave")
        else
            showDialog(txt("Sair da sala?"), txt("Os outros continuam."), [txt("Cancelar"), txt("Sair da sala")], "onLeave")
        end if
    end if
end sub

sub onLeave()
    confirmed = m.top.getScene().dialog.buttonSelected = 1
    closeDialog()
    m.list.setFocus(true)
    if confirmed then leaveParty()
end sub

sub leaveParty()
    m.about.text = ""
    sendParty({ action: "leave" })
end sub

sub onCode()
    dialog = m.top.getScene().dialog
    text = ""
    if dialog.buttonSelected = 0 then text = dialog.text
    chosen = dialog.buttonSelected
    closeDialog()
    if chosen <> 0 then return
    code = partyCode(text)
    if code = "" then
        tell(m.about, txt("O código tem seis letras e números."))
        return
    end if
    tell(m.about, txt("Entrando na sala…"))
    showWait(true)
    sendParty({ action: "join", code: code })
end sub

' Os episódios vêm antes, para o próximo já ficar na fila do player.
sub openTitle()
    party = currentParty()
    if party = invalid then return
    m.title = partyTitle(party.media)
    if m.title = invalid then
        tell(m.about, txt("A sala ainda não tem um vídeo."))
        return
    end if
    m.opening = true
    showWait(true)
    m.detailTask = startTask("detail", { meta: m.title.meta }, "onDetail")
end sub

sub onDetail(event as object)
    if not m.opening then return
    m.opening = false
    showWait(false)
    if not m.top.active then return
    meta = m.title.meta
    result = event.getData()
    if result.ok then meta = result.meta
    video = m.title.video
    queue = [video]
    if video.episode > 0 then
        for each entry in result.videos
            if entry.season = video.season and entry.episode = video.episode then
                video = entry
                queue = result.videos
            end if
        end for
    end if
    ' O addon pode chamar o título de outro jeito: a sala conhece pelo dela.
    if meta.id <> m.title.meta.id then meta.id = m.title.meta.id
    go("StreamsView", { meta: meta, video: video, queue: queue })
end sub
