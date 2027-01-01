' O próximo episódio das séries vistas há pouco, para a fileira Continuar assistindo.
function nextUp() as object
    marks = storeRead("watched", {})
    gone = storeRead("nextGone", {})
    going = {}
    for each entry in shownProgress()
        going[entry.meta.id] = true
    end for
    order = []
    since = nowSeconds() - 90 * 86400
    for each id in marks
        at = marksTime(marks[id])
        if at > since and going[id] = invalid and toInt(gone[id]) < at and not hasPrefix(id, "cloud:") then order.push({ id: id, at: at })
    end for
    order.SortBy("at", "r")
    list = []
    ' Cada série pede a lista de episódios ao addon: só as mais recentes, e o resultado fica guardado.
    for each entry in firstOf(order, 12)
        found = nextOf(entry.id, marks[entry.id])
        if found <> invalid then list.push({ meta: found.meta, video: found.video, position: 0, duration: 0, at: entry.at, up: true })
    end for
    return { slot: ownSlot(), list: list }
end function

function nextOf(id as string, marks as string) as dynamic
    key = "next1|" + id + "|" + marks + "|" + metaLanguage()
    saved = cacheRead(key)
    if saved <> invalid then
        if saved.value.video = invalid then return invalid
        return saved.value
    end if
    detail = fetchDetail({ id: id, type: "series", name: "", poster: "", year: "" })
    if not detail.ok then return invalid
    found = { meta: compactMeta(detail.meta) }
    video = nextAfter(detail.videos, marks, nowIso())
    if video <> invalid then found.video = compactVideo(video)
    ' Sem próximo hoje, um episódio novo pode estrear: olha de novo em seis horas.
    life = 21600
    if video <> invalid then life = 604800
    cacheWrite(key, found, life)
    if video = invalid then return invalid
    return found
end function
