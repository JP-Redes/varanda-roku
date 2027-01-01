' O trailer dentro do app. Só toca aqui o que tem arquivo: o link direto de um addon ou o trailer guardado no servidor
' da pessoa. O YouTube não entrega os dele a outros apps, e esses abrem no app YouTube.

function findTrailer(meta as object, clip as string) as object
    if clip <> "" then return { id: meta.id, url: clip, format: toText(formatFromName(clip), "mp4") }
    for each account in serverAccounts()
        found = serverTrailer(account, meta)
        if found.url <> "" then return { id: meta.id, url: found.url, format: found.format }
    end for
    return { id: meta.id, url: "", format: "" }
end function

' Com o título em foco no Início.
function titleTrailer(meta as object) as object
    clip = ""
    if not isPrivateId(meta.id) then clip = toText(fetchDetail(withImdb(meta)).clip)
    return findTrailer(meta, clip)
end function
