' Comentários do Trakt sobre um título, os mais curtidos primeiro. Basta a chave do app da pessoa.

function fetchComments(meta as object) as object
    path = "/movies/"
    if meta.type <> "movie" then path = "/shows/"
    json = traktRead(path + meta.id.EncodeUriComponent() + "/comments/likes?limit=40")
    return { ok: isArray(json), list: slimComments(json) }
end function

function slimComments(json as dynamic) as object
    list = []
    for each entry in asList(json)
        text = ""
        if isMap(entry) then text = plainText(toText(entry.comment).Replace(Chr(13), "")).Trim()
        if text <> "" then
            name = ""
            if isMap(entry.user) then name = toText(entry.user.name, toText(entry.user.username))
            ' Muita gente marca só o trecho que conta a história.
            spoiler = entry.spoiler = true or Instr(1, LCase(text), "[spoiler]") > 0
            text = CreateObject("roRegex", "\[/?spoiler\]", "i").ReplaceAll(text, "")
            rating = 0
            if isMap(entry.user_stats) then rating = toInt(entry.user_stats.rating)
            list.push({ name: plainText(name), text: text, spoiler: spoiler, likes: toInt(entry.likes), rating: rating, date: toText(entry.created_at) })
        end if
    end for
    return list
end function
