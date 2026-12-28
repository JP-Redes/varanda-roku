' Gerador de QR Code: modo byte, correção L, versões 1 a 5 (até 106 bytes), máscara 0.
' Devolve uma matriz de linhas com 1 = escuro, ou invalid se o texto não couber.
function qrMatrix(text as string) as dynamic
    bytes = CreateObject("roByteArray")
    bytes.FromAsciiString(text)
    dataSizes = [19, 34, 55, 80, 108]
    eccSizes = [7, 10, 15, 20, 26]
    version = 0
    for i = 4 to 0 step -1
        if bytes.count() + 2 <= dataSizes[i] then version = i + 1
    end for
    if version = 0 then return invalid

    capacity = dataSizes[version - 1]
    bits = []
    qrPush(bits, 4, 4)
    qrPush(bits, bytes.count(), 8)
    for each value in bytes
        qrPush(bits, value, 8)
    end for
    qrPush(bits, 0, 4)
    data = []
    for i = 0 to bits.count() - 1 step 8
        value = 0
        for j = 0 to 7
            value = value * 2 + bits[i + j]
        end for
        data.push(value)
    end for
    pad = 236
    while data.count() < capacity
        data.push(pad)
        if pad = 236 then pad = 17 else pad = 236
    end while
    data.append(qrEcc(data, eccSizes[version - 1]))

    size = 17 + 4 * version
    grid = []
    for y = 0 to size - 1
        row = []
        for x = 0 to size - 1
            row.push(-1)
        end for
        grid.push(row)
    end for
    qrFinder(grid, 0, 0)
    qrFinder(grid, size - 7, 0)
    qrFinder(grid, 0, size - 7)
    if version > 1 then
        center = size - 7
        for dy = -2 to 2
            for dx = -2 to 2
                dark = 0
                if Abs(dx) = 2 or Abs(dy) = 2 or (dx = 0 and dy = 0) then dark = 1
                grid[center + dy][center + dx] = dark
            end for
        end for
    end if
    for i = 8 to size - 9
        grid[6][i] = 1 - (i mod 2)
        grid[i][6] = 1 - (i mod 2)
    end for
    qrFormat(grid, size)

    ' Zigue-zague de baixo para cima, em pares de colunas, pulando a coluna 6.
    total = data.count() * 8
    index = 0
    upward = true
    right = size - 1
    while right > 0
        if right = 6 then right = 5
        for n = 0 to size - 1
            y = n
            if upward then y = size - 1 - n
            for x = right to right - 1 step -1
                if grid[y][x] = -1 then
                    bit = 0
                    if index < total then bit = qrBit(data[index \ 8], 7 - (index mod 8))
                    index = index + 1
                    if (x + y) mod 2 = 0 then bit = 1 - bit
                    grid[y][x] = bit
                end if
            end for
        end for
        upward = not upward
        right = right - 2
    end while
    return grid
end function

sub qrPush(bits as object, value as integer, length as integer)
    for i = length - 1 to 0 step -1
        bits.push(qrBit(value, i))
    end for
end sub

function qrBit(value as integer, position as integer) as integer
    return (value >> position) and 1
end function

' Marcador 7x7 e a borda clara ao redor.
sub qrFinder(grid as object, left as integer, top as integer)
    size = grid.count()
    for dy = -1 to 7
        for dx = -1 to 7
            x = left + dx
            y = top + dy
            if x >= 0 and y >= 0 and x < size and y < size then
                ring = Abs(dx - 3)
                if Abs(dy - 3) > ring then ring = Abs(dy - 3)
                dark = 0
                if ring <= 1 or ring = 3 then dark = 1
                grid[y][x] = dark
            end if
        end for
    end for
end sub

' Informação de formato para correção L e máscara 0, em suas duas cópias.
sub qrFormat(grid as object, size as integer)
    bits = "111011111000100"
    first = [[0, 8], [1, 8], [2, 8], [3, 8], [4, 8], [5, 8], [7, 8], [8, 8], [8, 7], [8, 5], [8, 4], [8, 3], [8, 2], [8, 1], [8, 0]]
    for i = 0 to 14
        bit = Mid(bits, i + 1, 1).toInt()
        grid[first[i][1]][first[i][0]] = bit
        if i < 7 then
            grid[size - 1 - i][8] = bit
        else
            grid[8][size - 15 + i] = bit
        end if
    end for
    grid[size - 8][8] = 1
end sub

' Reed-Solomon em GF(256), polinômio 0x11D.
function qrEcc(data as object, degree as integer) as object
    divisor = []
    for i = 1 to degree
        divisor.push(0)
    end for
    divisor[degree - 1] = 1
    root = 1
    for i = 1 to degree
        for j = 0 to degree - 1
            divisor[j] = qrMultiply(divisor[j], root)
            if j + 1 < degree then divisor[j] = qrXor(divisor[j], divisor[j + 1])
        end for
        root = qrMultiply(root, 2)
    end for
    rest = []
    for i = 1 to degree
        rest.push(0)
    end for
    for each value in data
        factor = qrXor(value, rest.shift())
        rest.push(0)
        for j = 0 to degree - 1
            rest[j] = qrXor(rest[j], qrMultiply(divisor[j], factor))
        end for
    end for
    return rest
end function

function qrXor(a as integer, b as integer) as integer
    return (a or b) - (a and b)
end function

function qrMultiply(a as integer, b as integer) as integer
    result = 0
    for i = 7 to 0 step -1
        result = result * 2
        if result > 255 then result = qrXor(result, 285)
        if qrBit(b, i) = 1 then result = qrXor(result, a)
    end for
    return result
end function

' Desenha o código em um Rectangle claro. Uma faixa por sequência de módulos escuros, para usar poucos nós.
function paintQr(paper as object, text as string, unit as integer) as boolean
    paper.removeChildrenIndex(paper.getChildCount(), 0)
    grid = qrMatrix(text)
    if grid = invalid then return false
    size = grid.count()
    paper.width = (size + 8) * unit
    paper.height = (size + 8) * unit
    for y = 0 to size - 1
        x = 0
        while x < size
            start = x
            while x < size and grid[y][x] = 1
                x = x + 1
            end while
            if x > start then
                bar = paper.createChild("Rectangle")
                bar.color = "0x000000FF"
                bar.width = (x - start) * unit
                bar.height = unit
                bar.translation = [(start + 4) * unit, (y + 4) * unit]
            else
                x = x + 1
            end if
        end while
    end for
    return true
end function
