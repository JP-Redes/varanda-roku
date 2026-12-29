' Avançar e voltar no vídeo, e o tamanho das imagens antes de abrir.
sub main()
    film = 7200
    check("toques seguidos crescem", [tapJump(10, 1, film), tapJump(10, 2, film), tapJump(10, 3, film)], [10, 20, 30])
    check("para tras tambem", [tapJump(-10, 1, film), tapJump(-10, 4, film)], [-10, -40])
    check("ate o teto", [tapJump(10, 50, film), tapJump(10, 50, 1440), tapJump(10, 50, 120)], [120, 70, 10])
    check("teclas de avanco comecam maiores", [tapJump(30, 1, film), tapJump(30, 2, film), tapJump(30, 2, 120)], [30, 60, 30])

    check("segurar comeca devagar", [holdJump(10, 1, film), holdJump(-10, 1, film)], [10, -10])
    check("segurar acelera", holdJump(10, 10, film) > 3 * holdJump(10, 1, film), true)
    check("teto pela duracao", [holdJump(10, 99, film), holdJump(-10, 99, film), holdJump(10, 99, 1440), holdJump(10, 99, 60)], [120, -120, 24, 10])
    ' Uma batida a cada 0,22 s: do começo ao meio.
    for each duration in [film, 1440]
        at = 0
        beats = 0
        while at < duration / 2
            beats = beats + 1
            at = at + holdJump(10, beats, duration)
        end while
        check("meio do video em ate 10 segundos: " + duration.toStr(), beats * 0.22 < 10, true)
    end for

    check("png", sizeOf("89504E470D0A1A0A0000000D4948445200000780000004380802000000AAAA"), [1920, 1080])
    check("png gigante", fitsMemory(readSize(hexBytes("89504E470D0A1A0A0000000D49484452000186A0000186A00802000000AAAA"))), false)
    check("gif", sizeOf("474946383961200310" + "02" + zeros(20)), [800, 528])
    ' APP0 de 16 bytes antes do SOF2.
    check("jpeg", sizeOf("FFD8FFE00010" + zeros(14) + "FFC20011080438078003" + zeros(12)), [1920, 1080])
    check("jpeg sem tamanho", sizeOf("FFD8FFE00010" + zeros(40)), [0, 0])
    check("webp", sizeOf("524946460000000057454250565038580A00000000000000" + "7F0700" + "370400" + zeros(4)), [1920, 1080])
    check("desconhecido", sizeOf(zeros(40)), [0, 0])
    check("o que cabe", [fitsMemory({ w: 3840, h: 2160 }), fitsMemory({ w: 2000, h: 3000 }), fitsMemory({ w: 5000, h: 100 }), fitsMemory({ w: 4000, h: 4000 }), fitsMemory({ w: 0, h: 0 })], [true, true, false, false, false])
    print "fim"
end sub

function hexBytes(text as string) as object
    bytes = CreateObject("roByteArray")
    bytes.FromHexString(text)
    return bytes
end function

function zeros(count as integer) as string
    return String(count * 2, "0")
end function

function sizeOf(text as string) as object
    size = readSize(hexBytes(text))
    return [size.w, size.h]
end function
