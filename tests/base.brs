' Conta simulada: m.replies define a resposta por trecho do caminho; m.sent guarda o que o app enviou.
function cloudServer() as dynamic
    return { url: "https://conta.exemplo", key: "publica" }
end function

function cloudRequest(path as string, body as dynamic, token = "" as string) as object
    m.sent.push({ path: path, body: body, token: token })
    if m.onRequest <> invalid then m.onRequest(path)
    if m.offline = true then return { code: 0, json: invalid }
    for each reply in m.replies
        if Instr(1, path, reply.path) > 0 then
            if reply.badId <> invalid and Instr(1, FormatJson(body), reply.badId) > 0 then return { code: 400, json: invalid }
            return { code: reply.code, json: reply.json }
        end if
    end for
    return { code: 200, json: [] }
end function

sub reset()
    clearAccount()
    m.sent = []
    m.replies = []
    m.offline = false
    m.onRequest = invalid
    m.global = { syncHold: false, manifests: {} }
end sub

sub clearCache()
end sub

function fetchDetail(meta as object) as object
    return { ok: true, meta: { id: meta.id, type: meta.type, name: "Nome " + meta.id } }
end function

sub signIn(profile = 1 as integer, usesPrimary = false as boolean, valid = 3600 as integer)
    storeWrite("session", { access: tokenFor("ana"), refresh: "r1", email: "", until: nowSeconds() + valid, profile: profile, usesPrimary: usesPrimary })
end sub

function tokenFor(person as string) as string
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(FormatJson({ sub: person }))
    return "x." + bytes.ToBase64String().Replace("=", "").Replace("+", "-").Replace("/", "_") + ".y"
end function

function sentTo(part as string) as object
    found = []
    for each entry in m.sent
        if Instr(1, entry.path, part) > 0 then found.push(entry)
    end for
    return found
end function

function film(id as string) as object
    return { id: id, type: "movie", name: id, poster: "https://capa/" + id, year: "2020" }
end function

function movieVideo(id as string) as object
    return { id: id, season: 0, episode: 0, title: "" }
end function

sub check(name as string, value as dynamic, expected as dynamic)
    if FormatJson(value) = FormatJson(expected) then
        print "ok "; name
    else
        print "FALHOU "; name; ": "; FormatJson(value); " esperado "; FormatJson(expected)
    end if
end sub
