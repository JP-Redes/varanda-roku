' Procura versão nova nas publicações do GitHub. A Roku não deixa o app instalar a si mesmo: ele só avisa.
function checkUpdate(force as boolean) as object
    current = CreateObject("roAppInfo").GetVersion()
    saved = invalid
    if not force then saved = cacheRead("update")
    if saved <> invalid then
        found = saved.value
    else
        json = getJson("https://api.github.com/repos/JP-Redes/varanda-roku/releases/latest", 10000)
        if not isMap(json) or toText(json.tag_name) = "" then return { ok: false, newer: false, current: current }
        version = toText(json.tag_name)
        if LCase(Left(version, 1)) = "v" then version = Mid(version, 2)
        found = { version: version, notes: readableNotes(toText(json.body)) }
        cacheWrite("update", found, 21600)
    end if
    return { ok: true, newer: versionRank(found.version) > versionRank(current), current: current, version: found.version, notes: found.notes }
end function

function versionRank(version as string) as integer
    rank = 0
    parts = version.Split(".")
    for i = 0 to 2
        part = 0
        if i < parts.count() then part = Int(Val(parts[i]))
        if part > 999 then part = 999
        rank = rank * 1000 + part
    end for
    return rank
end function

' Markdown simples para texto corrido. O que vier depois de "---" é só para a página do GitHub.
function readableNotes(body as string) as string
    links = CreateObject("roRegex", "\[([^\]]+)\]\([^)]*\)", "")
    marks = CreateObject("roRegex", "\*\*|__|`", "")
    heading = CreateObject("roRegex", "^#+\s*", "")
    bullet = CreateObject("roRegex", "^[-*]\s+", "")
    out = ""
    for each raw in body.Split(Chr(10))
        line = raw.Trim()
        if Left(line, 3) = "---" then exit for
        if line <> "" then
            line = links.ReplaceAll(line, "\1")
            line = marks.ReplaceAll(line, "")
            line = heading.Replace(line, "")
            line = bullet.Replace(line, "•  ")
            if out <> "" then out = out + Chr(10)
            out = out + plainText(line)
        end if
    end for
    return Left(out, 900)
end function
