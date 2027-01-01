' Classificação indicativa e o motivo dela, do guia de pais do IMDb (leitura pública de api.tiffara.com).
' age: a classificação que o addon mandou, usada quando o serviço não traz a do país.
function fetchAdvice(id as string, age as string) as object
    imdb = id.Split(":")[0]
    if not CreateObject("roRegex", "^tt\d+$", "").IsMatch(imdb) then return { age: age, reasons: "" }
    saved = cacheRead("advice|" + imdb + "|" + appLanguage())
    if saved <> invalid then return saved.value
    base = "https://api.tiffara.com/titles/" + imdb
    ctx = {}
    getAll([{ url: base + "/parentsGuide", part: "guide" }, { url: base + "/certificates", part: "ages" }], 6000, keepPart, ctx)
    result = { age: ageFrom(ctx.ages, age), reasons: reasonsFrom(ctx.guide) }
    if ctx.guide <> invalid then cacheWrite("advice|" + imdb + "|" + appLanguage(), result, 2592000)
    return result
end function

sub keepPart(ctx as object, job as object, json as dynamic)
    if isMap(json) then ctx[job.part] = json
end sub

function ageFrom(json as dynamic, fallback as string) as string
    if not isMap(json) then return fallback
    countries = { pt: "BR", en: "US", es: "ES", de: "DE", fr: "FR", it: "IT", nl: "NL", pl: "PL", ro: "RO", cs: "CZ", hu: "HU" }
    for each entry in asList(json.certificates)
        if isMap(entry) and isMap(entry.country) and toText(entry.country.code) = countries[appLanguage()] and toText(entry.rating) <> "" then return toText(entry.rating)
    end for
    return fallback
end function

' Os motivos em que a maioria votou "moderado" ou "forte", os fortes primeiro; no máximo três.
function reasonsFrom(json as dynamic) as string
    if not isMap(json) then return ""
    names = { SEXUAL_CONTENT: txt("sexo e nudez"), VIOLENCE: txt("violência"), PROFANITY: txt("linguagem imprópria"), ALCOHOL_DRUGS: txt("álcool e drogas"), FRIGHTENING_INTENSE_SCENES: txt("cenas intensas") }
    strong = []
    mild = []
    for each entry in asList(json.parentsGuide)
        if isMap(entry) and names[toText(entry.category)] <> invalid then
            best = ""
            most = 0
            for each part in asList(entry.severityBreakdowns)
                if isMap(part) and toInt(part.voteCount) > most then
                    most = toInt(part.voteCount)
                    best = toText(part.severityLevel)
                end if
            end for
            if best = "severe" then strong.push(names[toText(entry.category)])
            if best = "moderate" then mild.push(names[toText(entry.category)])
        end if
    end for
    strong.append(mild)
    return joinText(strong, ", ", 3)
end function
