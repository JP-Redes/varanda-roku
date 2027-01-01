# Arquitetura

BrightScript e SceneGraph, sem dependências externas dentro do app.

    app/
      manifest
      source/              funções compartilhadas: addons, http, registro, QR code, fontes e cores
      components/
        MainScene          pilha de telas, transições, abertura, fila de sincronização
        views/             uma tela por arquivo; todas herdam de BaseView
        items/             cartões, linhas, avatar, telas de carregamento
        tasks/             tudo o que usa rede ou disco, fora da thread de desenho
      lang/                textos nos outros 10 idiomas
      web/                 páginas que a TV mostra no celular
      fonts/  images/
    tests/                 testes que rodam no computador
    tools/                 empacotar e instalar; gerar fontes e imagens
    servidor/              servidor de torrents em Rust, para Windows e Android
    marca/                 logo e símbolo

## Regras do projeto

- **Rede e disco só em Task.** Na thread de desenho, `roUrlTransfer` nem existe e qualquer espera congela a tela.
- **Uma tela não conhece a outra.** Ela preenche o campo `nav` e a `MainScene` abre, fecha e anima.
- **Uma sincronização por vez.** Trocar de perfil segura a fila até o perfil anterior terminar de gravar.
- **Texto na tela passa por `txt("…")`.** O português é a chave; `app/lang` traz os outros idiomas, e o teste falha se faltar algum.
- **Nenhuma chave de serviço no código.** Cada pessoa cria e informa a sua.
- **Addons são dados não confiáveis.** Tudo passa por conversões tolerantes antes de chegar à tela.

## Cache

| O quê | Validade |
|---|---|
| Fileiras do início | 3 dias; renovadas em segundo plano após 30 minutos |
| Manifestos dos addons | 7 dias; renovados após 12 horas |
| Detalhes e episódios | 6 horas |
| Traduções | 14 dias |
| Tempos de abertura | 7 dias; 6 horas quando não há nenhum |
| Última versão | 6 horas |

Fica em `cachefs:/`, que a Roku pode esvaziar quando precisar.

## Desfoque

A Roku não tem filtro de desfoque, e desenhar em `roBitmap` dentro de uma Task às vezes devolve uma imagem vazia. Por isso `tasks/blur.brs` faz a conta sem a placa de vídeo:

1. Lê amostras da capa e resume tudo em 24 x 14 cores.
2. Amplia para 128 x 72 com B-spline cúbica, que já produz o desfoque.
3. Escreve o PNG byte a byte em `tmp:/`, e a TV o estica até a tela inteira.

Leva perto de 1 segundo em segundo plano. Quando a tela de fontes abre, o desfoque do vídeo já começa a ser preparado.

## Assistir junto

As salas são as do Nuvio. A Roku não abre WebSocket seguro, então a `PartyTask` pergunta à sala a cada 2,5 segundos durante o vídeo e envia as mudanças por HTTP. Cada TV calcula onde o vídeo deveria estar e salta quando a diferença passa de 2 segundos.
