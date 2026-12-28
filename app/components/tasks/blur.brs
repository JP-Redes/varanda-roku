' Desfoca uma imagem sem usar a placa de vídeo: desenhar em roBitmap dentro de uma Task às vezes sai vazio.
' Lê amostras da capa, resume em 24 x 14 cores e amplia com B-spline cúbica, que já é o desfoque.
' O PNG de 128 x 72 fica tão suave que a TV o estica até a tela inteira sem mostrar blocos.
function blurImage(uri as string) as object
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(uri)
    digest = CreateObject("roEVPDigest")
    digest.Setup("md5")
    name = digest.Process(bytes)
    path = "tmp:/desfoque_" + name + ".png"
    files = CreateObject("roFileSystem")
    if files.Exists(path) then return { uri: uri, file: path }
    source = "tmp:/origem_" + name
    if not downloadTo(uri, source, 8000, 12000000) then
        files.Delete(source)
        return { uri: uri, file: "" }
    end if
    picture = CreateObject("roBitmap", source)
    files.Delete(source)
    if picture = invalid then return { uri: uri, file: "" }
    colors = summarize(picture, 24, 14)
    picture = invalid
    if colors = invalid then return { uri: uri, file: "" }
    if not writePng(path, enlarge(colors, 24, 14, 128, 72), 128, 72) then return { uri: uri, file: "" }
    ' Guarda só os desfoques mais recentes: tmp:/ ocupa memória.
    for each entry in files.GetDirectoryListing("tmp:/")
        if Left(entry, 9) = "desfoque_" and "tmp:/" + entry <> path and entry <> m.global.blur.keep then files.Delete("tmp:/" + entry)
    end for
    m.global.blur = { uri: uri, file: path, keep: "desfoque_" + name + ".png" }
    return { uri: uri, file: path }
end function

' Média das cores em uma grade, com 4 x 4 amostras por célula e a imagem cortada em 16:9.
function summarize(picture as object, columns as integer, rows as integer) as dynamic
    width = picture.GetWidth()
    height = picture.GetHeight()
    cut = Int(width * 9 / 16)
    if cut > height then cut = height
    top = Int((height - cut) / 2)
    out = []
    for row = 0 to rows - 1
        sums = []
        for i = 0 to columns * 3 - 1
            sums[i] = 0
        end for
        for part = 0 to 3
            y = top + Int((row + (part + 0.5) / 4) * cut / rows)
            line = picture.GetByteArray(0, y, width, 1)
            if line = invalid or line.Count() < width * 4 then return invalid
            for sample = 0 to columns * 4 - 1
                from = Int((sample + 0.5) * width / (columns * 4)) * 4
                cell = Int(sample / 4) * 3
                sums[cell] += line[from]
                sums[cell + 1] += line[from + 1]
                sums[cell + 2] += line[from + 2]
            end for
        end for
        for i = 0 to columns * 3 - 1
            sums[i] = sums[i] / 16
        end for
        out.push(sums)
    end for
    return out
end function

' Para cada posição de saída, as quatro células vizinhas e o peso de cada uma.
function splineWeights(count as integer, size as integer) as object
    out = []
    for i = 0 to size - 1
        place = (i + 0.5) * count / size - 0.5
        base = Int(place)
        t = place - base
        cells = []
        for k = -1 to 2
            cell = base + k
            if cell < 0 then cell = 0
            if cell > count - 1 then cell = count - 1
            cells.push(cell)
        end for
        s = 1 - t
        out.push({ a: cells[0], b: cells[1], c: cells[2], d: cells[3]
            wa: s * s * s / 6, wb: (3 * t * t * t - 6 * t * t + 4) / 6, wc: (3 * s * s * s - 6 * s * s + 4) / 6, wd: t * t * t / 6 })
    end for
    return out
end function

' Linhas de um PNG sem compressão: um byte de filtro (0) e as cores em RGB.
function enlarge(colors as object, columns as integer, rows as integer, width as integer, height as integer) as object
    across = splineWeights(columns, width)
    wide = []
    for each line in colors
        out = []
        for each p in across
            a = p.a * 3
            b = p.b * 3
            c = p.c * 3
            d = p.d * 3
            for channel = 0 to 2
                out.push(line[a + channel] * p.wa + line[b + channel] * p.wb + line[c + channel] * p.wc + line[d + channel] * p.wd)
            end for
        end for
        wide.push(out)
    end for
    data = CreateObject("roByteArray")
    last = width * 3 - 1
    for each p in splineWeights(rows, height)
        a = wide[p.a]
        b = wide[p.b]
        c = wide[p.c]
        d = wide[p.d]
        wa = p.wa
        wb = p.wb
        wc = p.wc
        wd = p.wd
        data.push(0)
        for i = 0 to last
            data.push(Int(a[i] * wa + b[i] * wb + c[i] * wc + d[i] * wd + 0.5))
        end for
    end for
    return data
end function

function writePng(path as string, data as object, width as integer, height as integer) as boolean
    m.crcTable = []
    for n = 0 to 255
        c = n
        for k = 0 to 7
            if (c and 1) = 1 then c = bitXor(&hEDB88320, c >> 1) else c = c >> 1
        end for
        m.crcTable.push(c)
    end for
    file = CreateObject("roByteArray")
    file.FromHexString("89504E470D0A1A0A")
    header = CreateObject("roByteArray")
    pushInteger(header, width)
    pushInteger(header, height)
    for each value in [8, 2, 0, 0, 0]
        header.push(value)
    end for
    pushChunk(file, "IHDR", header)
    ' zlib com um único bloco guardado sem compressão (até 65535 bytes).
    size = data.Count()
    body = CreateObject("roByteArray")
    for each value in [&h78, 1, 1, size and 255, size >> 8, 255 - (size and 255), 255 - (size >> 8)]
        body.push(value)
    end for
    body.Append(data)
    low = 1
    high = 0
    for each value in data
        low = low + value
        if low >= 65521 then low = low - 65521
        high = high + low
        if high >= 65521 then high = high - 65521
    end for
    for each value in [high >> 8, high and 255, low >> 8, low and 255]
        body.push(value)
    end for
    pushChunk(file, "IDAT", body)
    pushChunk(file, "IEND", CreateObject("roByteArray"))
    return file.WriteFile(path)
end function

sub pushChunk(file as object, kind as string, body as object)
    pushInteger(file, body.Count())
    chunk = CreateObject("roByteArray")
    chunk.FromAsciiString(kind)
    chunk.Append(body)
    file.Append(chunk)
    table = m.crcTable
    crc = &hFFFFFFFF
    for each value in chunk
        index = (crc and 255) + value - 2 * (crc and value)
        entry = table[index]
        crc = crc >> 8
        crc = (entry or crc) - (entry and crc)
    end for
    pushInteger(file, not crc)
end sub

sub pushInteger(bytes as object, value as integer)
    bytes.push((value >> 24) and 255)
    bytes.push((value >> 16) and 255)
    bytes.push((value >> 8) and 255)
    bytes.push(value and 255)
end sub

' BrightScript não tem ou-exclusivo.
function bitXor(a as integer, b as integer) as integer
    return (a or b) - (a and b)
end function
