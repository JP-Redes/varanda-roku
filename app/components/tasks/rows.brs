' As fileiras do Início, na ordem e com as escolhas da pessoa (store.brs: homeTune).

' [{ key, name, from, shown, own, catalog | collection | list }]. own: o que apareceria sem nenhuma escolha.
function homeLines(manifests as object) as object
    counts = {}
    rows = []
    for each manifest in manifests
        for each catalog in manifest.catalogs
            if not catalog.needsExtra and not catalog.hidden then
                own = true
                ' O servidor da pessoa não toma a vaga dos catálogos dos addons.
                if not isPersonal(manifest.url) then own = inSection("home", catalog.type, counts)
                rows.push({ key: rowKey([manifest.url, catalog.type, catalog.id]), name: rowName(catalog), from: manifest.name, own: own, catalog: catalog, manifest: manifest })
            end if
        end for
    end for
    lines = []
    later = []
    ' As coleções fixadas abrem o Início; as outras entram depois da segunda fileira.
    for each collection in savedCollections()
        line = { key: rowKey(["colecao", toText(collection.id), collection.title]), name: collection.title, from: txt("Coleção"), own: true, collection: collection }
        if collection.pinned then lines.push(line) else later.push(line)
    end for
    if historyAccount("trakt") <> invalid then lines.push({ key: "querover", name: txt("Quero ver, do Trakt"), from: "Trakt", own: true, list: true })
    placed = 0
    for each row in rows
        if placed = 2 then
            lines.append(later)
            later = []
        end if
        lines.push(row)
        if row.own then placed = placed + 1
    end for
    lines.append(later)
    tune = homeTune()
    for each line in lines
        line.shown = homeShows(tune, line.key, line.own)
    end for
    return orderLines(lines, tune.order)
end function

function rowName(catalog as object) as string
    return plainText(catalog.name) + txt(" em ") + midSentence(typeLabel(catalog.type), appLanguage())
end function

' O que a tela de organizar mostra.
function homeChoices() as object
    list = []
    for each line in homeLines(loadManifests())
        list.push({ key: line.key, name: line.name, from: line.from, own: line.own, shown: line.shown })
    end for
    return { list: list }
end function
