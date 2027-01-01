' Conversões tolerantes: addons devolvem JSON com tipos variados.
function toText(value as dynamic, fallback = "" as string) as string
    if value = invalid then return fallback
    if GetInterface(value, "ifString") <> invalid then return value.trim()
    if GetInterface(value, "ifInt") <> invalid or GetInterface(value, "ifFloat") <> invalid or GetInterface(value, "ifDouble") <> invalid or GetInterface(value, "ifLongInt") <> invalid then return value.toStr().trim()
    return fallback
end function

function toInt(value as dynamic, fallback = 0 as integer) as integer
    if value = invalid then return fallback
    if GetInterface(value, "ifString") <> invalid then
        if value.trim() = "" then return fallback
        return value.toInt()
    end if
    if GetInterface(value, "ifInt") <> invalid or GetInterface(value, "ifFloat") <> invalid or GetInterface(value, "ifDouble") <> invalid or GetInterface(value, "ifLongInt") <> invalid then return Int(value)
    return fallback
end function

function isArray(value as dynamic) as boolean
    return value <> invalid and GetInterface(value, "ifArray") <> invalid
end function

function isMap(value as dynamic) as boolean
    return value <> invalid and GetInterface(value, "ifAssociativeArray") <> invalid
end function

function isText(value as dynamic) as boolean
    return value <> invalid and GetInterface(value, "ifString") <> invalid
end function

function asList(value as dynamic) as object
    if isArray(value) then return value
    if isText(value) and value <> "" then return [value]
    return []
end function

' Addons às vezes mandam "true" como texto; comparar texto com booleano derruba o app.
function isTrue(value as dynamic) as boolean
    if value <> invalid and GetInterface(value, "ifBoolean") <> invalid then return value
    return LCase(toText(value)) = "true"
end function

function isFalse(value as dynamic) as boolean
    if value <> invalid and GetInterface(value, "ifBoolean") <> invalid then return not value
    return LCase(toText(value)) = "false"
end function

function joinText(list as dynamic, separator as string, limit = 99 as integer) as string
    out = ""
    count = 0
    for each entry in asList(list)
        text = toText(entry)
        if text <> "" and count < limit then
            if out <> "" then out = out + separator
            out = out + text
            count = count + 1
        end if
    end for
    return out
end function

function hasPrefix(text as string, prefix as string) as boolean
    return LCase(Left(text, Len(prefix))) = LCase(prefix)
end function

function nowSeconds() as integer
    return CreateObject("roDateTime").AsSeconds()
end function

function nowIso() as string
    return CreateObject("roDateTime").ToISOString()
end function

function formatClock(seconds as integer) as string
    hours = seconds \ 3600
    minutes = (seconds mod 3600) \ 60
    if hours > 0 then return hours.toStr() + " h " + minutes.toStr() + " min"
    if minutes < 1 then return txt("menos de 1 min")
    return minutes.toStr() + " min"
end function

' Hora do aparelho, com "ahead" segundos somados: 21:05.
function clockAt(ahead = 0 as integer) as string
    return clockOf(nowSeconds() + ahead)
end function

function clockOf(seconds as integer) as string
    now = CreateObject("roDateTime")
    now.FromSeconds(seconds)
    now.ToLocalTime()
    minutes = now.GetMinutes().toStr()
    if Len(minutes) = 1 then minutes = "0" + minutes
    return now.GetHours().toStr() + ":" + minutes
end function

function episodeCode(video as dynamic) as string
    if not isMap(video) or toInt(video.episode) <= 0 then return ""
    return txt("T") + toInt(video.season).toStr() + " E" + toInt(video.episode).toStr()
end function

' Texto vindo de addons sem emojis nem símbolos. Bandeiras viram letras (BR) e letras "decoradas" viram comuns.
function plainText(text as string) as string
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(text)
    special = false
    for each value in bytes
        if value >= 226 then special = true
    end for
    if not special then return text
    out = CreateObject("roByteArray")
    total = bytes.count()
    i = 0
    while i < total
        b = bytes[i]
        size = 1
        keep = true
        if b >= 240 and i + 3 < total then
            size = 4
            keep = false
            code = (b and 7) * 262144 + (bytes[i + 1] and 63) * 4096 + (bytes[i + 2] and 63) * 64 + (bytes[i + 3] and 63)
            if code >= 127462 and code <= 127487 then
                out.push(65 + code - 127462)
            else if code >= 119808 and code <= 120483 then
                letter = (code - 119808) mod 52
                if letter < 26 then out.push(65 + letter) else out.push(71 + letter)
            else if code >= 120782 and code <= 120831 then
                out.push(48 + (code - 120782) mod 10)
            end if
        else if b >= 224 and i + 2 < total then
            size = 3
            second = bytes[i + 1]
            third = bytes[i + 2]
            if b = 226 then
                if second >= 134 and second <= 175 then keep = false
                if second = 128 and third = 141 then keep = false
                if second = 131 and third = 163 then keep = false
                if second = 132 and third = 185 then keep = false
            else if b = 239 and second = 184 and third = 143 then
                keep = false
            end if
        end if
        if keep then
            for j = i to i + size - 1
                out.push(bytes[j])
            end for
        end if
        i = i + size
    end while
    clean = out.ToAsciiString()
    clean = CreateObject("roRegex", "\[\s*\]|\(\s*\)", "").ReplaceAll(clean, "")
    clean = CreateObject("roRegex", "[ \t]{2,}", "").ReplaceAll(clean, " ")
    clean = CreateObject("roRegex", "[ \t]*\n\s*", "").ReplaceAll(clean, Chr(10))
    return clean.trim()
end function

' ---- Página de addons (PairTask) ----

' Só a parte antes do corpo: quem envia escolhe o corpo inteiro e poderia imitar um cabeçalho nele.
function headOf(data as string) as string
    at = Instr(1, data, Chr(13) + Chr(10) + Chr(13) + Chr(10))
    if at = 0 then return data
    return Left(data, at + 1)
end function

' Pedido feito por uma página: ela sempre traz Origin, ou chega por um nome em vez do IP da TV.
' O Varanda Servidor não faz nenhum dos dois.
function fromPage(data as string) as boolean
    head = headOf(data)
    if CreateObject("roRegex", "\n(origin|referer|sec-fetch-[a-z]+):", "i").IsMatch(head) then return true
    return not CreateObject("roRegex", "\nhost:\s*\d{1,3}(\.\d{1,3}){3}(:\d+)?\s*\r?\n", "i").IsMatch(head)
end function

' O formulário da TV veio de outra página? O navegador diz de onde em Origin; um nome no lugar do IP em Host também
' denuncia um site de fora.
function fromElsewhere(data as string) as boolean
    head = headOf(data)
    host = CreateObject("roRegex", "\nhost:\s*(\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?)\s*\r?\n", "i").Match(head)
    if host.count() < 2 then return true
    origin = CreateObject("roRegex", "\norigin:\s*(\S+)", "i").Match(head)
    if origin.count() > 1 and LCase(origin[1]) <> "http://" + host[1] then return true
    return CreateObject("roRegex", "\nsec-fetch-site:\s*(cross-site|same-site)", "i").IsMatch(head)
end function

function requestPath(data as string) as string
    parts = Left(data, 2048).Split(" ")
    if parts.count() < 2 then return ""
    return parts[1].Split("?")[0]
end function

' O QR code da TV já traz o código: /?c=123456. Só números entram na página.
function codeFromQuery(data as string) as string
    found = CreateObject("roRegex", "^GET /\?c=(\d{6}) ", "").Match(data)
    if found.count() < 2 then return ""
    return found[1]
end function

function formFields(body as string) as object
    form = {}
    for each pair in body.Split("&")
        at = Instr(1, pair, "=")
        if at > 0 then form[Left(pair, at - 1)] = Mid(pair, at + 1).Replace("+", " ").DecodeUriComponent()
    end for
    return form
end function

function escapeHtml(text as string) as string
    return text.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace(Chr(34), "&quot;").Replace("'", "&#39;").Replace("{", "&#123;")
end function

' O idioma dos textos no TMDB.
function metaLanguage() as string
    full = { pt: "pt-BR", en: "en-US", es: "es-ES", de: "de-DE", fr: "fr-FR", it: "it-IT", nl: "nl-NL", pl: "pl-PL", ro: "ro-RO", cs: "cs-CZ", hu: "hu-HU" }
    return full[appLanguage()]
end function

' O addon público que traz os textos do TMDB nesse idioma.
function metaBase() as string
    return "https://tmdb.elfhosted.com/%7B%22language%22%3A%22" + metaLanguage() + "%22%7D"
end function

' ---- Idiomas ----

' Cada um com o nome dele: quem parou em um desconhecido acha o seu. A ordem é a da tela Idioma.
function appLanguages() as object
    return [
        ["pt", "Português"], ["en", "English"], ["es", "Español"], ["de", "Deutsch"], ["fr", "Français"], ["it", "Italiano"]
        ["nl", "Nederlands"], ["pl", "Polski"], ["ro", "Română"], ["cs", "Čeština"], ["hu", "Magyar"]
    ]
end function

' O escolhido em Ajustes ou, no automático, o da TV. Sem tradução, inglês.
function appLanguage() as string
    chosen = toText(storeRead("language", ""))
    if chosen = "" then chosen = LCase(Left(CreateObject("roDeviceInfo").GetCurrentLocale(), 2))
    for each language in appLanguages()
        if language[0] = chosen then return chosen
    end for
    return "en"
end function

' O texto no idioma do app. O português do código é a chave dos arquivos em app/lang;
' o que não estiver lá aparece em português.
function txt(text as string) as string
    if m.dictionary = invalid then
        m.dictionary = {}
        language = appLanguage()
        if language <> "pt" then
            found = ParseJson(ReadAsciiFile("pkg:/lang/" + language + ".json"))
            if isMap(found) then m.dictionary = found
        end if
    end if
    said = m.dictionary[text]
    if said = invalid then return text
    return said
end function

' A data do jeito que cada idioma escreve. iso: "2026-12-31…".
function dateIn(iso as string, language as string) as string
    if Len(iso) < 10 then return iso
    day = Mid(iso, 9, 2)
    month = Mid(iso, 6, 2)
    year = Left(iso, 4)
    if language = "en" then
        months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        at = toInt(month) - 1
        if at >= 0 and at < 12 then return months[at] + " " + toInt(day).toStr() + ", " + year
    end if
    if language = "hu" then return year + ". " + month + ". " + day + "."
    marks = { de: ".", pl: ".", ro: ".", cs: ".", nl: "-" }
    mark = marks[language]
    if mark = invalid then mark = "/"
    return day + mark + month + mark + year
end function

' Uma palavra no meio da frase: minúscula, menos em alemão, que escreve os nomes com maiúscula.
function midSentence(word as string, language as string) as string
    if language = "de" then return word
    return LCase(word)
end function

function decimalMark() as string
    if appLanguage() = "en" then return "."
    return ","
end function

' ---- Avançar e voltar no vídeo ----

' Quanto o toque de número `count` anda: 10, 20, 30… O teto acompanha a duração, para um vídeo curto não acabar em
' três toques.
function tapJump(seconds as integer, count as integer, duration as integer) as integer
    most = Int(duration / 200) * 10
    if most < 10 then most = 10
    if most > 120 then most = 120
    if most < Abs(seconds) then most = Abs(seconds)
    jump = Abs(seconds) * count
    if jump > most then jump = most
    if seconds < 0 then return -jump
    return jump
end function

' Quanto o vídeo anda a cada batida com o botão apertado. Acelera 15% por vez; no teto, ele inteiro passa em uns 13
' segundos, seja um episódio ou um filme.
function holdJump(seconds as integer, turns as integer, duration as integer) as integer
    most = Int(duration / 60)
    if most < Abs(seconds) then most = Abs(seconds)
    jump = Abs(seconds)
    for i = 2 to turns
        if jump >= most then exit for
        jump = jump * 1.15
    end for
    if jump > most then jump = most
    if seconds < 0 then return -Int(jump)
    return Int(jump)
end function
