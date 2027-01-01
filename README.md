<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="marca/logo-claro.png">
    <img src="marca/logo-escuro.png" alt="Varanda" width="320">
  </picture>
</p>

<p align="center">Seus catálogos, seus perfis e o que você parou de assistir, na sua Roku TV.</p>

<p align="center">
  <a href="https://github.com/JP-Redes/varanda-roku/releases/latest"><img src="https://img.shields.io/github/v/release/JP-Redes/varanda-roku?label=vers%C3%A3o&color=FFB547" alt="Versão"></a>
  <a href="https://github.com/JP-Redes/varanda-roku/actions/workflows/verificar.yml"><img src="https://github.com/JP-Redes/varanda-roku/actions/workflows/verificar.yml/badge.svg" alt="Verificação"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licen%C3%A7a-GPL--3.0-555" alt="Licença GPL-3.0"></a>
</p>

![Tela inicial do Varanda](docs/imagens/inicio.png)

O Varanda é um cliente para Roku, escrito do zero em BrightScript, inspirado no [NuvioTV](https://github.com/NuvioMedia/NuvioTV). Ele usa addons compatíveis com o Stremio e pode sincronizar com a sua conta Nuvio.

> [!NOTE]
> Projeto independente, sem vínculo com a Nuvio, a Roku ou o TMDB. O app não hospeda nem oferece conteúdo: tudo o que aparece vem dos addons e serviços que você escolhe.

**[Instalar](#instalar)** · **[Recursos](#recursos)** · **[Controles](#controles)** · **[Limitações](#limitações)** · **[Wiki](https://github.com/JP-Redes/varanda-roku/wiki)**

## Telas

| Detalhes | Fontes |
|---|---|
| ![Detalhes e episódios](docs/imagens/detalhes.png) | ![Lista de fontes com a qualidade de cada uma](docs/imagens/fontes.png) |
| **Player** | **Assistir junto** |
| ![Player](docs/imagens/player.png) | ![Sala com código, dentro do player](docs/imagens/assistir-junto.png) |
| **TV ao vivo** | **Guia de programação** |
| ![Canais por grupo](docs/imagens/ao-vivo.png) | ![Grade de programação dos canais](docs/imagens/guia.png) |
| **Explorar** | **Episódios sem sair do vídeo** |
| ![Catálogos por tipo e gênero](docs/imagens/explorar.png) | ![Gaveta de episódios](docs/imagens/episodios.png) |
| **Serviços** | **Perfis** |
| ![Serviços opcionais](docs/imagens/servicos.png) | ![Escolha de perfil](docs/imagens/perfis.png) |

As telas usam dados de demonstração: filmes abertos da Blender Foundation e canais, pessoas e sala inventados. Como a Roku não captura o vídeo, a cena atrás dos controles foi colocada para a foto.

## Recursos

**Assistir**
- **Início, Filmes, Séries e Explorar**, com filtro por tipo, catálogo e gênero.
- **Início do seu jeito**: escolha quais fileiras aparecem e em que ordem.
- **Continuar assistindo**, com o tempo que falta em cada título e o próximo episódio das séries. Pode trazer também o que ficou pela metade no Trakt, no Simkl ou no MDBList.
- **Assistir junto**: uma sala com código, cada um na sua TV e no mesmo ponto do vídeo.
- **Troca de episódio dentro do player** e próximo episódio automático.
- **Pular abertura, resumo e créditos**, pelo botão ou sozinho, quando a comunidade já marcou os tempos.
- **Áudio e legendas preferidos**, com tamanho, cor, fundo e altura da legenda, e busca no OpenSubtitles.
- **Escolha da fonte manual ou automática**, por qualidade e áudio. Se uma falha, o app tenta outra.
- **Buscas recentes** de cada perfil, guardadas só na TV.
- **Elenco, títulos parecidos, comentários do Trakt e trailer** na página do título. O trailer toca no próprio app quando há o arquivo dele; senão, abre no YouTube.
- **Classificação indicativa e avisos** no começo do vídeo, e **proteção contra spoilers** nos episódios não vistos.

**Conta**
- **Perfis da conta Nuvio**, com avatares e PIN. Dá para criar e editar na TV.
- **Sincronização** de addons, progresso, episódios vistos, biblioteca e coleções.
- **Login por QR code**: a senha nunca é digitada na TV.

**Serviços opcionais** ([como conectar](https://github.com/JP-Redes/varanda-roku/wiki/Serviços))
- **TV ao vivo** por lista M3U, Xtream ou addons com canais, com guia de programação, busca, favoritos, prévia do canal, PIN para canais adultos e ordem e nomes do seu jeito.
- **Jellyfin, Emby e Plex**, junto com os addons.
- **Real-Debrid, TorBox e Premiumize**: abrem torrents e mostram os vídeos já salvos na sua conta.
- **Trakt e Simkl**, para o histórico, o que você está assistindo e as suas notas, e **notas do MDBList**.
- **Torrents sem assinatura**, pelo Varanda Servidor, em um computador ou celular Android da casa.

**App**
- **11 idiomas na TV**: português, inglês, espanhol, alemão, francês, italiano, holandês, polonês, romeno, tcheco e húngaro. O Varanda Servidor tem português, inglês e espanhol.
- **Cor de destaque** e **modo ambiente**, com imagens dos títulos quando ninguém usa a TV.
- **Configuração pelo celular ou computador**, sem digitar no controle.
- **Aviso de versão nova**, com as notas e um QR code.

## Instalar

O Varanda entra pelo modo desenvolvedor, que toda Roku tem.

1. No controle, aperte **Início** 3 vezes, **Cima** 2 vezes, **Direita**, **Esquerda**, **Direita**, **Esquerda**, **Direita**. Anote o IP e crie uma senha.
2. Baixe o `varanda.zip` da [última versão](https://github.com/JP-Redes/varanda-roku/releases/latest), sem descompactar.
3. No computador, abra `http://IP-DA-TV`, entre com `rokudev` e a sua senha, envie o arquivo e clique em **Install**.

O passo a passo completo está na [wiki](https://github.com/JP-Redes/varanda-roku/wiki/Instalação).

### Varanda Servidor (opcional)

Baixe na mesma página o `varanda-servidor-instalador.exe` (Windows) ou o `varanda-servidor.apk` (Android 7 ou mais novo). Ele baixa torrents e envia o vídeo para a TV pela rede de casa. Também traz o passo a passo de cada serviço e envia a configuração para a TV. Veja [como conectar](https://github.com/JP-Redes/varanda-roku/wiki/Addons#torrents).

<img src="docs/imagens/servidor-pc.png" alt="Varanda Servidor no Windows, com a TV da sala conectada" width="520">

<img src="docs/imagens/servidor-celular.png" alt="Varanda Servidor no celular, com um vídeo pronto para tocar" width="250"> <img src="docs/imagens/servicos-celular.png" alt="Passo a passo para conectar o Trakt pelo celular" width="250">

No Windows e no celular, com TVs de exemplo.

## Controles

| Tecla | No player |
|---|---|
| OK | Aciona o botão ou pausa; com **Pular abertura** na tela, pula |
| Esquerda e direita | Troca de botão; na barra, salta 10 segundos, e cada toque seguido salta mais |
| Segurar esquerda ou direita, na barra | Percorre o vídeo cada vez mais rápido |
| Avançar e retroceder | Salta 30 segundos |
| `*` | Áudio e legendas |
| Cima e baixo, na TV ao vivo | Troca de canal |
| Voltar | Esconde os controles; de novo, sai |

## TVs compatíveis

O Varanda já funcionou nestas TVs:

| TV | Roku OS | Quem testou |
| --- | --- | --- |
| AOC 43S5195 | 16 | JP-Redes |
| AOC 40S5045 | não informado | ene |
| Philco P58CRA | 16.0 | BossxBruto |

Funcionou em outro modelo? Conte em uma [issue](https://github.com/JP-Redes/varanda-roku/issues).

## Limitações

- **Torrents precisam de ajuda.** A Roku não baixa torrents sozinha: use o Varanda Servidor ou um serviço pago (Real-Debrid, TorBox ou Premiumize).
- **O formato depende da TV.** Muitos modelos não tocam HEVC, AV1, DTS ou TrueHD.
- **Não está na loja da Roku**, e só cabe um app do modo desenvolvedor por vez.
- **Apagar perfil e criar PIN**, só pelo app da Nuvio.
- **Addons instalados na TV** não são enviados para a conta.
- **Pular abertura** só aparece nos títulos com tempos no IntroDB ou, em animes, no AniSkip.
- **Trailers que só existem no YouTube** abrem no app dele, que precisa estar instalado na TV.
- **A atualização é manual**: a Roku não deixa o app instalar a si mesmo.
- **Assistir junto** recebe pausas e saltos dos outros com até 3 segundos de atraso.
- **Trakt, Simkl, MDBList e TMDB** pedem uma chave gratuita que você cria na sua conta.
- **Plugins** do NuvioTV não foram portados.
- **Testado em poucos modelos**: veja [TVs compatíveis](#tvs-compatíveis).

A lista completa, com os motivos, está em [Limitações](https://github.com/JP-Redes/varanda-roku/wiki/Limitações).

## Privacidade

Sem anúncios, sem coleta de uso e sem servidor próprio. A TV conversa com os seus addons, com a Nuvio (se você entrar na conta), com os serviços que você conectar e com os de textos, imagens, tempos de abertura e atualização. Veja [o que cada um recebe](https://github.com/JP-Redes/varanda-roku/wiki/Privacidade).

## Desenvolver

    npm ci --ignore-scripts && npm run lint && npm test
    ROKU_HOST=IP-DA-TV ROKU_DEV_PASSWORD=senha python tools/deploy.py --log 20

O servidor de torrents, em Rust e sem dependências, fica em [`servidor`](servidor), com o [protocolo](servidor/PROTOCOLO.md) entre ele e a TV.

A estrutura e as regras do código estão em [Arquitetura](https://github.com/JP-Redes/varanda-roku/wiki/Arquitetura) e [Desenvolvimento](https://github.com/JP-Redes/varanda-roku/wiki/Desenvolvimento). Relatos de outros modelos de TV ajudam muito: abra uma [issue](https://github.com/JP-Redes/varanda-roku/issues).

## Créditos

- [NuvioTV](https://github.com/NuvioMedia/NuvioTV), da NuvioMedia: referência de funcionamento e serviço de conta.
- [TMDB](https://www.themoviedb.org): textos em português. Este produto usa a API do TMDB, mas não é endossado nem certificado pelo TMDB.
- [IntroDB](https://introdb.app): tempos de abertura, resumo e créditos, marcados pela comunidade.
- **ene**, da comunidade no Discord: sugeriu o avanço que acelera ao segurar o botão e cresce a cada toque. Também testou o app na AOC 40S5045.
- **BossxBruto**, da comunidade no Discord: sugeriu os canais dos addons na TV ao vivo. Também testou o app na Philco P58CRA.
- Ícones dos serviços: [Simple Icons](https://simpleicons.org) (CC0), [Dashboard Icons](https://github.com/homarr-labs/dashboard-icons) (Apache 2.0) e o site do TorBox. As marcas são de seus donos e só identificam cada serviço.
- [AniSkip](https://aniskip.com): tempos de abertura dos animes, marcados pela comunidade.
- [OpenSubtitles](https://www.opensubtitles.org): legendas enviadas pela comunidade, pelo addon público do Stremio.
- [Tiffara](https://tiffara.com): classificação indicativa e avisos de conteúdo.
- [NuvioTVSmart-Roku](https://github.com/Esmequiinn/NuvioTVSmart-Roku), [NuvioTvRoku](https://github.com/Facund3s/NuvioTvRoku) e [NuvioTV-Roku](https://github.com/barrospxpb/NuvioTV-Roku): outros clientes para Roku, de onde vieram ideias de recursos. O código do Varanda é próprio.
- [Figtree](https://github.com/erikdkennedy/figtree), de Erik Kennedy: fonte dos textos, sob a licença OFL.
- [Outfit](https://github.com/Outfitio/Outfit-Fonts): fonte do nome e dos títulos do Varanda Servidor, sob a licença OFL.
- Imagens das telas, reduzidas e cortadas de filmes da [Blender Foundation](https://studio.blender.org/films/): *Elephants Dream* ([CC BY 2.5](https://creativecommons.org/licenses/by/2.5/)); *Big Buck Bunny*, *Sintel*, *Tears of Steel* e *Caminandes: Llamigos* ([CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)); *Cosmos Laundromat* ([CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)); *Spring*, *Coffee Run*, *Sprite Fright* e *Wing It!* ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)).

As capturas em `docs/imagens` seguem a CC BY-SA 3.0, por causa de *Cosmos Laundromat*.

## Licença

Código sob a [GPL-3.0](LICENSE).
