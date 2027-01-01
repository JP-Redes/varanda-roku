' TV ao vivo do jeito da pessoa: canais e grupos escondidos, com outro nome ou em outra ordem, PIN, vistos há pouco
' e lembretes. Tudo fica só nesta TV.
' As chaves guardam maiúsculas e minúsculas: "Filmes" e "FILMES" são grupos diferentes na lista. Por isso são listas,
' e não mapas, no registro.

function liveTune() as object
    saved = storeRead("liveTune", {})
    tune = {}
    for each part in ["hidden", "names", "first", "groupsHidden", "groupNames", "groupsFirst", "locked"]
        tune[part] = asList(saved[part])
    end for
    return tune
end function

' Teto por lista: o registro da Roku inteiro tem 32 KB.
sub saveTune(tune as object)
    for each part in tune
        while tune[part].count() > 50
            tune[part].pop()
        end while
    end for
    storeWrite("liveTune", tune)
end sub

function exactMap() as object
    map = {}
    map.SetModeCaseSensitive()
    return map
end function

' ["a", "b"] vira { a: 0, b: 1 }; [["a", valor]] vira { a: valor }.
function mapOf(list as object) as object
    map = exactMap()
    for i = 0 to list.count() - 1
        if isArray(list[i]) then map[list[i][0]] = list[i][1] else map[list[i]] = i
    end for
    return map
end function

function without(list as object, key as string) as object
    kept = []
    for each entry in list
        name = entry
        if isArray(entry) then name = entry[0]
        if name <> key then kept.push(entry)
    end for
    return kept
end function

' part: a lista; value invalid só tira. O mais novo entra na frente.
sub tuneSet(part as string, key as string, value = invalid as dynamic)
    tune = liveTune()
    tune[part] = without(tune[part], key)
    if value <> invalid then
        if part = "hidden" or part = "groupsHidden" then tune[part].unshift(key) else tune[part].unshift([key, value])
    end if
    saveTune(tune)
end sub

function isAdult(group as string) as boolean
    if m.adultRule = invalid then m.adultRule = CreateObject("roRegex", "adult|xxx|\+\s?18|18\s?\+|porn|er[oó]tic|sexy ?hot|playboy", "i")
    return m.adultRule.IsMatch(group)
end function

' Grupo que pede o PIN: os que a pessoa protegeu e os adultos, menos os que ela liberou.
function groupLocked(group as string, locked as object) as boolean
    if locked[group] <> invalid then return locked[group] = true
    return isAdult(group)
end function

' Aplica as escolhas à lista. closed: há um PIN e ele ainda não foi digitado; os canais protegidos ficam em "secret".
function tuneChannels(list as object, tune as object, closed as boolean) as object
    hidden = mapOf(tune.hidden)
    names = mapOf(tune.names)
    first = mapOf(tune.first)
    groups = mapOf(tune.groupsHidden)
    locked = mapOf(tune.locked)
    secret = exactMap()
    known = exactMap()
    pinned = []
    rest = []
    for each channel in list
        group = channel.group
        if known[group] = invalid then known[group] = groupLocked(group, locked)
        if groups[group] = invalid then
            key = channelKey(channel)
            if hidden[key] = invalid then
                if closed and known[group] then
                    secret[group] = toInt(secret[group]) + 1
                else
                    if names[key] <> invalid then channel = renamed(channel, names[key])
                    if first[key] <> invalid then pinned.push({ at: first[key], channel: channel }) else rest.push(channel)
                end if
            end if
        end if
    end for
    pinned.SortBy("at")
    out = []
    for each entry in pinned
        out.push(entry.channel)
    end for
    out.append(rest)
    return { list: out, secret: secret }
end function

' O guia e as outras escolhas seguem o nome original, que fica em "given".
function renamed(channel as object, name as string) as object
    copy = {}
    copy.append(channel)
    copy.given = channel.name
    copy.name = name
    return copy
end function

function groupOrder(names as object, tune as object) as object
    first = mapOf(tune.groupsFirst)
    pinned = []
    rest = []
    for each name in names
        if first[name] <> invalid then pinned.push({ at: first[name], name: name }) else rest.push(name)
    end for
    pinned.SortBy("at")
    rest.Sort("i")
    out = []
    for each entry in pinned
        out.push(entry.name)
    end for
    out.append(rest)
    return out
end function

' Guarda a ordem do começo de uma lista: o que vem até a posição "last". Devolve false se é longe demais para guardar.
function pinOrder(part as string, keys as object, last as integer) as boolean
    if last >= 50 then return false
    tune = liveTune()
    rest = tune[part]
    front = []
    for i = 0 to last
        front.push(keys[i])
        rest = without(rest, keys[i])
    end for
    front.append(rest)
    tune[part] = front
    saveTune(tune)
    return true
end function

' O item "at" da lista em outra posição.
function moved(list as object, at as integer, target as integer) as object
    out = []
    for i = 0 to list.count() - 1
        if i <> at then out.push(list[i])
    end for
    if target < 0 then target = 0
    if target > out.count() then target = out.count()
    result = []
    for i = 0 to out.count()
        if i = target then result.push(list[at])
        if i < out.count() then result.push(out[i])
    end for
    return result
end function

' ---- PIN ----

function pinDigest(pin as string) as string
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString("varanda-aovivo:" + pin)
    digest = CreateObject("roEVPDigest")
    digest.Setup("sha256")
    return digest.Process(bytes)
end function

function hasLivePin() as boolean
    return toText(storeRead("livePin", "")) <> ""
end function

function livePinIs(pin as string) as boolean
    return hasLivePin() and storeRead("livePin", "") = pinDigest(pin)
end function

' ---- Vistos há pouco ----

sub touchRecent(channel as object)
    if hasLivePin() and groupLocked(channel.group, mapOf(liveTune().locked)) then return
    key = channelKey(channel)
    list = without(asList(storeRead("iptvRecent", [])), key)
    list.unshift(key)
    while list.count() > 15
        list.pop()
    end while
    storeWrite("iptvRecent", list)
end sub

' Os canais das chaves, na ordem delas.
function channelsByKey(channels as object, keys as object) as object
    wanted = mapOf(keys)
    found = []
    for each channel in channels
        at = wanted[channelKey(channel)]
        if at <> invalid then
            found.push({ at: at, channel: channel })
            ' O mesmo canal pode vir em duas fontes: vale a primeira.
            wanted.Delete(channelKey(channel))
        end if
    end for
    found.SortBy("at")
    out = []
    for each entry in found
        out.push(entry.channel)
    end for
    return out
end function

' ---- Lembretes ----

function reminderKey(channel as object, start as integer) as string
    return channelKey(channel) + "|" + start.toStr()
end function

function hasReminder(channel as object, start as integer) as boolean
    for each entry in asList(storeRead("reminders", []))
        if entry.key = reminderKey(channel, start) then return true
    end for
    return false
end function

' Devolve true quando o lembrete passa a existir.
function toggleReminder(channel as object, program as object) as boolean
    key = reminderKey(channel, program.start)
    kept = []
    for each entry in asList(storeRead("reminders", []))
        if entry.key <> key and entry.start > nowSeconds() - 900 then kept.push(entry)
    end for
    added = not hasReminder(channel, program.start)
    if added then kept.push({ key: key, start: program.start, title: program.title, channel: channel })
    while kept.count() > 10
        kept.shift()
    end while
    storeWrite("reminders", kept)
    return added
end function

' O lembrete da vez, um minuto antes de começar, e a lista sem ele e sem os que passaram: { due, left }.
function nextReminder(list as object, now as integer) as object
    due = invalid
    left = []
    for each entry in list
        if entry.start > now + 60 then
            left.push(entry)
        else if entry.start > now - 900 then
            if due = invalid then due = entry else left.push(entry)
        end if
    end for
    return { due: due, left: left }
end function

' ---- Queda do canal ----

' Segundos até a próxima tentativa; 0 depois da última.
function retryWait(turn as integer) as integer
    waits = [1, 3, 6, 12, 20]
    if turn < 0 or turn >= waits.count() then return 0
    return waits[turn]
end function
