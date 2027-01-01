' Preferências desta TV, guardadas juntas na chave "prefs". Só o que a pessoa mudou é gravado.

function prefDefaults() as object
    return {
        audio1: "", audio2: "", sub1: "", sub2: "", forced: true, openSubs: true
        capSize: "", capColor: "", capBack: "", capEdge: "", capHeight: ""
        skipIntro: false, skipRecap: false, skipCredits: false, still: "4", after: true, advice: true, watching: true
        livePreview: false, liveRetry: true
        spoilers: false, posterTrailer: "", accent: "", ambient: "", rememberProfile: false, continueFrom: "", libraryFrom: ""
    }
end function

function pref(key as string) as dynamic
    saved = storeRead("prefs", {})
    if saved[key] <> invalid then return saved[key]
    return prefDefaults()[key]
end function

function setPref(key as string, value as dynamic) as boolean
    saved = storeRead("prefs", {})
    saved.Delete(key)
    if FormatJson(value) <> FormatJson(prefDefaults()[key]) then saved[key] = value
    return storeWrite("prefs", saved)
end function

' ---- Aparência ----

' Tons claros: a letra escura precisa ser lida por cima deles.
function accentChoices() as object
    return [["", txt("Da logo")], ["0x6FC3FFFF", txt("Azul")], ["0x6FDC94FF", txt("Verde")], ["0xFF9CC2FF", txt("Rosa")], ["0xC2ADFFFF", txt("Lilás")], ["0xFF8F82FF", txt("Vermelho")], ["0xFFD166FF", txt("Amarelo")]]
end function

' O nome de um episódio; com os spoilers escondidos, só o número até ele ser visto.
function episodeTitle(video as object, seen as boolean) as string
    if seen or pref("spoilers") <> true or toInt(video.episode) = 0 then return toText(video.title)
    return txt("Episódio ") + toInt(video.episode).toStr()
end function

function captionSizes() as object
    return [["", txt("Padrão")], ["pequena", txt("Pequena")], ["media", txt("Média")], ["grande", txt("Grande")]]
end function

function captionHeights() as object
    return [["", txt("Padrão")], ["alta", txt("Mais alta")], ["meio", txt("Bem mais alta")], ["topo", txt("No alto")]]
end function

function choiceName(item as object) as string
    if item.action <> invalid then return item.badge
    value = pref(item.key)
    if item.choices = invalid then
        if value = true then return txt("Ligado")
        return txt("Desligado")
    end if
    for each choice in item.choices
        if choice[0] = toText(value) then return choice[1]
    end for
    return item.choices[0][1]
end function

' ---- Idiomas de áudio e legenda ----

function languageChoices() as object
    out = []
    for each code in ["por", "eng", "spa", "fre", "ger", "ita", "jpn", "kor", "chi", "rus", "pol", "dut", "rum", "cze", "hun", "tur", "ara"]
        out.push([code, languageName(code)])
    end for
    return out
end function

function languageName(code as string) as string
    names = {
        por: "Português", pt: "Português", pob: "Português (Brasil)", "pt-br": "Português (Brasil)", eng: "Inglês", en: "Inglês"
        spa: "Espanhol", es: "Espanhol", "es-419": "Espanhol (América Latina)", jpn: "Japonês", ja: "Japonês", fre: "Francês", fra: "Francês", fr: "Francês"
        ger: "Alemão", deu: "Alemão", de: "Alemão", ita: "Italiano", it: "Italiano", kor: "Coreano", ko: "Coreano"
        chi: "Chinês", zho: "Chinês", zh: "Chinês", rus: "Russo", ru: "Russo", ara: "Árabe", ar: "Árabe", hin: "Hindi", hi: "Hindi"
        tur: "Turco", tr: "Turco", pol: "Polonês", pl: "Polonês", dut: "Holandês", nld: "Holandês", nl: "Holandês"
        swe: "Sueco", sv: "Sueco", nor: "Norueguês", nob: "Norueguês", no: "Norueguês", nb: "Norueguês", dan: "Dinamarquês", da: "Dinamarquês"
        fin: "Finlandês", fi: "Finlandês", gre: "Grego", ell: "Grego", el: "Grego", heb: "Hebraico", he: "Hebraico"
        hun: "Húngaro", hu: "Húngaro", cze: "Tcheco", ces: "Tcheco", cs: "Tcheco", rum: "Romeno", ron: "Romeno", ro: "Romeno"
        ukr: "Ucraniano", uk: "Ucraniano", tha: "Tailandês", th: "Tailandês", vie: "Vietnamita", vi: "Vietnamita", ind: "Indonésio", id: "Indonésio"
        bul: "Búlgaro", bg: "Búlgaro", hrv: "Croata", hr: "Croata", srp: "Sérvio", sr: "Sérvio", slo: "Eslovaco", slk: "Eslovaco", sk: "Eslovaco"
        cat: "Catalão", ca: "Catalão", may: "Malaio", msa: "Malaio", ms: "Malaio", fil: "Filipino", tgl: "Filipino"
    }
    key = LCase(code)
    if names[key] <> invalid then return txt(names[key])
    ' "en-US" vale como "en".
    base = key.Split("-")[0]
    if base <> invalid and names[base] <> invalid then return txt(names[base])
    if key = "" or key = "und" then return txt("Idioma não informado")
    return code
end function

' Cada idioma chega com vários códigos: "pt-BR", "pob" e "por" viram "por".
function langKey(code as string) as string
    key = LCase(code).Split("-")[0]
    if key = invalid then return ""
    same = {
        pt: "por", pob: "por", en: "eng", es: "spa", spl: "spa", fr: "fre", fra: "fre", de: "ger", deu: "ger", it: "ita", ja: "jpn", ko: "kor"
        zh: "chi", zho: "chi", ru: "rus", pl: "pol", nl: "dut", nld: "dut", ro: "rum", ron: "rum", cs: "cze", ces: "cze", hu: "hun", tr: "tur", ar: "ara"
    }
    if same[key] <> invalid then return same[key]
    return key
end function

' O áudio que atende às preferências; invalid deixa o que está tocando. tracks: [{ Track, Language, Name }].
function chooseAudio(tracks as object, first as string, second as string, own as string) as dynamic
    extra = CreateObject("roRegex", "coment|commentary|descri[pç]|narra|visual impair", "i")
    for each want in [first, second]
        for each track in tracks
            name = toText(track.Name)
            if want <> "" and not extra.IsMatch(name) then
                key = langKey(toText(track.Language))
                if want = key then return track
                ' O original é o que se diz original ou o primeiro que não é a dublagem do idioma do app.
                if want = "original" and (Instr(1, LCase(name), "original") > 0 or (key <> "" and key <> "und" and key <> own)) then return track
            end if
        end for
    end for
    return invalid
end function

' Devolve { track } para ligar, { off: true } para desligar ou {} para não mexer. voice: o idioma do áudio que toca.
function chooseCaption(tracks as object, first as string, second as string, onlyForced as boolean, voice as string) as object
    if first = "" then return {}
    if first = "off" then return { off: true }
    forced = CreateObject("roRegex", "forced|forçad|forzad", "i")
    ' Quem já entende o áudio só precisa do que é dito em outra língua.
    if onlyForced and langKey(voice) = first then
        for each track in tracks
            if langKey(toText(track.Language)) = first and forced.IsMatch(toText(track.Description)) then return { track: track }
        end for
        return { off: true }
    end if
    for each want in [first, second]
        for each track in tracks
            if want <> "" and langKey(toText(track.Language)) = want and not forced.IsMatch(toText(track.Description)) then return { track: track }
        end for
    end for
    return {}
end function

' Os idiomas de legenda que vale a pena trazer dos addons, na ordem de quem assiste.
function captionLanguages() as object
    out = []
    for each code in [pref("sub1"), pref("sub2"), langKey(appLanguage()), "por", "eng", "spa"]
        known = code = "" or code = "off"
        for each other in out
            if other = code then known = true
        end for
        if not known then out.push(code)
    end for
    return out
end function

' ---- Legenda desenhada pelo app ----

function ownCaptionStyle() as boolean
    for each key in ["capSize", "capColor", "capBack", "capEdge", "capHeight"]
        if toText(pref(key)) <> "" then return true
    end for
    return false
end function

function captionStyle() as object
    sizes = { pequena: 36, media: 54, grande: 75 }
    colors = { amarela: "0xFFE066FF", cinza: "0xC8CBD2FF", azul: "0x9FD8FFFF" }
    backs = { nenhum: 0.0, meio: 0.55, preto: 1.0 }
    floors = { alta: 885, meio: 765, topo: 0 }
    style = { size: 54, color: "0xFFFFFFFF", back: 0.0, edge: "contorno", floor: 1005 }
    if sizes[pref("capSize")] <> invalid then style.size = sizes[pref("capSize")]
    if colors[pref("capColor")] <> invalid then style.color = colors[pref("capColor")]
    if backs[pref("capBack")] <> invalid then style.back = backs[pref("capBack")]
    if toText(pref("capEdge")) <> "" then style.edge = pref("capEdge")
    if floors[pref("capHeight")] <> invalid then style.floor = floors[pref("capHeight")]
    return style
end function

' As mesmas escolhas com os nomes que a Roku usa, para as legendas que vêm dentro do vídeo.
function rokuCaptionStyle() as object
    out = {}
    sizes = { pequena: "Small", media: "Medium", grande: "Large" }
    colors = { amarela: "Yellow", cinza: "White", azul: "Cyan" }
    backs = { nenhum: "Off", meio: "50%", preto: "100%" }
    edges = { contorno: "Uniform", sombra: "Drop shadow (right)", nenhum: "None" }
    if sizes[pref("capSize")] <> invalid then out["Text/Size"] = sizes[pref("capSize")]
    if colors[pref("capColor")] <> invalid then out["Text/Color"] = colors[pref("capColor")]
    if edges[pref("capEdge")] <> invalid then out["Text/Effect"] = edges[pref("capEdge")]
    if backs[pref("capBack")] <> invalid then
        out["Background/Color"] = "Black"
        out["Background/Opacity"] = backs[pref("capBack")]
    end if
    return out
end function

' Lê SRT e WebVTT. Devolve [{ a, b, t }]: começo e fim em segundos e o texto, na ordem do tempo.
function readCues(text as string) as object
    cues = []
    span = CreateObject("roRegex", "((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})\s*-->\s*((?:\d+:)?\d{1,2}:\d{2}[.,]\d{1,3})", "")
    marks = CreateObject("roRegex", "<[^>]*>|\{\\[^}]*\}", "")
    cue = invalid
    for each line in text.Replace(Chr(13), "").Split(Chr(10))
        found = []
        if Instr(1, line, "-->") > 0 then found = span.Match(line)
        if found.count() = 3 then
            addCue(cues, cue)
            cue = { a: cueSeconds(found[1]), b: cueSeconds(found[2]), t: "" }
        else if cue <> invalid then
            line = marks.ReplaceAll(line, "").Trim()
            if line = "" then
                ' A linha vazia encerra a fala: o que vem depois é o número da próxima.
                addCue(cues, cue)
                cue = invalid
            else
                if cue.t <> "" then cue.t = cue.t + Chr(10)
                cue.t = cue.t + line
            end if
        end if
    end for
    addCue(cues, cue)
    cues.SortBy("a")
    return cues
end function

sub addCue(cues as object, cue as dynamic)
    if cue = invalid or cue.t = "" or cue.b <= cue.a then return
    cue.t = cue.t.Replace("&amp;", "&").Replace("&lt;", "<").Replace("&gt;", ">").Replace("&nbsp;", " ").Replace("&quot;", Chr(34))
    cues.push(cue)
end sub

function cueSeconds(text as string) as float
    parts = text.Replace(",", ".").Split(":")
    total = 0.0
    for each part in parts
        total = total * 60 + Val(part)
    end for
    return total
end function

' A fala em "seconds"; from é onde a última busca parou, para não recomeçar do zero a cada quarto de segundo.
function cueAt(cues as object, seconds as float, from as integer) as integer
    at = from
    if at < 0 or at >= cues.count() then at = 0
    if at < cues.count() and cues[at].a > seconds then at = 0
    while at < cues.count() and cues[at].b <= seconds
        at = at + 1
    end while
    return at
end function

function delayText(seconds as float) as string
    if Abs(seconds) < 0.05 then return txt("No tempo do arquivo")
    tenths = Int(Abs(seconds) * 10 + 0.5)
    amount = (tenths \ 10).toStr() + decimalMark() + (tenths mod 10).toStr() + " s"
    if seconds < 0 then return amount + txt(" antes")
    return amount + txt(" depois")
end function
