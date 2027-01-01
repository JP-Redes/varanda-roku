' Legenda de fora do vídeo que o app desenha sozinho, com o estilo e o atraso que a pessoa escolheu.
function fetchCues(url as string) as object
    path = freshPath("tmp:/legenda_")
    if not downloadTo(url, path, 12000, 3000000) then return []
    bytes = CreateObject("roByteArray")
    bytes.ReadFile(path)
    DeleteFile(path)
    return readCues(readable(bytes))
end function

' O texto do arquivo em UTF-8. Legendas antigas vêm em Windows-1252, em que cada letra acentuada é um byte só.
function readable(bytes as object) as string
    if isUtf8(bytes) then return bytes.ToAsciiString()
    out = CreateObject("roByteArray")
    ' De 0x80 a 0x9F, o que aparece em legendas: reticências, aspas, travessões e o símbolo do euro.
    marks = { "128": [226, 130, 172], "133": [226, 128, 166], "145": [226, 128, 152], "146": [226, 128, 153], "147": [226, 128, 156], "148": [226, 128, 157], "150": [226, 128, 147], "151": [226, 128, 148] }
    for each value in bytes
        if value < 128 then
            out.push(value)
        else if value < 160 then
            mark = marks[value.toStr()]
            if mark <> invalid then out.append(bytesOf(mark))
        else
            out.push(192 + value \ 64)
            out.push(128 + (value and 63))
        end if
    end for
    return out.ToAsciiString()
end function

function bytesOf(list as object) as object
    out = CreateObject("roByteArray")
    for each value in list
        out.push(value)
    end for
    return out
end function

function isUtf8(bytes as object) as boolean
    pending = 0
    for each value in bytes
        if pending > 0 then
            if value < 128 or value > 191 then return false
            pending = pending - 1
        else if value >= 240 then
            pending = 3
        else if value >= 224 then
            pending = 2
        else if value >= 194 then
            pending = 1
        else if value >= 128 then
            return false
        end if
    end for
    return true
end function
