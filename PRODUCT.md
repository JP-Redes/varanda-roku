# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

O valor acima é só o mais próximo que o esquema permite. O produto principal é um app nativo de Roku TV, em BrightScript e SceneGraph, sem HTML nem CSS. As superfícies web de verdade são as páginas abertas pelo celular (`app/web/addon.html`) e o painel do Varanda Servidor (`servidor/src/painel.html`). O Servidor também tem janela própria no Windows e app Android.

## Users

**Principal:** quem já usa Stremio ou Nuvio e quer a mesma experiência na Roku TV. Conhece addons, fontes e serviços de debrid. Usa o app no sofá, a distância, com o controle remoto, para achar um título, escolher a fonte e continuar de onde parou.

## Product Purpose

O Varanda é um cliente para Roku, escrito do zero e inspirado no NuvioTV. Usa addons compatíveis com o Stremio e pode sincronizar com a conta Nuvio. Reúne catálogos, detalhes, fontes, legendas, perfis e progresso na TV.

Não hospeda, vende nem indica conteúdo: tudo vem dos addons e serviços que a pessoa escolhe.

Métrica de sucesso: ainda não definida.

## Positioning

A experiência Nuvio na Roku: addons do Stremio, perfis e progresso sincronizados com a conta Nuvio, em um app feito do zero para a plataforma. Quando duas ideias competirem, esta pesa mais do que reunir muitos serviços ou do que simplificar para iniciantes.

## Operating Context

- **Controle remoto:** setas, OK, Voltar, `*`, avançar e retroceder. Não há ponteiro nem toque na TV, e o foco precisa estar sempre visível.
- **Celular ou computador como apoio:** login por QR code e configuração de addons e serviços pela rede local, com confirmação na TV.
- **Varanda Servidor (opcional):** computador Windows ou celular Android da casa que baixa torrents e envia o vídeo para a TV.
- **Instalação:** pelo modo desenvolvedor da Roku. O app não está na loja, e a atualização é manual.

## Capabilities and Constraints

**Funções:** Início, Filmes, Séries, Explorar, Buscar, Biblioteca, TV ao vivo com guia, página do título, escolha de fonte manual ou automática, player com troca de episódio e pulo de abertura, Assistir junto, perfis, addons, serviços opcionais (Jellyfin, Emby, Plex, Real-Debrid, TorBox, Premiumize, Trakt, Simkl, MDBList).

**Limites da Roku:**
- Não há filtro de desfoque: a capa desfocada é preparada antes, em segundo plano.
- Rede e disco só em Task; qualquer espera na thread de desenho congela a tela.
- São 32 KB de armazenamento permanente por app.
- HEVC, AV1, DTS e TrueHD dependem do modelo.
- A captura de tela não mostra o vídeo.
- Emojis são removidos dos textos, porque a Roku não tem fonte para eles.

**Regras do código:**
- O app declara interface em `fhd`. A TV dos testes de cada versão (AOC 43S5195, Roku OS 16) desenha a interface em 720p. O app também funcionou na AOC 40S5045 e na Philco P58CRA, segundo a comunidade.
- Tamanhos de letra seguem uma escala fechada: 27, 30, 36, 54, 75 e 96. `tests/run.js` recusa outros.
- Texto de tela passa por `txt("…")`, com o português como chave. Os testes falham se faltar um dos 10 arquivos de `app/lang`.
- Telas e player só podem ser conferidos em uma TV.

**Vocabulário em uso:** addon, fonte, catálogo, fileira, perfil, Continuar assistindo, Assistir junto, Varanda Servidor.

## Brand Commitments

**Fixo:** o nome Varanda, o símbolo (um V branco com uma luz âmbar em cima, que deitado vira o sinal de tocar) e os arquivos em `marca/`, gerados por `tools/make_images.py`.

**Em uso, mas não marcado como fixo:** fundo quase preto e azulado, cinzas neutros e a cor vinda das capas; foco e botão principal em branco, que a pessoa pode trocar em **Cor de destaque**; âmbar só para a luz do símbolo, o código da TV, chaves ligadas e velocidade; Outfit no nome e nos títulos do Varanda Servidor e Figtree no resto. Na espera, a luz quica e o V vira o sinal de tocar. Um refinamento deve preservar isso; uma reformulação pedida pode mudar.

**Independência:** projeto sem vínculo com a Nuvio, a Roku ou o TMDB. Nenhuma tela pode sugerir que é oficial.

## Evidence on Hand

- Capturas reais em `docs/imagens/`, com filmes abertos da Blender Foundation e canais, pessoas e sala inventados. Seguem a CC BY-SA 3.0.
- Medições em `docs/wiki/Desempenho.md`, de um só modelo de TV, comparando as versões 0.4 e 0.5.
- Documentação de uso, limites e privacidade em `docs/wiki/`.

O repositório não traz depoimentos, número de usuários nem imprensa: não inventar. Serviços pagos, Emby e Plex foram testados só com respostas simuladas.

## Product Principles

1. **Nuvio primeiro.** Quem vem do Stremio ou do Nuvio deve reconhecer os conceitos sem reaprender.
2. **Fluidez antes de efeito.** Em TV simples, um recurso visual que trava a navegação não entra.
3. **A Roku manda na forma.** Desenhar para o controle remoto e para os limites da plataforma, não copiar telas de celular ou web.
4. **Dizer o limite.** Quando a TV, a fonte ou um serviço não consegue algo, o app avisa com clareza.

## Accessibility & Inclusion

Nenhum padrão formal foi definido. Hoje o app da TV oferece 11 idiomas, e o Varanda Servidor, português, inglês e espanhol. O app escolhe letra clara ou escura conforme a luminosidade do fundo.
