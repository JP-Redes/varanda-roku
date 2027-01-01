# Privacidade

O Varanda não tem servidor próprio, anúncios nem coleta de uso.

| Serviço | O que recebe | Quando |
|---|---|---|
| Seus addons | O título aberto ou buscado | Sempre que você navega |
| Seus addons de legendas | Também o nome, o tamanho e o código do arquivo de vídeo escolhido | Ao abrir um vídeo |
| Servidores de capas, legendas e vídeos indicados pelos addons | O pedido do arquivo | Ao mostrar ou tocar |
| Varanda Servidor, no seu computador ou celular | O código do torrent escolhido e o ponto em que você parou. Ele se conecta a outras pessoas que compartilham o arquivo | Só com o servidor ligado, ao abrir um torrent |
| Nuvio | Progresso, vistos, biblioteca e perfis; os addons, ao copiá-los para um perfil novo | Só com a conta conectada |
| `tmdb.elfhosted.com` | O código dos títulos vistos na tela e o gênero ou a pessoa procurada | Com **Textos do TMDB no idioma do app** ligado, e ao abrir elenco e coleções |
| `images.metahub.space` | O código do título, para logo e fundo | Quando o addon não traz a imagem |
| `api.introdb.app` | O código do título e o número do episódio | Ao abrir um vídeo |
| `api.aniskip.com` e `kitsu.io` | O código do anime e o número do episódio | Ao abrir um anime |
| `v3-cinemeta.strem.io` | O gênero e o tipo do título, ou o nome da pessoa do elenco | Ao abrir a página de um título ou de alguém do elenco |
| `api.tiffara.com` | O código do título | Ao abrir um vídeo, com **Classificação e avisos no começo** ligado |
| `opensubtitles-v3.strem.io` | O código do título e os dados do arquivo de vídeo | Ao abrir um vídeo, com **Buscar no OpenSubtitles** ligado |
| `api.github.com` | Nada além do pedido da última versão | Ao abrir o app e, no Varanda Servidor, também a cada 12 horas |

### Só se você usar

| Serviço | O que recebe |
|---|---|
| Salas do Nuvio | O título, o episódio, o ponto do vídeo e o nome que os outros veem. O endereço do vídeo nunca vai |
| Provedor ou lista de TV | O pedido da lista, do guia e do canal aberto |
| Seu Jellyfin, Emby ou Plex | O que você abre e o ponto em que parou |
| `plex.tv` | O pedido do código de acesso e da lista dos seus servidores |
| Real-Debrid, TorBox ou Premiumize | O código do torrent escolhido e o pedido da sua lista de arquivos |
| Trakt e Simkl | O que você está assistindo, até que ponto, o que termina de ver e as notas que dá, no perfil conectado, e o pedido do que ficou pela metade e das suas listas. O Trakt recebe também o título cujos comentários você abre |
| MDBList | O código do título aberto e, se você escolher, o pedido do que ficou pela metade e da sua lista |
| TMDB (`api.themoviedb.org`) | Os filtros das pastas de coleções |

Esses serviços também veem o endereço IP da sua rede.

## Na TV

- As chaves e os acessos dos serviços também ficam no armazenamento interno. **Sair da conta** não os apaga: desconecte cada um em **Ajustes > Serviços**. Se outra pessoa entrar na conta depois de a sessão anterior vencer, o Trakt e o Simkl são desconectados.
- Com **Controle por aplicativos móveis** da Roku em **Ativado**, outros aparelhos da sua rede podem conseguir ler o que os apps instalados pelo modo desenvolvedor guardam. Deixe no padrão, **Limitado**.
- A sessão da conta fica no armazenamento interno da Roku, sem criptografia própria. Outro app instalado pelo modo desenvolvedor no lugar do Varanda pode conseguir ler esses dados.
- **Sair da conta** envia o que falta, encerra a sessão no servidor e apaga da TV os dados da conta, os addons e o cache. Sem internet, a TV é limpa, mas a sessão não é encerrada no servidor.
- Saia da conta antes de emprestar ou vender a TV, ou de instalar outro app no lugar do Varanda.
- A página para adicionar addons pelo celular só existe enquanto a tela Addons está aberta, funciona só na rede local, pede o código da TV e só adiciona depois que alguém confirma na tela. O envio pela rede local não é criptografado.
- A tela Serviços atende o celular e o Varanda Servidor do mesmo jeito: só enquanto está aberta e depois de alguém confirmar na TV. A pergunta mostra o endereço do aparelho, e a permissão vale só para ele.
- Antes de pedir a senha do Jellyfin ou do Emby, a TV mostra o endereço do servidor que vai recebê-la.
- O Varanda Servidor só aceita a TV no endereço em que ela foi conectada. Outro aparelho que copie a chave não consegue usá-la.
- A tela Torrents recebe o endereço e a chave do Varanda Servidor do mesmo jeito: só enquanto está aberta e com confirmação na TV.
- **Nada disso é criptografado na sua rede.** Quem consegue escutar o Wi-Fi da casa pode ler as chaves e senhas enviadas pelo celular ou pelo Varanda Servidor, a chave que liga a TV a ele e o vídeo do torrent. Configure os serviços em uma rede em que você confia, não em um Wi-Fi público.

Este produto usa a API do TMDB, por meio de um addon, mas não é endossado nem certificado pelo TMDB.
