' As salas do Nuvio com respostas simuladas: o relógio, quem vale mais e o que a TV conta.
function snapshot(playback as dynamic, members as object, media as object, hostOnly = false as boolean) as object
    return {
        party: { id: "p1", code: "ABC234", host_member_id: "m1", host_only: hostOnly, media: media, playback: playback, max_members: 10 }
        members: members, member_id: "m1", server_time_ms: 1700000000000&
    }
end function

function point(seq as integer, member as string, position as integer, paused = false as boolean, at = 1700000000000& as longinteger) as object
    return { seq: seq, member_id: member, paused: paused, position_ms: position, rate: 1, at: at, media_key: "series|tt1|1|2", waiting: false }
end function

sub answer(name as string, json as dynamic, code = 200 as integer)
    m.replies.unshift({ path: "watch_party_" + name, code: code, json: json })
end sub

sub main()
    m.top = {}
    m.lastOrder = 0
    m.room = invalid

    ' ---- Contas ----
    base = 1700000000000&
    check("tocando anda", expectedMs(point(1, "a", 1000), base + 5000), 6000)
    odd = point(1, "a", 1000)
    odd.rate = { x: 1 }
    check("velocidade invalida vale 1", expectedMs(odd, base + 5000), 6000)
    odd.rate = 900
    check("velocidade absurda vale 1", expectedMs(odd, base + 5000), 6000)
    check("pausado fica", expectedMs(point(1, "a", 1000, true), base + 5000), 1000)
    check("relogio atrasado", expectedMs(point(1, "a", 1000), base - 5000), 1000)
    check("nao passa do fim", expectedMs(point(1, "a", 1000), base + 5000, 4000&), 4000)
    check("maior ordem", [newerPlayback(point(2, "a", 0), point(1, "z", 0)), newerPlayback(point(1, "b", 0), point(1, "a", 0)), newerPlayback(point(1, "a", 0), point(1, "a", 0)), newerPlayback(point(1, "a", 0), invalid), newerPlayback(invalid, invalid)], [true, true, false, true, false])
    check("o que mudou", [partyMove(point(1, "a", 0), point(2, "a", 5000, true, base + 5000)), partyMove(point(1, "a", 0, true), point(2, "a", 0)), partyMove(point(1, "a", 0), point(2, "a", 90000, false, base + 5000)), partyMove(point(1, "a", 0), point(2, "a", 5000, false, base + 5000))], ["paused", "resumed", "seeked", ""])
    check("codigo", [partyCode("abc 234"), partyCode("ABC-23"), partyCode("ABC10O4"), showCode("ABC234")], ["ABC234", "", "", "ABC 234"])
    check("chaves iguais", [partyKey("series", "tt1", 1, 2), keyOfMedia({ meta_type: "series", meta_id: "tt1", season: 1, episode: 2 }), partyKey("movie", "tt9", 0, 0), keyOfMedia({ meta_type: "movie", meta_id: "tt9", season: invalid })], ["series|tt1|1|2", "series|tt1|1|2", "movie|tt9||", "movie|tt9||"])
    check("so quem criou", [canControlParty({ host: "a", member: "b", hostOnly: true }), canControlParty({ host: "a", member: "a", hostOnly: true }), canControlParty({ host: "a", member: "b", hostOnly: false })], [false, true, true])
    check("o que vai para a sala", [canShareTitle({ id: "tt1" }), canShareTitle({ id: "jf:1" }), canShareTitle({ id: "cloud:torbox:1" })], [true, false, false])

    ' O endereço da fonte e as chaves nunca saem desta TV.
    media = partyMedia({ id: "tt1", type: "series", name: "Série", poster: "http://192.168.0.9/p.jpg", logo: "https://x.exemplo/l.png", background: "", description: "d" }, { id: "tt1:1:2", season: 1, episode: 2, title: "Dois" }, { url: "https://segredo", filename: "a.mkv", bingeGroup: "g", torrent: { hash: "ab", trackers: ["udp://t"] } })
    text = FormatJson(media)
    check("sem endereco", [Instr(1, text, "segredo"), Instr(1, text, "192.168"), Instr(1, text, "udp"), media.source.info_hash, media.logo], [0, 0, 0, "ab", "https://x.exemplo/l.png"])
    title = partyTitle(media)
    check("ida e volta", [title.meta.id, title.video.id, title.video.episode, partyKey(title.meta.type, title.meta.id, title.video.season, title.video.episode)], ["tt1", "tt1:1:2", 2, keyOfMedia(media)])
    check("imagem da rede da casa", partyTitle({ meta_id: "tt1", meta_type: "movie", poster: "https://192.168.0.1/x.png" }).meta.poster, "")
    check("sala sem video", partyTitle({ title: "x" }), invalid)

    ' ---- A sala ----
    reset()
    runOrder({ id: 1, action: "join", code: "ABC234" })
    check("sem conta", [m.top.event.name, m.sent.count()], ["signin", 0])

    signIn(2)
    ana = { id: "m1", display_name: "Ana" }
    bia = { id: "m2", display_name: "Bia" }
    answer("create", snapshot(invalid, [ana], media))
    runOrder({ id: 2, action: "create", media: media })
    sent = sentTo("watch_party_create")[0].body
    check("criou", [m.top.event.kind, m.top.party.code, m.top.party.key, sent.p_profile_index, isPartyHost(m.top.party)], ["entered", "ABC234", "series|tt1|1|2", 2, true])
    runOrder({ id: 2, action: "create", media: media })
    check("pedido repetido", sentTo("watch_party_create").count(), 1)

    answer("update", snapshot(point(1, "m1", 0), [ana], media))
    runOrder({ id: 3, action: "playback", playback: point(1, "m1", 0) })
    shouted = sentTo("/broadcast")[0].body.messages[0]
    check("avisou", [shouted.topic, shouted.event, shouted.private, sentTo("watch_party_update").count()], ["watch-party:p1", "state", true, 1])

    answer("heartbeat", snapshot(point(1, "m1", 0), [ana, bia], media))
    beat()
    check("alguem entrou", [m.top.event.kind, m.top.event.name, m.top.party.members.count()], ["joined", "Bia", 2])
    m.top.event = {}
    beat()
    check("nada novo", m.top.event.count(), 0)
    answer("heartbeat", snapshot(point(2, "m2", 5000, true, base + 5000), [ana, bia], media))
    beat()
    check("bia pausou", [m.top.event.kind, m.top.event.name, m.top.party.playback.paused], ["paused", "Bia", true])
    answer("heartbeat", snapshot(point(1, "m2", 0), [ana, bia], media))
    beat()
    check("resposta velha", m.top.party.playback.seq, 2)

    other = { meta_id: "tt1", meta_type: "series", season: 1, episode: 3, title: "Série" }
    answer("heartbeat", snapshot(point(9, "m2", 0), [ana, bia], other))
    beat()
    check("outro episodio", [m.top.event.kind, m.top.party.key, m.top.party.playback], ["media", "series|tt1|1|3", invalid])

    m.top.event = {}
    m.offline = true
    beat()
    check("sem internet continua na sala", [m.top.event.count(), m.top.party.id], [0, "p1"])
    m.offline = false

    answer("heartbeat", { error: "not_member" })
    answer("join", snapshot(invalid, [ana], other))
    beat()
    check("volta sozinha", [sentTo("watch_party_join")[0].body.p_code, m.top.party.id], ["ABC234", "p1"])
    answer("heartbeat", { message: "party_ended" }, 400)
    beat()
    check("sala terminou", [m.top.event.kind, m.top.party.count(), m.room], ["ended", 0, invalid])

    ' Servidor sem perfis: tenta de novo sem o campo.
    reset()
    signIn()
    m.replies = [{ path: "watch_party_join", badId: "p_profile_index", code: 200, json: snapshot(invalid, [ana], media) }]
    runOrder({ id: 4, action: "join", code: "ABC234" })
    check("erro sem nome", m.top.event.name, "network")
    answer("join", { code: "PGRST202" }, 404)
    runOrder({ id: 5, action: "join", code: "ABC234" })
    tries = sentTo("watch_party_join")
    check("sem o perfil", tries[tries.count() - 1].body.DoesExist("p_profile_index"), false)

    ' Sair da conta fecha a sala daqui.
    answer("join", snapshot(invalid, [ana], media))
    runOrder({ id: 6, action: "join", code: "ABC234" })
    clearAccount()
    beat()
    check("sem conta, sem sala", m.room, invalid)
    print "fim"
end sub
