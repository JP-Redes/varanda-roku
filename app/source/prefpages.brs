' O que aparece em cada página de Ajustes (PrefsView).

' icon: app/images/it_<nome>.png. Item sem "choices" liga e desliga. choices: [[valor, nome]].
function prefPage(page as string) as object
    if page = "legendas" then return captionPage()
    if page = "aovivo" then return livePage()
    if page = "inicio" then return homePage()
    if page = "idioma" then return languagePage()
    return playerPage()
end function

function languagePage() as object
    choices = [["", txt("Automático, o da TV")]]
    choices.append(appLanguages())
    item = { key: "language", icon: "idioma", name: txt("Idioma"), choices: choices, about: txt("O app recomeça no idioma escolhido.") }
    return { title: txt("Idioma"), about: txt("O app recomeça no idioma escolhido."), groups: [{ title: "", items: [item] }] }
end function

function captionPage() as object
    audio = [["", txt("Como vier no vídeo")], ["original", txt("Original do título")]]
    audio.append(languageChoices())
    second = [["", txt("Nenhum")], ["original", txt("Original do título")]]
    second.append(languageChoices())
    captions = [["", txt("Como estiver na TV")], ["off", txt("Sem legenda")]]
    captions.append(languageChoices())
    other = [["", txt("Nenhum")]]
    other.append(languageChoices())
    return { title: txt("Áudio e legendas"), about: txt("Valem para todos os vídeos. No player, o botão de legendas troca só o vídeo aberto."), groups: [
        { title: txt("Idioma"), items: [
            { key: "audio1", icon: "som", name: txt("Áudio preferido"), choices: audio, about: txt("O app troca para este idioma quando o vídeo traz mais de um áudio.") }
            { key: "audio2", icon: "som", name: txt("Segunda opção de áudio"), choices: second, about: txt("Usada quando o vídeo não tem o áudio preferido.") }
            { key: "sub1", icon: "legendas", name: txt("Legenda preferida"), choices: captions, about: txt("O app liga esta legenda sozinho quando ela existe.") }
            { key: "sub2", icon: "legendas", name: txt("Segunda opção de legenda"), choices: other, about: txt("Usada quando não há legenda no idioma preferido.") }
            { key: "forced", icon: "idioma", name: txt("Só o que é estrangeiro"), about: txt("Com o áudio já no idioma da legenda, mostra apenas as falas em outra língua, se o vídeo trouxer essa legenda.") }
            { key: "openSubs", icon: "buscar", name: txt("Buscar no OpenSubtitles"), about: txt("Procura legendas lá mesmo sem o addon instalado. Não precisa de conta.") }
        ] }
        { title: txt("Aparência da legenda"), items: [
            { key: "capSize", icon: "tamanho", name: txt("Tamanho"), choices: captionSizes(), about: captionNote() }
            { key: "capColor", icon: "cor", name: txt("Cor"), choices: [["", txt("Branca")], ["amarela", txt("Amarela")], ["cinza", txt("Cinza")], ["azul", txt("Azul-clara")]], about: captionNote() }
            { key: "capBack", icon: "fundo", name: txt("Fundo"), choices: [["", txt("Padrão da TV")], ["nenhum", txt("Nenhum")], ["meio", txt("Meio transparente")], ["preto", txt("Preto")]], about: captionNote() }
            { key: "capEdge", icon: "contorno", name: txt("Contorno"), choices: [["", txt("Padrão da TV")], ["contorno", txt("Em volta")], ["sombra", txt("Sombra")], ["nenhum", txt("Nenhum")]], about: captionNote() }
            { key: "capHeight", icon: "altura", name: txt("Altura na tela"), choices: captionHeights(), about: captionNote() }
        ] }
    ] }
end function

function captionNote() as string
    return txt("Tudo no padrão, a TV desenha a legenda com as opções dela. Mudou algo, o app passa a desenhar as legendas dos addons. Nas que já vêm dentro do vídeo, a altura não muda.")
end function

function playerPage() as object
    return { title: txt("Durante o vídeo"), about: txt("O que o player faz sozinho."), groups: [
        { title: txt("Pular sozinho"), items: [
            { key: "skipIntro", icon: "avancar", name: txt("Abertura"), about: txt("Pula a abertura assim que ela começa. Volte o vídeo para ver: o app não pula duas vezes.") }
            { key: "skipRecap", icon: "voltar", name: txt("Resumo do episódio anterior"), about: txt("Pula o resumo assim que ele começa. Volte o vídeo para ver: o app não pula duas vezes.") }
            { key: "skipCredits", icon: "creditos", name: txt("Créditos"), about: txt("Nos créditos finais, abre o próximo episódio depois de 5 segundos. Voltar cancela.") }
        ] }
        { title: txt("Começo e fim"), items: [
            { key: "still", icon: "pergunta", name: txt("Perguntar se ainda está assistindo"), choices: [["0", txt("Nunca")], ["2", txt("A cada 2 episódios")], ["3", txt("A cada 3 episódios")], ["4", txt("A cada 4 episódios")], ["6", txt("A cada 6 episódios")]], about: txt("Conta os episódios que abriram sozinhos, sem ninguém tocar no controle.") }
            { key: "after", icon: "estrela", name: txt("Sugestões no fim"), about: txt("Quando não há próximo episódio, mostra títulos parecidos em vez de só fechar o player.") }
            { key: "advice", icon: "aviso", name: txt("Classificação e avisos no começo"), about: txt("Mostra por alguns segundos a idade indicada e o motivo: violência, linguagem, drogas.") }
        ] }
        { title: txt("Trakt e Simkl"), items: [
            { key: "watching", icon: "olho", name: txt("Mostrar o que estou assistindo"), about: txt("Avisa o Trakt e o Simkl quando você começa, pausa e volta a assistir. Quem vê o seu perfil nesses sites também vê o título. Conecte a conta em Serviços.") }
        ] }
    ] }
end function

' Item com "action": quem resolve é a tela (PrefsView).
function livePage() as object
    pinBadge = txt("Sem PIN")
    if hasLivePin() then pinBadge = txt("Ligado")
    tune = liveTune()
    gone = tune.hidden.count() + tune.groupsHidden.count()
    changed = tune.first.count() + tune.groupsFirst.count() + tune.names.count() + tune.groupNames.count()
    return { title: txt("TV ao vivo"), about: txt("Na tela da TV ao vivo, a tecla * abre as opções do canal ou do grupo em foco."), groups: [
        { title: txt("Canais"), items: [
            { key: "livePreview", icon: "olho", name: txt("Prévia do canal"), about: txt("Mostra o canal em foco, sem som, no alto da tela. Se o seu provedor aceita uma conexão só, deixe desligado.") }
            { key: "liveRetry", icon: "repetir", name: txt("Reconectar sozinho"), about: txt("Se o canal cair, o app tenta abrir de novo até 5 vezes.") }
        ] }
        { title: txt("Proteção"), items: [
            { key: "livePin", icon: "cadeado", action: "pin", badge: pinBadge, name: txt("PIN para canais adultos"), about: txt("Os grupos adultos somem de Todos, da busca e dos vistos há pouco até alguém digitar o PIN. Outros grupos também podem ser protegidos, pela tecla *.") }
        ] }
        { title: txt("Organização"), items: [
            { key: "liveHidden", icon: "escondido", action: "unhide", badge: gone.toStr(), name: txt("Mostrar o que foi escondido"), about: txt("Traz de volta todos os canais e grupos escondidos.") }
            { key: "liveOrder", icon: "ordem", action: "unsort", badge: changed.toStr(), name: txt("Voltar à ordem e aos nomes da lista"), about: txt("Desfaz as mudanças de lugar e de nome dos canais e dos grupos.") }
        ] }
    ] }
end function

function homePage() as object
    return { title: txt("Início e aparência"), about: txt("Valem para todos os perfis desta TV."), groups: [
        { title: txt("Início"), items: [
            { key: "homeRows", icon: "fileiras", action: "rows", badge: "", name: txt("Fileiras do Início"), about: txt("Escolha quais catálogos e coleções aparecem e em que ordem.") }
            { key: "posterTrailer", icon: "filme", name: txt("Trailer do título em foco"), choices: [["", txt("Desligado")], ["mudo", txt("Sem som")], ["som", txt("Com som")]], about: txt("Parado alguns segundos sobre um título, o trailer toca no fundo. Só quando há o arquivo dele: de um addon ou do seu Jellyfin, Emby ou Plex. Em TVs mais simples pode pesar.") }
        ] }
        { title: txt("De outros aparelhos"), items: [
            { key: "continueFrom", icon: "relogio", name: txt("Continuar assistindo também de"), choices: [["", txt("Só da conta Nuvio e desta TV")], ["trakt", "Trakt"], ["simkl", "Simkl"], ["mdblist", "MDBList"]], about: txt("Traz o que você deixou pela metade em outros apps ligados ao site. Conecte a conta antes, em Serviços.") }
            { key: "libraryFrom", icon: "biblioteca", name: txt("Biblioteca também de"), choices: [["", txt("Só da conta Nuvio e desta TV")], ["trakt", "Trakt"], ["mdblist", "MDBList"]], about: txt("Mostra na Biblioteca a lista “quero ver” e a coleção do site. Conecte a conta antes, em Serviços.") }
        ] }
        { title: txt("Página do título"), items: [
            { key: "spoilers", icon: "escondido", name: txt("Esconder spoilers"), about: txt("Nos episódios que você ainda não viu, a imagem fica borrada e o nome e a sinopse não aparecem.") }
        ] }
        { title: txt("Aparência"), items: [
            { key: "accent", icon: "cor", name: txt("Cor de destaque"), choices: accentChoices(), about: txt("Pinta o que está em foco e as barras de progresso. Da logo: foco branco e luz âmbar.") }
            { key: "ambient", icon: "lua", name: txt("Modo ambiente"), choices: [["", txt("Desligado")], ["3", txt("Depois de 3 minutos")], ["5", txt("Depois de 5 minutos")], ["10", txt("Depois de 10 minutos")]], about: txt("Sem ninguém tocar no controle, mostra imagens dos títulos e a hora. O protetor de tela da Roku pode entrar antes: o tempo dele fica nas configurações da TV.") }
        ] }
        { title: txt("Abertura"), items: [
            { key: "rememberProfile", icon: "perfil", name: txt("Entrar no último perfil"), about: txt("O app abre direto no perfil usado por último, sem perguntar quem vai assistir. Perfil com PIN continua pedindo.") }
        ] }
    ] }
end function
