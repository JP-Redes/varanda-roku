' Indicador de espera: a luz quica no V e ele gira até o play, enquanto mode = "pulse". A posição é o centro.
sub onMode()
    control = "stop"
    if m.top.mode = "pulse" then control = "start"
    m.top.findNode("dance").control = control
end sub
