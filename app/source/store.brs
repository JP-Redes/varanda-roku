' Persistência no registro da Roku. O limite é de 32 KB por app, por isso as listas têm teto.
function storeRead(key as string, fallback as dynamic) as dynamic
    section = CreateObject("roRegistrySection", "varanda")
    if not section.Exists(key) then return fallback
    value = ParseJson(section.Read(key), "i")
    if value = invalid then return fallback
    return value
end function

function storeWrite(key as string, value as dynamic) as boolean
    text = FormatJson(value)
    if writeRaw(key, text) then return true
    ' Memória cheia: abre espaço com o que a conta devolve depois e tenta mais uma vez.
    print "[memoria] cheia ao gravar "; key
    freeSpace(key)
    return writeRaw(key, text)
end function

function writeRaw(key as string, text as string) as boolean
    section = CreateObject("roRegistrySection", "varanda")
    if not section.Write(key, text) then return false
    return section.Flush()
end function

sub freeSpace(keep as string)
    if keep <> "watched" then writeRaw("watched", FormatJson(trimWatched(storeRead("watched", {}), 2000)))
    if keep <> "library" then writeRaw("library", FormatJson(firstOf(storeRead("library", []), 15)))
    if keep <> "progress" then writeRaw("progress", FormatJson(firstOf(storeRead("progress", []), 10)))
end sub

function firstOf(list as object, limit as integer) as object
    out = []
    for each entry in list
        if out.count() < limit then out.push(entry)
    end for
    return out
end function

sub storeDelete(key as string)
    section = CreateObject("roRegistrySection", "varanda")
    section.Delete(key)
    section.Flush()
end sub

function signedIn() as boolean
    return storeRead("session", invalid) <> invalid
end function

' Perfil em uso, a partir da última lista recebida da conta.
function currentProfile() as dynamic
    active = toInt(storeRead("session", {}).profile, 1)
    for each profile in storeRead("profiles", [])
        if profile.id = active then return profile
    end for
    return invalid
end function

function compactVideo(video as object) as object
    return { id: video.id, season: toInt(video.season), episode: toInt(video.episode), title: toText(video.title) }
end function

' Dados do perfil em uso. Os addons adicionados nesta TV ficam: são guardados por perfil.
sub clearLocal()
    for each key in ["progress", "library", "watched", "outbox", "addons", "sources"]
        storeDelete(key)
    end for
    for each entry in queueList()
        queueForget(entry)
    end for
end sub

' Tudo o que pertence à conta: usado ao sair e quando outra pessoa entra.
sub clearAccount()
    clearLocal()
    for each key in ["session", "profiles", "own", "ownAddons", "owner", "collectionsMark"]
        storeDelete(key)
    end for
end sub

' Trakt e Simkl são de cada perfil: não podem receber o que outra pessoa assiste. As chaves dos aplicativos ficam.
sub clearHistory()
    for each key in ["trakt", "simkl", "traktQueue", "simklQueue"]
        storeDelete(key)
    end for
end sub

' Vídeos do servidor Jellyfin da casa e os guardados em um serviço pago: ficam nesta TV e nunca vão para a conta.
function isPrivateId(id as string) as boolean
    return Left(id, 3) = "jf:" or Left(id, 6) = "cloud:"
end function

' Como a conta identifica o ponto de um filme ou episódio.
function progressKey(id as string, video as object) as string
    if toInt(video.episode) <= 0 then return id
    return id + "_s" + toInt(video.season).toStr() + "e" + toInt(video.episode).toStr()
end function

' ---- Fila de envio para a conta ----
' Sobrevive a quedas de rede e ao fechamento do app. Cada item tem a própria chave: a tela pode
' gravar um item novo enquanto a sincronização apaga outro, sem um desfazer o do outro.

function queueSection() as object
    return CreateObject("roRegistrySection", "varanda_fila")
end function

sub enqueue(key as string, item as object)
    if not signedIn() then return
    if item.meta <> invalid and isPrivateId(item.meta.id) then return
    if toInt(item.at) <= 0 then item.at = nowSeconds()
    ' Só a biblioteca precisa do pôster; nos outros itens ele apenas ocuparia espaço.
    if item.meta <> invalid and item.kind <> "libraryAdd" then item.meta = { id: item.meta.id, type: item.meta.type, name: item.meta.name }
    section = queueSection()
    section.Write(key.EncodeUriComponent(), FormatJson(item))
    section.Flush()
    trimQueue(10000)
end sub

' [{key, raw, item}]
function queueList() as object
    section = queueSection()
    old = storeRead("outbox", invalid)
    if old <> invalid then
        ' Formato da versão 0.6: a fila inteira em um texto só.
        for each key in old
            if not section.Exists(key.EncodeUriComponent()) then section.Write(key.EncodeUriComponent(), FormatJson(old[key]))
        end for
        section.Flush()
        storeDelete("outbox")
    end if
    list = []
    for each name in section.GetKeyList()
        raw = section.Read(name)
        item = ParseJson(raw, "i")
        if isMap(item) then list.push({ key: name.DecodeUriComponent(), raw: raw, item: item, at: toInt(item.at) })
    end for
    return list
end function

' Só mexe no item se ele não mudou desde a leitura; uma versão nova segue na fila.
function queueUnchanged(entry as object) as boolean
    section = queueSection()
    name = entry.key.EncodeUriComponent()
    return section.Exists(name) and section.Read(name) = entry.raw
end function

sub queueForget(entry as object)
    if not queueUnchanged(entry) then return
    section = queueSection()
    section.Delete(entry.key.EncodeUriComponent())
    section.Flush()
end sub

' Item que a conta recusa: depois de três tentativas ele sai, para não prender os outros.
sub queueRefused(entry as object)
    if not queueUnchanged(entry) then return
    entry.item.tries = toInt(entry.item.tries) + 1
    if entry.item.tries >= 3 then
        print "[conta] item recusado tres vezes, descartado: "; entry.item.kind
        queueForget(entry)
        return
    end if
    section = queueSection()
    section.Write(entry.key.EncodeUriComponent(), FormatJson(entry.item))
    section.Flush()
end sub

' Muito tempo sem internet: os itens mais antigos dão lugar aos novos.
sub trimQueue(limit as integer)
    list = queueList()
    list.SortBy("at", "r")
    size = 0
    for each entry in list
        size = size + Len(entry.raw) + Len(entry.key)
        if size > limit then queueForget(entry)
    end for
end sub

' Junta a lista da conta com o que mudou nesta TV e ainda não foi enviado: nesses títulos vale a TV.
function keepPending(remote as object, mine as object, prefix as string, limit as integer) as object
    pending = {}
    for each entry in queueList()
        pending[entry.key] = true
    end for
    list = []
    for each entry in mine
        if pending[prefix + entry.meta.id] = true or isPrivateId(entry.meta.id) then
            if entry.at = invalid then entry.at = nowSeconds()
            list.push(entry)
        end if
    end for
    for each entry in remote
        if pending[prefix + entry.meta.id] <> true then list.push(entry)
    end for
    list.SortBy("at", "r")
    return firstOf(list, limit)
end function

sub queueProgress(entry as object)
    enqueue("p:" + entry.meta.id, { kind: "progress", meta: entry.meta, video: entry.video, position: entry.position, duration: entry.duration, at: entry.at })
end sub

sub queueLibrary(meta as object, added as boolean, at = 0 as integer)
    kind = "libraryDel"
    if added then kind = "libraryAdd"
    enqueue("l:" + meta.id, { kind: kind, meta: compactMeta(meta), at: at })
end sub

' ---- Addons ----

function loadAddons() as object
    list = storeRead("addons", invalid)
    if list <> invalid then return list
    return withAddons(["https://v3-cinemeta.strem.io", "https://opensubtitles-v3.strem.io"], ownAddons())
end function

function withAddons(list as object, extra as object) as object
    known = {}
    for each url in list
        known[LCase(url)] = true
    end for
    for each url in extra
        if known[LCase(url)] = invalid then list.push(url)
        known[LCase(url)] = true
    end for
    return list
end function

' Addons adicionados só nesta TV, por perfil: {"1": [urls]}. "0" guarda os de antes de entrar na conta.
function ownSlot() as string
    session = storeRead("session", invalid)
    if session = invalid then return "0"
    return toInt(session.profile, 1).toStr()
end function

function ownMap() as object
    all = storeRead("own", {})
    old = storeRead("ownAddons", invalid)
    if old <> invalid then
        ' Formato da versão 0.6: uma lista só, do perfil em uso.
        all[ownSlot()] = withAddons(asList(all[ownSlot()]), old)
        if storeWrite("own", all) then storeDelete("ownAddons")
    end if
    return all
end function

function ownAddons(slot = "" as string) as object
    if slot = "" then slot = ownSlot()
    return asList(ownMap()[slot])
end function

function saveOwn(slot as string, list as object) as boolean
    all = ownMap()
    all[slot] = list
    return storeWrite("own", all)
end function

' O que foi adicionado antes do login passa para o primeiro perfil escolhido.
sub adoptOwn(slot as string)
    loose = ownAddons("0")
    if loose.count() = 0 then return
    if saveOwn(slot, withAddons(ownAddons(slot), loose)) then saveOwn("0", [])
end sub

function addAddon(url as string) as boolean
    list = loadAddons()
    for each entry in list
        if LCase(entry) = LCase(url) then return true
    end for
    list.push(url)
    if not saveOwn(ownSlot(), withAddons(ownAddons(), [url])) then return false
    return storeWrite("addons", list)
end function

function removeAddon(url as string) as boolean
    kept = withoutUrl(loadAddons(), url)
    saveOwn(ownSlot(), withoutUrl(ownAddons(), url))
    return storeWrite("addons", kept)
end function

function withoutUrl(list as object, url as string) as object
    kept = []
    for each entry in list
        if LCase(entry) <> LCase(url) then kept.push(entry)
    end for
    return kept
end function

' ---- Títulos ----

function compactMeta(meta as object) as object
    return { id: meta.id, type: meta.type, name: meta.name, poster: toText(meta.poster), year: toText(meta.year) }
end function

function withoutMeta(list as object, id as string) as object
    kept = []
    for each entry in list
        if entry.meta.id <> id then kept.push(entry)
    end for
    return kept
end function

function putFirst(entry as object, list as object, limit as integer) as object
    out = [entry]
    for each other in list
        if out.count() < limit then out.push(other)
    end for
    return out
end function

function inLibrary(id as string) as boolean
    for each entry in storeRead("library", [])
        if entry.meta.id = id then return true
    end for
    return false
end function

function toggleLibrary(meta as object) as boolean
    list = storeRead("library", [])
    if inLibrary(meta.id) then
        storeWrite("library", withoutMeta(list, meta.id))
        queueLibrary(meta, false)
        return false
    end if
    queueLibrary(meta, true)
    return storeWrite("library", putFirst({ meta: compactMeta(meta), at: nowSeconds() }, list, 40))
end function

' Continuar assistindo: uma entrada por título, a mais recente primeiro.
function loadProgress() as object
    return storeRead("progress", [])
end function

function findProgress(id as string) as dynamic
    for each entry in loadProgress()
        if entry.meta.id = id then return entry
    end for
    return invalid
end function

sub dropProgress(id as string)
    storeWrite("progress", withoutMeta(loadProgress(), id))
end sub

sub saveProgress(meta as object, video as object, position as integer, duration as integer)
    entry = { meta: compactMeta(meta), video: compactVideo(video), position: position, duration: duration, at: nowSeconds() }
    storeWrite("progress", putFirst(entry, withoutMeta(loadProgress(), meta.id), 24))
    queueProgress(entry)
end sub

' A última fonte de cada título, para voltar a ela: [{ id, addon, name, group }].
sub rememberSource(id as string, stream as object)
    list = [{ id: id, addon: stream.addon, name: Left(stream.name, 60), group: Left(stream.bingeGroup, 80) }]
    for each entry in asList(storeRead("sources", []))
        if entry.id <> id and list.count() < 12 then list.push(entry)
    end for
    storeWrite("sources", list)
end sub

function lastSource(id as string) as dynamic
    for each entry in asList(storeRead("sources", []))
        if entry.id = id then return entry
    end for
    return invalid
end function

' Episódios vistos: {idDaSerie: "segundos|1:1|1:2|"}. Os segundos são da última vez que a série mudou.
function watchedMarks(id as string) as string
    return toText(storeRead("watched", {})[id])
end function

function episodeMark(video as object) as string
    return "|" + toInt(video.season).toStr() + ":" + toInt(video.episode).toStr() + "|"
end function

function isWatched(marks as string, video as object) as boolean
    return Instr(1, marks, episodeMark(video)) > 0
end function

function marksTime(marks as string) as integer
    at = Instr(1, marks, "|")
    if at < 2 then return 0
    return Left(marks, at - 1).toInt()
end function

' Acrescenta o episódio e atualiza a data da série.
function addMark(marks as string, video as object, at as integer) as string
    newest = marksTime(marks)
    if at > newest then newest = at
    list = "|"
    if Instr(1, marks, "|") > 0 then list = Mid(marks, Instr(1, marks, "|"))
    if not isWatched(list, video) then list = list + Mid(episodeMark(video), 2)
    return newest.toStr() + list
end function

' Respeita o limite do registro da Roku: ficam as séries vistas por último.
function trimWatched(all as object, limit as integer) as object
    order = []
    for each id in all
        order.push({ id: id, at: marksTime(all[id]) })
    end for
    order.SortBy("at", "r")
    kept = {}
    size = 0
    for each entry in order
        cost = Len(all[entry.id]) + Len(entry.id) + 6
        if size + cost < limit then
            kept[entry.id] = all[entry.id]
            size = size + cost
        end if
    end for
    return kept
end function

sub markWatched(id as string, video as object)
    marks = watchedMarks(id)
    if isWatched(marks, video) then return
    all = storeRead("watched", {})
    all[id] = addMark(marks, video, nowSeconds())
    storeWrite("watched", trimWatched(all, 8000))
end sub

' ---- Início ----

' O que muda as fileiras: o perfil, os addons, os serviços e as coleções.
function homeSignature() as string
    text = ownSlot() + FormatJson(loadAddons()) + toText(storeRead("collectionsMark", {})[ownSlot()])
    account = storeRead("jellyfin", invalid)
    if account <> invalid then text = text + toText(account.url) + toText(account.user)
    if isMap(storeRead("trakt", {})[ownSlot()]) then text = text + "trakt"
    return text + toText(storeRead("collectionsUrl", ""))
end function
