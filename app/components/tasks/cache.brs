' Cache em disco (cachefs), somente em Task. A Roku pode apagá-lo quando precisar de espaço.
function cachePath(key as string) as string
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(key)
    digest = CreateObject("roEVPDigest")
    digest.Setup("md5")
    return "cachefs:/v1_" + digest.Process(bytes)
end function

' Devolve {at, value} ou invalid. O chamador decide se a idade serve.
function cacheRead(key as string) as dynamic
    path = cachePath(key)
    if not CreateObject("roFileSystem").Exists(path) then return invalid
    entry = ParseJson(ReadAsciiFile(path), "i")
    if not isMap(entry) or entry.value = invalid or toInt(entry.until) < nowSeconds() then return invalid
    ' Arquivo de outra chave, lido por engano: melhor pedir de novo do que usar o conteúdo errado.
    if entry.key <> invalid and entry.key <> key then return invalid
    return entry
end function

sub cacheWrite(key as string, value as object, seconds as integer)
    WriteAsciiFile(cachePath(key), FormatJson({ key: key, at: nowSeconds(), until: nowSeconds() + seconds, value: value }))
end sub

function cacheAge(entry as object) as integer
    return nowSeconds() - toInt(entry.at)
end function

' Ao sair da conta: os manifestos guardados trazem a URL completa dos addons.
sub clearCache()
    files = CreateObject("roFileSystem")
    for each name in files.GetDirectoryListing("cachefs:/")
        if Left(name, 3) = "v1_" or Left(name, 5) = "guia_" then files.Delete("cachefs:/" + name)
    end for
end sub
