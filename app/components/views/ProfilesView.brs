' params: startup (abertura do app), fresh (acabou de entrar na conta), pop (telas a fechar ao escolher)
sub init()
    for each id in ["chooser", "heading", "tiles", "manage", "manageBack", "manageText", "entering", "face", "welcome", "spin", "status", "wait", "help", "limit"]
        m[id] = m.top.findNode(id)
    end for
    m.profiles = []
    m.json = ""
    m.at = 0
    m.zone = "tiles"
    m.editing = false
    m.busy = false
    m.checked = false
    m.waitingSync = false
    m.limit.observeField("fire", "leave")
    m.help.observeField("chosen", "load")
    m.global.observeFieldScoped("syncBusy", "onSyncBusy")
end sub

sub onShow(unused = invalid as dynamic)
    m.top.setFocus(true)
    m.checked = false
    show(storeRead("profiles", []))
    load()
end sub

sub load()
    m.help.visible = false
    m.top.setFocus(true)
    setWaiting(m.profiles.count() = 0)
    m.task = startTask("profiles", {}, "onProfiles")
end sub

' Sem perfis na tela, o botão "Editar perfis" não teria o que fazer.
sub setWaiting(value as boolean)
    m.manage.visible = m.profiles.count() > 0
    m.wait.visible = value
    m.wait.mode = ""
    m.status.text = ""
    if not value then return
    m.wait.mode = "pulse"
    tell(m.status, txt("Carregando perfis"))
end sub

sub onClose(unused = invalid as dynamic)
    m.limit.control = "stop"
    m.global.unobserveFieldScoped("syncBusy")
    m.global.syncHold = false
end sub

sub onProfiles(event as object)
    result = event.getData()
    if m.busy then return
    if m.wait.visible then setWaiting(false)
    if result.ok then
        m.status.text = ""
        m.checked = true
        show(result.list)
    else if m.profiles.count() = 0 then
        ' Sem lista e sem conexão, o app segue com o que já está nesta TV.
        if m.top.params.startup = true then
            leave()
        else
            offerHelp(txt("Não consegui carregar os perfis. Confira a internet da TV."), txt("Tentar de novo"), "erro")
            if m.top.active then m.help.setFocus(true)
        end if
    end if
    m.top.ready = true
end sub

sub show(list as object)
    if list.count() = 0 or FormatJson(list) = m.json then return
    first = m.json = ""
    m.json = FormatJson(list)
    m.profiles = list
    m.manage.visible = true
    m.tiles.removeChildrenIndex(m.tiles.getChildCount(), 0)
    m.count = list.count()
    if m.count < 6 then m.count = m.count + 1
    left = 960 - (m.count * 294 - 44) / 2
    active = toInt(storeRead("session", {}).profile, 1)
    for i = 0 to m.count - 1
        tile = m.tiles.createChild("Group")
        tile.translation = [left + i * 294, 0]
        ' Só a imagem cresce no foco: a Roku amplia letra como figura, e ela sai serrilhada.
        avatar = tile.createChild("Avatar")
        avatar.id = "avatar" + i.toStr()
        avatar.size = 250
        avatar.zoom = 1.07
        avatar.scaleRotateCenter = [125, 125]
        label = tile.createChild("Label")
        label.translation = [-15, 276]
        label.width = 280
        label.horizAlign = "center"
        if i < list.count() then
            profile = list[i]
            if first and profile.id = active then m.at = i
            avatar.color = profile.color
            avatar.name = profile.name
            avatar.uri = profile.uri
            label.text = plainText(profile.name)
        else
            avatar.color = corCartao()
            avatar.icon = "pkg:/images/ic_mais.png"
            label.text = txt("Novo perfil")
        end if
        label.font = face("strong", 30, label.text)
        note = tile.createChild("Label")
        note.translation = [-15, 321]
        note.width = 280
        note.horizAlign = "center"
        note.color = corSuave()
        note.font = face("text", 27)
        if i < list.count() and list[i].locked then note.text = txt("Com PIN")
    end for
    if m.at >= m.count then m.at = 0
    if first then glide(m.chooser, "opacity", 0.0, 1.0, 0.4)
    paint()
    m.top.ready = true
end sub

sub paint()
    for i = 0 to m.tiles.getChildCount() - 1
        tile = m.tiles.getChild(i)
        focused = m.zone = "tiles" and i = m.at
        level = 0.0
        size = 1.0
        if focused then
            level = 1.0
            size = 1.07
        end if
        tile.getChild(0).level = level
        avatar = tile.getChild(0)
        if avatar.scale[0] <> size then glide(avatar, "scale", avatar.scale, [size, size], 0.18)
        tile.getChild(1).color = corSuave()
        if focused then tile.getChild(1).color = corClara()
    end for
    m.manageText.text = txt("Editar perfis")
    m.heading.text = txt("Quem vai assistir?")
    if m.editing then
        m.manageText.text = txt("Concluir")
        m.heading.text = txt("Qual perfil você quer editar?")
    end if
    m.manageBack.blendColor = corPainel()
    m.manageText.color = corClara()
    if m.zone = "manage" then
        m.manageBack.blendColor = corClara()
        m.manageText.color = corTinta()
    end if
    if not m.top.active then return
    if m.zone = "manage" then
        announce(m.manageText.text)
    else if m.at < m.profiles.count() then
        name = plainText(m.profiles[m.at].name)
        if m.profiles[m.at].locked then name = name + txt(", com PIN")
        announce(name)
    else
        announce(txt("Novo perfil"))
    end if
end sub

sub pick()
    m.status.text = ""
    if m.at >= m.profiles.count() then
        go("ProfileEditView", { dryRun: m.top.params.dryRun = true })
        return
    end if
    m.picked = m.profiles[m.at]
    if m.picked.locked then
        askPin(m.picked.name, "onPin")
    else
        proceed("")
    end if
end sub

sub onPin()
    dialog = m.top.getScene().dialog
    pin = dialog.pin
    confirmed = dialog.buttonSelected = 0
    closeDialog()
    m.top.setFocus(true)
    if confirmed then proceed(pin)
end sub

sub proceed(pin as string)
    if not m.editing then
        enter(pin)
    else if m.picked.locked then
        m.pinTask = startTask("profilePin", { id: m.picked.id, pin: pin }, "onPinChecked")
    else
        edit()
    end if
end sub

sub onPinChecked(event as object)
    status = event.getData().status
    if status = "ok" then edit() else tell(m.status, pinMessage(status))
end sub

sub edit()
    go("ProfileEditView", { profile: m.picked, dryRun: m.top.params.dryRun = true })
end sub

' A troca espera a sincronização em curso: ela ainda grava dados do perfil anterior.
sub enter(pin as string)
    m.busy = true
    m.pin = pin
    m.global.syncHold = true
    m.face.color = m.picked.color
    m.face.name = m.picked.name
    m.face.uri = m.picked.uri
    m.welcome.text = txt("Olá, ") + plainText(m.picked.name)
    m.welcome.font = face("display", 54, m.welcome.text)
    m.chooser.visible = false
    m.entering.visible = true
    glide(m.entering, "opacity", 0.0, 1.0, 0.3)
    m.spin.mode = "pulse"
    if not m.global.syncBusy then choose()
end sub

sub onSyncBusy()
    if m.busy and not m.global.syncBusy and m.chooseTask = invalid then choose()
end sub

sub choose()
    m.chooseTask = startTask("profile", { id: m.picked.id, locked: m.picked.locked, usesPrimary: m.picked.usesPrimary, pin: m.pin, checked: m.checked }, "onChosen")
end sub

sub onChosen(event as object)
    result = event.getData()
    m.chooseTask = invalid
    m.global.syncHold = false
    if not result.ok then
        m.busy = false
        m.spin.mode = ""
        m.entering.visible = false
        m.chooser.visible = true
        ' A troca pode ter interrompido uma sincronização: ela recomeça.
        m.global.syncRequest = "sync"
        reason = toText(result.reason)
        if reason = "locked" then
            ' O PIN foi criado em outro aparelho depois da última lista.
            m.picked.locked = true
            m.profiles[m.at] = m.picked
            askPin(m.picked.name, "onPin")
        else if reason = "unsent" then
            tell(m.status, txt("Há progresso ainda não enviado do perfil atual. Verifique a internet e tente de novo."))
        else if reason = "session" then
            tell(m.status, txt("A sua sessão terminou. Entre de novo em Ajustes."))
        else if reason = "memory" then
            tell(m.status, txt("A memória do app na Roku está cheia. Remova um addon."))
        else if m.picked.locked then
            tell(m.status, pinMessage(reason))
        else
            tell(m.status, txt("Sem internet, só abre o perfil que já estava em uso."))
        end if
        return
    end if
    print "[perfis] em uso="; m.picked.id; " trocou="; result.switched
    m.waitingSync = result.switched or m.top.params.fresh = true
    m.global.syncRequest = "sync"
    if m.waitingSync then m.limit.control = "start" else leave()
end sub

sub onSynced(unused = invalid as dynamic)
    if m.waitingSync then leave()
end sub

sub leave()
    m.waitingSync = false
    m.limit.control = "stop"
    m.top.ready = true
    count = toInt(m.top.params.pop, 1)
    m.top.nav = { pop: count }
end sub

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if m.busy then return true
    if key = "back" then
        if m.editing then
            m.editing = false
            paint()
            return true
        end if
        ' Na abertura não há tela anterior: voltar sai do app em vez de pular a escolha.
        if m.top.params.startup = true then
            m.top.getScene().exitApp = true
            return true
        end if
        return false
    end if
    if m.profiles.count() = 0 then return false
    if key = "left" and m.zone = "tiles" and m.at > 0 then
        m.at = m.at - 1
    else if key = "right" and m.zone = "tiles" and m.at < m.count - 1 then
        m.at = m.at + 1
    else if key = "down" then
        m.zone = "manage"
    else if key = "up" then
        m.zone = "tiles"
    else if key = "OK" then
        if m.zone = "tiles" then
            pick()
            return true
        end if
        m.editing = not m.editing
        m.zone = "tiles"
    else
        return false
    end if
    paint()
    return true
end function
