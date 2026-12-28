sub prepare(copyCode as integer)
    reset()
    signIn(1)
    saveOwn("3", ["https://so-tv.com"])
    saveOwn("2", ["https://resto-de-perfil-apagado.com"])
    m.replies = [
        { path: "sync_pull_profiles", code: 200, json: [{ profile_index: 1, name: "Ana", uses_primary_addons: false }, { profile_index: 3, name: "Bia", uses_primary_addons: false }, { profile_index: 4, name: "Caio", uses_primary_addons: true }] }
        { path: "get_sync_owner", code: 200, json: "dono" }
        { path: "profile_id=eq.3", code: 200, json: [{ url: "https://b.com/manifest.json", name: "B", enabled: false, sort_order: 4 }, { url: "https://a.com", name: invalid, enabled: true, sort_order: 9 }] }
        { path: "profile_id=eq.1", code: 200, json: [{ url: "https://principal.com", enabled: true }] }
        { path: "profile_id=eq.5", code: 200, json: [] }
        { path: "sync_push_addons", code: copyCode, json: invalid }
    ]
end sub

function draft(source as integer) as object
    return { id: 0, name: "Novo", color: "#fff", avatarId: "", usesPrimary: true, changedAvatar: true, importFrom: source }
end function

sub main()
    prepare(204)
    check("cria com copia", saveProfile(draft(3)).ok, true)
    sent = sentTo("sync_push_addons")
    check("um envio", sent.count(), 1)
    check("perfil novo", sent[0].body.p_profile_id, 2)
    check("ordem, nome e situacao", sent[0].body.p_addons, [{ url: "https://b.com/manifest.json", sort_order: 0, enabled: false, name: "B" }, { url: "https://a.com", sort_order: 1, enabled: true }])
    check("addons so da TV copiados", ownAddons("2"), ["https://so-tv.com"])
    check("origem intacta", ownAddons("3"), ["https://so-tv.com"])
    made = sentTo("sync_push_profiles")[0].body.p_profiles
    check("nao usa os do principal", [made.count(), made[3].uses_primary_addons], [4, false])

    prepare(204)
    saveProfile(draft(4))
    check("origem que usa o principal", sentTo("sync_push_addons")[0].body.p_addons[0].url, "https://principal.com")

    prepare(204)
    saveProfile(draft(0))
    check("sem copia nao envia addons", sentTo("sync_push_addons").count(), 0)
    check("nao herda de perfil apagado", ownAddons("2"), [])

    prepare(500)
    result = saveProfile(draft(3))
    check("falha na copia devolve o perfil", [result.ok, result.id], [false, 2])

    prepare(204)
    check("origem vazia", saveProfile(draft(5)).ok, false)
    check("origem vazia nao cria perfil", sentTo("sync_push_profiles").count(), 0)
    print "fim"
end sub
