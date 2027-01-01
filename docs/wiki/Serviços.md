# Serviços

Tudo aqui é opcional e fica em **Ajustes > Serviços**. O Varanda não traz chaves prontas de Trakt, Simkl, MDBList, TMDB ou Premiumize: cada pessoa cria a sua.

![Serviços](https://raw.githubusercontent.com/JP-Redes/varanda-roku/main/docs/imagens/servicos.png)

## Como conectar

- **Pelo Varanda Servidor**, no computador ou no celular Android: abra **Serviços da TV**, siga os passos e envie. A TV pede uma confirmação.
- **Pela câmera do celular:** escolha o serviço na TV e aponte para o QR code.
- **Pelo controle:** aperte **OK** de novo no serviço para digitar.

A tela Serviços precisa ficar aberta na TV, e os aparelhos precisam estar na mesma rede.

<img src="https://raw.githubusercontent.com/JP-Redes/varanda-roku/main/docs/imagens/servicos-celular.png" alt="Passo a passo para conectar o Trakt pelo celular" width="300">

## TV ao vivo

Escolha **Link da lista M3U** e cole o link, ou **Servidor, usuário e senha** (Xtream) e preencha cada um na sua caixa. Cabem até 5.

Os canais dos seus addons também aparecem em **TV ao vivo**, sem configurar nada. Veja [Addons](Addons#canais-ao-vivo).

O guia de programação vem do provedor ou da lista. Em um provedor Xtream, o app baixa também o arquivo de guia dele, sem você informar nada. Se faltar, informe um endereço XMLTV em **Endereço do guia**. Arquivos `.xml.gz` também servem. O **Segundo guia** completa os canais que faltam no primeiro.

O Varanda não oferece canais. Use listas que você tem o direito de ver.

## Jellyfin

Digite o endereço do servidor, como `192.168.0.10:8096`. Na TV aparece um código: no Jellyfin, clique na sua foto, abra **Conexão rápida** e digite o código. Também dá para entrar com usuário e senha.

## Emby

Digite o endereço do servidor, como `192.168.0.10:8096`, e depois o usuário e a senha.

## Plex

Não precisa de endereço nem de senha: a TV mostra um código para você aprovar em [plex.tv/link](https://plex.tv/link) e acha o seu servidor sozinha.

Jellyfin, Emby e Plex podem ficar conectados ao mesmo tempo. Os títulos deles aparecem no Início, em Explorar e nas fontes.

## Real-Debrid, TorBox e Premiumize

São serviços pagos. Baixam o torrent nos servidores deles e entregam o link pronto. Só um fica conectado por vez.

- **Real-Debrid e TorBox:** a TV mostra um código para você aprovar no site. Não precisa de chave.
- **Premiumize:** cole a chave (API key) da página Account.

**Meus arquivos** mostra os vídeos já salvos na sua conta. Abra pela **Biblioteca** ou pelo próprio serviço, em **Ajustes > Serviços**. `*` busca pelo nome.

![Meus arquivos](https://raw.githubusercontent.com/JP-Redes/varanda-roku/main/docs/imagens/arquivos.png)

## Trakt

Guarda o que você termina de ver, mostra no seu perfil o que está passando agora, recebe as suas notas e traz a sua lista "Quero ver" para o Início.

1. Crie a sua conta e [um aplicativo no Trakt](https://app.trakt.tv/settings/apps/api/new), com qualquer nome.
2. Envie o **Client ID**. O Trakt não dá mais Client Secret, e o Varanda não precisa dele.
3. Aprove o código que aparece na TV.

## Simkl

Guarda o que você termina de ver, mostra no seu perfil o que está passando agora e recebe as suas notas.

1. Crie a sua conta e [um aplicativo no Simkl](https://simkl.com/settings/developer/new/), com qualquer nome.
2. Envie o **Client ID**.
3. Aprove o código que aparece na TV.

O Trakt e o Simkl são conectados por perfil. As chaves servem para todos os perfis da TV.

Para não mostrar o que está passando, desligue **Mostrar o que estou assistindo** em **Ajustes > Durante o vídeo**. O histórico continua.

## O que ficou pela metade em outros apps

Em **Ajustes > Início e aparência**, **Continuar assistindo também de** traz o que você deixou pela metade no Trakt, no Simkl ou no MDBList. **Biblioteca também de** mostra a lista "quero ver" e a coleção do Trakt ou do MDBList. Conecte a conta antes.

## Notas do MDBList

Mostra as notas do Rotten Tomatoes, Metacritic, Letterboxd e outras na página do título. Crie a chave gratuita em [mdblist.com](https://mdblist.com/preferences/), em **Preferences > API Access**.

## Coleções

As coleções da conta Nuvio aparecem sozinhas no Início. Sem a conta, use **Coleções de um arquivo** com o endereço do JSON exportado pelo Nuvio.

Algumas pastas usam o TMDB e pedem uma chave gratuita: em [themoviedb.org](https://www.themoviedb.org/settings/api), abra **Configurações > API**.

## Desconectar

Escolha o serviço na lista e confirme. **Sair da conta** Nuvio não desconecta os serviços.
