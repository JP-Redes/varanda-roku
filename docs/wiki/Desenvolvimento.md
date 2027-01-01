# Desenvolvimento

## Preparar

- Python 3 para instalar na TV
- Node.js para a verificação e os testes do código
- Uma Roku com o [modo desenvolvedor](Instalação) ligado

## Comandos

    npm ci --ignore-scripts                                # preparar, uma vez
    npm run lint                                           # verificar
    npm test                                               # testar
    python tools/deploy.py                                 # instalar
    python tools/deploy.py --log 20                        # instalar e ver o console
    python tools/deploy.py --shot tela.jpg                 # capturar a tela
    python tools/deploy.py --package varanda.zip           # só empacotar

O endereço e a senha da TV vêm das variáveis `ROKU_HOST` e `ROKU_DEV_PASSWORD`. Não os coloque em arquivos do projeto.

## VS Code

A pasta `.vscode` já vem configurada para a extensão [BrightScript Language](https://marketplace.visualstudio.com/items?itemName=RokuCommunity.brightscript).

1. Defina as variáveis de ambiente `ROKU_HOST` e `ROKU_DEV_PASSWORD` e reabra o VS Code.
2. Na TV, em **Configurações > Sistema > Configurações avançadas do sistema > Controle por aplicativos móveis**, escolha **Ativado** ou **Permissivo**. Sem isso, o depurador e o Resource Monitor não funcionam. Volte para **Limitado** quando terminar: fora do Limitado, outros aparelhos da rede podem conseguir ler o que o app guarda.
3. Aperte **F5**. O app é instalado, e os pontos de parada, as variáveis e o console aparecem no editor.

**Terminal > Executar Tarefa** traz os testes, a verificação do código e o [Roku Resource Monitor](https://developer.roku.com/dev/docs/resource-monitor), que mostra memória, CPU e quadros por segundo. Ele é instalado à parte, a partir das [ferramentas da Roku](https://devtools.web.roku.com/#rrm-tool).

## Testes

Ficam em `tests/` e rodam no computador, com o interpretador `brs-node` e a conta simulada por `tests/base.brs`. Cobrem armazenamento, regras de addons, sincronização, login, perfis, serviços, salas, traduções e a escala de tamanhos de letra. `tests/telas` abre algumas telas de verdade no simulador, sem rede. Os do Varanda Servidor rodam com `cargo test`, em `servidor/`. As outras telas e o player precisam ser conferidos em uma TV.

## Roteiro automático

`--autopilot passos.json` inclui um roteiro no pacote de teste. Ele aperta teclas e abre telas sem o controle:

    [{ "wait": 6, "key": "OK" },
     { "wait": 4, "open": "SearchView", "params": {} },
     { "wait": 2, "back": true }]

Em um diálogo, `"choose": 0` aperta o primeiro botão e `"text"` preenche o teclado antes.

Use `"dryRun": true` nos parâmetros do player para não gravar progresso. O pacote normal não tem roteiro.

## Traduções

- **App da TV:** escreva `txt("texto em português")` e inclua o texto em cada arquivo de `app/lang`. Para um idioma novo, crie o arquivo e acrescente o código em `appLanguages()`, em `app/source/util.brs`.
- **Varanda Servidor:** uma linha `português¦inglês¦espanhol` em `servidor/src/textos.txt`.

Os testes acusam texto sem tradução ou sem uso.

## Fontes e imagens

    python tools/make_fonts.py Figtree.ttf      # requer fonttools
    python tools/make_fonts.py --titulo Outfit.ttf
    python tools/make_images.py                 # requer Pillow

## Publicar uma versão

1. Mude `major_version`, `minor_version` e `build_version` em `app/manifest`.
2. Crie uma versão no GitHub com a etiqueta igual (`v0.6.0`) e o arquivo `varanda.zip`.

O app compara a etiqueta com a versão instalada e mostra as notas até a primeira linha `---`. Escreva antes dela o que mudou, em frases curtas, e depois dela o que só interessa à página do GitHub.

## Contribuir

Abra uma issue antes de mudanças grandes. Em um pull request, diga em que modelo de TV testou. O código segue a [GPL-3.0](https://github.com/JP-Redes/varanda-roku/blob/main/LICENSE).
