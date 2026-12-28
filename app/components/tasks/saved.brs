' Os vídeos que a pessoa já tem no Real-Debrid, no TorBox ou no Premiumize.
' Um item é um torrent ou uma pasta do serviço: { id, name, size, files }. files invalid = ainda não vieram.
' Um arquivo: { id, name, size, season, episode }.

' { list, service } ou { problem }
function savedItems() as object
    account = debridAccount()
    if account = invalid then return { problem: txt("Nenhum serviço conectado. Abra Ajustes e depois Serviços."), list: [] }
    if account.service = "realdebrid" then
        found = realDebridSaved(account)
    else if account.service = "torbox" then
        found = torBoxSaved(account)
    else
        found = premiumizeSaved(account)
    end if
    found.service = account.service
    if found.list = invalid then found.list = []
    print "[nuvem] "; account.service; " itens="; found.list.count()
    return found
end function

function realDebridSaved(account as object) as object
    list = []
    for page = 1 to 5
        reply = realDebrid(account, "GET", "/torrents?limit=100&page=" + page.toStr())
        ' 204 ou página além do fim: acabou.
        if reply.code = 204 or (page > 1 and not answered(reply)) then exit for
        if not answered(reply) then return { problem: realDebridProblem(reply) }
        entries = asList(reply.json)
        for each entry in entries
            if isMap(entry) and toText(entry.status) = "downloaded" then list.push({ id: toText(entry.id), name: toText(entry.filename), size: sizeText(entry.bytes), files: invalid })
        end for
        if entries.count() < 100 then exit for
    end for
    return { list: list }
end function

function torBoxSaved(account as object) as object
    list = []
    problem = invalid
    ' O TorBox guarda em três lugares: torrents, usenet e links da internet.
    for each place in ["torrents", "webdl", "usenet"]
        reply = sendRequest("GET", "https://api.torbox.app/v1/api/" + place + "/mylist?bypass_cache=true", account.token)
        if answered(reply) and isMap(reply.json) then
            for each entry in asList(reply.json.data)
                if isMap(entry) and isTrue(entry.download_present) then
                    files = []
                    for each file in asList(entry.files)
                        if isMap(file) then files.push({ id: toText(file.id), name: toText(file.name), size: file.size })
                    end for
                    files = videoFiles(files)
                    if files.count() > 0 then list.push({ id: place + "-" + toText(entry.id), name: toText(entry.name), size: sizeText(entry.size), files: files })
                end if
            end for
        else if place = "torrents" then
            problem = torBoxProblem(reply)
        end if
    end for
    if list.count() = 0 and problem <> invalid then return { problem: problem }
    return { list: list }
end function

function premiumizeSaved(account as object) as object
    json = premiumize(account, "GET", "/item/listall", "").json
    if not isMap(json) then return { problem: debridDown("Premiumize") }
    if toText(json.status) <> "success" then
        if toText(json.code) = "authentication_failed" then return { problem: debridDenied("Premiumize") }
        return { problem: debridDown("Premiumize") }
    end if
    list = []
    folders = {}
    for each entry in asList(json.files)
        if isMap(entry) and toText(entry.id) <> "" then
            files = videoFiles([{ id: toText(entry.id), name: toText(entry.name), size: entry.size }])
            folder = ""
            path = toText(entry.path)
            cut = path.Split("/")
            if cut.count() > 1 then
                cut.pop()
                folder = cut.join("/")
            end if
            if files.count() = 1 then
                if folder <> "" and folders[folder] <> invalid then
                    folders[folder].files.push(files[0])
                else
                    item = { id: files[0].id, name: files[0].name, size: files[0].size, files: files }
                    list.push(item)
                    if folder <> "" then folders[folder] = item
                end if
            end if
        end if
    end for
    ' Uma pasta com vários vídeos aparece com o nome dela.
    for each folder in folders
        item = folders[folder]
        if item.files.count() > 1 then
            cut = folder.Split("/")
            item.name = cut[cut.count() - 1]
            item.size = ""
            item.files.SortBy("order")
        end if
    end for
    return { list: list }
end function

' Só os vídeos, em ordem de episódio e depois de nome, com o tamanho já escrito.
function videoFiles(files as object) as object
    list = []
    for each file in files
        if isVideoName(file.name) then
            cut = file.name.Split("/")
            name = cut[cut.count() - 1]
            code = episodeInName(name)
            order = ("000000" + (code.season * 1000 + code.episode).toStr())
            if code.episode = 0 then order = "999999"
            list.push({ id: file.id, name: name, size: sizeText(file.size), season: code.season, episode: code.episode, order: Right(order, 6) + LCase(name) })
        end if
    end for
    list.SortBy("order")
    return list
end function

' { files } ou { problem }. O Real-Debrid só conta os arquivos de um item por vez.
function savedFiles(item as object) as object
    if item.files <> invalid then return { files: item.files }
    account = debridAccount()
    if account = invalid or account.service <> "realdebrid" then return { problem: txt("Nenhum serviço conectado. Abra Ajustes e depois Serviços."), files: [] }
    reply = realDebrid(account, "GET", "/torrents/info/" + item.id)
    if not answered(reply) or not isMap(reply.json) then return { problem: realDebridProblem(reply), files: [] }
    chosen = []
    for each file in realDebridFiles(reply.json)
        if file.selected then chosen.push(file)
    end for
    return { files: videoFiles(chosen) }
end function

' O endereço de um arquivo guardado: { url, name } ou { problem }.
function openSaved(saved as object) as object
    account = debridAccount()
    if account = invalid or account.service <> saved.service then return { problem: txt("Este vídeo está no ") + debridName(saved.service) + txt(", que não está conectado a esta TV.") }
    debridStatus(txt("Abrindo no ") + debridName(account.service))
    if account.service = "realdebrid" then
        reply = realDebrid(account, "GET", "/torrents/info/" + saved.item)
        if not answered(reply) or not isMap(reply.json) then return { problem: realDebridProblem(reply) }
        opened = realDebridLink(account, reply.json, { filename: saved.name })
    else if account.service = "torbox" then
        cut = saved.item.Split("-")
        names = { torrents: "torrent_id", webdl: "web_id", usenet: "usenet_id" }
        if cut.count() <> 2 or names[cut[0]] = invalid then return wrongFile()
        reply = sendRequest("GET", "https://api.torbox.app/v1/api/" + cut[0] + "/requestdl?token=" + account.token.EncodeUriComponent() + "&" + names[cut[0]] + "=" + cut[1] + "&file_id=" + saved.file, account.token)
        if not isMap(reply.json) or not isText(reply.json.data) then return { problem: torBoxProblem(reply) }
        opened = { url: toText(reply.json.data), name: saved.name }
    else
        json = premiumize(account, "GET", "/item/details?id=" + saved.file.EncodeUriComponent(), "").json
        if not isMap(json) then return { problem: debridDown("Premiumize") }
        opened = { url: toText(json.link), name: saved.name }
    end if
    if opened.problem = invalid and (not hasPrefix(opened.url, "https://") or isLocalUrl(opened.url)) then return { problem: txt("O serviço não devolveu um link válido. Tente de novo.") }
    return opened
end function
