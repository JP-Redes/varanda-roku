' Notas de vários sites pelo MDBList, com a chave gratuita da própria pessoa.

function fetchRatings(kind as string, id as string) as object
    key = toText(storeRead("mdblist", ""))
    if key = "" or not CreateObject("roRegex", "^tt\d+$", "").IsMatch(id) or (kind <> "movie" and kind <> "series") then return { text: "" }
    saved = cacheRead("ratings|" + id)
    if saved <> invalid then return saved.value
    path = "movie"
    if kind = "series" then path = "show"
    json = getJson("https://api.mdblist.com/imdb/" + path + "/" + id + "?apikey=" + key.EncodeUriComponent(), 8000)
    if not isMap(json) then return { text: "" }
    result = { text: ratingsText(json.ratings) }
    cacheWrite("ratings|" + id, result, 604800)
    return result
end function

' O IMDb fica de fora: já aparece ao lado da estrela.
function ratingsText(list as dynamic) as string
    names = [["tomatoes", "Rotten Tomatoes", "%"], ["popcorn", txt("Público"), "%"], ["metacritic", "Metacritic", ""], ["letterboxd", "Letterboxd", ""], ["trakt", "Trakt", "%"], ["myanimelist", "MyAnimeList", ""]]
    values = {}
    for each entry in asList(list)
        if isMap(entry) then values[toText(entry.source)] = toText(entry.value)
    end for
    parts = []
    for each name in names
        value = toText(values[name[0]])
        if value <> "" and value <> "0" and parts.count() < 5 then parts.push(name[1] + " " + value.Replace(".", decimalMark()) + name[2])
    end for
    return joinText(parts, "     ")
end function

function connectMdblist(key as string) as string
    if not CreateObject("roRegex", "^[A-Za-z0-9]{10,64}$", "").IsMatch(key) then return "denied"
    reply = sendRequest("GET", "https://api.mdblist.com/user?apikey=" + key)
    if reply.code = 0 or reply.code >= 500 then return "offline"
    if reply.code <> 200 then return "denied"
    if not storeWrite("mdblist", key) then return "full"
    return "active"
end function
