' Assistir junto: as contas que a tela e a PartyTask dividem. O protocolo é o das salas do Nuvio, então quem
' usa o app oficial entra nas mesmas salas. A sala guarda { seq, member_id, paused, position_ms, at, media_key, waiting }:
' o ponto do vídeo em um instante do relógio do servidor. Cada aparelho calcula onde deveria estar agora.

function localMs() as longinteger
    clock = CreateObject("roDateTime")
    return clock.AsSeconds() * 1000& + clock.GetMilliseconds()
end function

function toLong(value as dynamic) as longinteger
    if value = invalid or isText(value) then return 0&
    if GetInterface(value, "ifInt") = invalid and GetInterface(value, "ifLongInt") = invalid and GetInterface(value, "ifFloat") = invalid and GetInterface(value, "ifDouble") = invalid then return 0&
    return 0& + value
end function

function partyKey(kind as string, id as string, season as dynamic, episode as dynamic) as string
    ' Filme não tem temporada nem episódio; os especiais são a temporada 0.
    if toInt(episode) <= 0 then return LCase(kind) + "|" + id + "||"
    return LCase(kind) + "|" + id + "|" + toInt(season).toStr() + "|" + toInt(episode).toStr()
end function

function keyOfMedia(media as dynamic) as string
    if not isMap(media) then return ""
    kind = toText(media.meta_type)
    if media.season = invalid and media.episode = invalid then return LCase(kind) + "|" + toText(media.meta_id) + "||"
    return LCase(kind) + "|" + toText(media.meta_id) + "|" + toText(media.season) + "|" + toText(media.episode)
end function

' O que a sala mostra a quem entra. source ajuda os outros a achar o mesmo arquivo; o endereço nunca vai.
function partyMedia(meta as object, video as object, stream as dynamic) as object
    media = { type: meta.type, meta_id: meta.id, meta_type: meta.type, video_id: video.id, title: toText(meta.name) }
    if toInt(video.episode) > 0 then
        media.season = toInt(video.season)
        media.episode = toInt(video.episode)
        if toText(video.title) <> "" then media.episode_title = toText(video.title)
    end if
    for each name in ["poster", "background", "logo"]
        if hasPrefix(toText(meta[name]), "https://") then media[name] = toText(meta[name])
    end for
    if toText(meta.description) <> "" then media.description = Left(toText(meta.description), 600)
    if isMap(stream) then
        source = {}
        if toText(stream.filename) <> "" then source.filename = toText(stream.filename)
        if toText(stream.bingeGroup) <> "" then source.binge_group = toText(stream.bingeGroup)
        if isMap(stream.torrent) then source.info_hash = toText(stream.torrent.hash)
        if source.count() > 0 then media.source = source
    end if
    return media
end function

' O caminho inverso: o título da sala no formato das telas. invalid se a sala veio sem o essencial.
function partyTitle(media as dynamic) as dynamic
    if not isMap(media) or toText(media.meta_id) = "" or toText(media.meta_type) = "" then return invalid
    id = toText(media.meta_id)
    meta = {
        id: id, type: LCase(toText(media.meta_type)), name: plainText(toText(media.title, txt("Sem título"))), poster: imageUrl(media.poster), logo: imageUrl(media.logo), background: imageUrl(media.background)
        description: plainText(toText(media.description)), year: "", rating: "", genres: "", runtime: "", cast: "", keys: []
    }
    video = { id: toText(media.video_id), season: toInt(media.season), episode: toInt(media.episode), title: plainText(toText(media.episode_title, meta.name)), thumbnail: "", released: "" }
    if video.id = "" then
        video.id = id
        if video.episode > 0 then video.id = id + ":" + video.season.toStr() + ":" + video.episode.toStr()
    end if
    return { meta: meta, video: video }
end function

' As imagens vêm de outra pessoa: só endereços da internet.
function imageUrl(value as dynamic) as string
    text = toText(value)
    if not hasPrefix(text, "https://") or isLocalUrl(text) then return ""
    return text
end function

function expectedMs(playback as object, now as longinteger, durationMs = 0& as longinteger) as longinteger
    position = toLong(playback.position_ms)
    if not isTrue(playback.paused) then
        elapsed = now - toLong(playback.at)
        if elapsed < 0 then elapsed = 0&
        ' Vem de outra pessoa: o que não for um número razoável vale 1.
        rate = 1.0
        if playback.rate <> invalid and (GetInterface(playback.rate, "ifInt") <> invalid or GetInterface(playback.rate, "ifFloat") <> invalid or GetInterface(playback.rate, "ifDouble") <> invalid) then rate = playback.rate
        if rate < 0.25 or rate > 4 then rate = 1.0
        position = position + elapsed * rate
    end if
    if position < 0 then position = 0&
    if durationMs > 0 and position > durationMs then position = durationMs
    return position
end function

' Dois aparelhos podem mandar ao mesmo tempo: vale a maior ordem e, no empate, o maior participante.
function newerPlayback(candidate as dynamic, current as dynamic) as boolean
    if not isMap(candidate) then return false
    if not isMap(current) then return true
    if toLong(candidate.seq) <> toLong(current.seq) then return toLong(candidate.seq) > toLong(current.seq)
    return toText(candidate.member_id) > toText(current.member_id)
end function

function isPartyHost(party as object) as boolean
    return toText(party.host) <> "" and party.host = party.member
end function

function canControlParty(party as object) as boolean
    return not isTrue(party.hostOnly) or isPartyHost(party)
end function

' "" quando não há nada a contar; senão paused, resumed ou seeked.
function partyMove(before as dynamic, after as dynamic) as string
    if not isMap(before) or not isMap(after) or isTrue(before.waiting) or isTrue(after.waiting) then return ""
    if toText(before.media_key) <> toText(after.media_key) then return ""
    if isTrue(before.paused) <> isTrue(after.paused) then
        if isTrue(after.paused) then return "paused"
        return "resumed"
    end if
    gap = toLong(after.position_ms) - expectedMs(before, toLong(after.at))
    if gap > 2000 or gap < -2000 then return "seeked"
    return ""
end function

function memberName(party as object, id as dynamic) as string
    for each member in asList(party.members)
        if member.id = toText(id) then return member.name
    end for
    return ""
end function

' Seis letras e números, sem os que se confundem (I, O, 0 e 1).
function partyCode(text as string) as string
    code = CreateObject("roRegex", "[^ABCDEFGHJKLMNPQRSTUVWXYZ23456789]", "").ReplaceAll(UCase(text), "")
    if Len(code) <> 6 then return ""
    return code
end function

function showCode(code as string) as string
    return Left(code, 3) + " " + Mid(code, 4)
end function

function partyProblem(code as string) as string
    if code = "party_not_found" then return txt("Não achei uma sala com esse código.")
    if code = "party_full" then return txt("A sala está cheia.")
    if code = "removed" or code = "not_member" then return txt("Você foi retirado dessa sala.")
    if code = "party_ended" then return txt("Essa sala já terminou.")
    if code = "rate_limited" then return txt("Muitas tentativas. Espere um minuto.")
    if code = "unavailable" then return txt("O Nuvio desligou as salas por enquanto.")
    if code = "signin" then return txt("Entre com a conta Nuvio, em Ajustes, para assistir junto.")
    return txt("A conta Nuvio não respondeu. Tente de novo.")
end function

' O vídeo pode ir para uma sala? Canais, Jellyfin e arquivos guardados só existem para esta pessoa.
function canShareTitle(meta as object) as boolean
    return not isPrivateId(meta.id) and not hasPrefix(meta.id, "live:")
end function

' ---- Das telas para a PartyTask ----

function partyTask() as object
    if m.global.partyTask = invalid then
        m.global.partyTask = CreateObject("roSGNode", "PartyTask")
        m.global.partyTask.party = {}
    end if
    return m.global.partyTask
end function

sub sendParty(order as object)
    task = partyTask()
    m.global.partyOrder = m.global.partyOrder + 1
    order.id = m.global.partyOrder
    task.order = order
    if task.control <> "run" then task.control = "run"
end sub

' A sala em que a TV está, ou invalid.
function currentParty() as dynamic
    if m.global.partyTask = invalid then return invalid
    party = m.global.partyTask.party
    if not isMap(party) or toText(party.id) = "" then return invalid
    return party
end function

function partyNews(event as object) as string
    kind = event.kind
    if kind = "joined" then return event.name + txt(" entrou na sala.")
    if kind = "left" then return event.name + txt(" saiu da sala.")
    if kind = "paused" then return event.name + txt(" pausou.")
    if kind = "resumed" then return event.name + txt(" continuou.")
    if kind = "seeked" then return event.name + txt(" mudou o ponto do vídeo.")
    if kind = "ended" then return txt("A sala terminou.")
    if kind = "removed" then return txt("Você foi retirado da sala.")
    if kind = "locked" then return txt("Agora só quem criou a sala controla o vídeo.")
    if kind = "unlocked" then return txt("Agora todos controlam o vídeo.")
    if kind = "failed" then return partyProblem(event.name)
    return ""
end function

function peopleText(party as object) as string
    count = party.members.count()
    if count = 1 then return txt("1 pessoa")
    return count.toStr() + txt(" pessoas")
end function
