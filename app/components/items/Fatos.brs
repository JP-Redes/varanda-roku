' Nota do IMDb com estrela, seguida de ano, duração e gêneros.
sub init()
    for each id in ["star", "score", "line"]
        m[id] = m.top.findNode(id)
    end for
    m.score.font = sharedFont("strong", 30)
    m.line.font = sharedFont("strong", 30)
end sub

sub onChange()
    rated = m.top.rating <> "" and m.top.rating <> "0" and m.top.rating <> "0.0"
    m.star.visible = rated
    m.score.visible = rated
    left = 0
    if rated then
        m.score.text = m.top.rating.Replace(".", decimalMark())
        left = 39 + m.score.boundingRect().width + 30
    end if
    m.line.translation = [left, 0]
    m.line.width = m.top.width - left
    writeText(m.line, "strong", 30, m.top.text)
end sub
