sub Main()
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.setMessagePort(port)
    scene = screen.CreateScene("TestScene")
    screen.show()
    for turn = 1 to 3
        ' Espera o passo anterior terminar, e não um tempo fixo: a máquina pode estar ocupada.
        clock = CreateObject("roTimespan")
        wait(1400, port)
        while not scene.callFunc("ready", turn) and clock.TotalSeconds() < 15
            wait(200, port)
        end while
        scene.callFunc("advance", turn)
    end for
end sub
