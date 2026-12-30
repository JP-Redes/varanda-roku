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

Cole o endereço de uma lista M3U. Se o seu provedor usa Xtream, escreva o servidor, o usuário e a senha, separados por espaço. Cabem até 5.

Os canais dos seus addons também aparecem em **TV ao vivo**, sem configurar nada. Veja [Addons](Addons#canais-ao-vivo).

O guia de programação vem do provedor ou da lista. Se faltar, informe um endereço XMLTV em **Endereço do guia**. Arquivos `.gz` não abrem na Roku.

O Varanda não oferece canais. Use listas que você tem o direito de ver.

## Jellyfin

Digite o endereço do servidor, como `192.168.0.10:8096`. Na TV aparece um código: no Jellyfin, clique na sua foto, abra **Conexão rápida** e digite o código. Também dá para entrar com usuário e senha.

## Real-Debrid, TorBox e Premiumize

São serviços pagos. Baixam o torrent nos servidores deles e entregam o link pronto. Só um fica conectado por vez.

- **Real-Debrid e TorBox:** a TV mostra um código para você aprovar no site. Não precisa de chave.
- **Premiumize:** cole a chave (API key) da página Account.

**Meus arquivos** mostra os vídeos já salvos na sua conta. Abra pela **Biblioteca** ou pelo próprio serviço, em **Ajustes > Serviços**. `*` busca pelo nome.

![Meus arquivos](https://raw.githubusercontent.com/JP-Redes/varanda-roku/main/docs/imagens/arquivos.png)

## Trakt

Guarda o que você termina de ver e mostra a sua lista "Quero ver" no Início.

1. Crie a sua conta e [um aplicativo no Trakt](https://trakt.tv/oauth/applications/new), com qualquer nome.
2. Em **Redirect uri**, escreva `urn:ietf:wg:oauth:2.0:oob` e salve.
3. Envie o **Client ID** e o **Client Secret**, nessa ordem, separados por espaço.
4. Aprove o código que aparece na TV.

## Simkl

Guarda o que você termina de ver.

1. Crie a sua conta e [um aplicativo no Simkl](https://simkl.com/settings/developer/new/), com qualquer nome.
2. Envie o **Client ID**.
3. Aprove o código que aparece na TV.

O Trakt e o Simkl são conectados por perfil. As chaves servem para todos os perfis da TV.

## Notas do MDBList

Mostra as notas do Rotten Tomatoes, Metacritic, Letterboxd e outras na página do título. Crie a chave gratuita em [mdblist.com](https://mdblist.com/preferences/), em **Preferences > API Access**.

## Coleções

As coleções da conta Nuvio aparecem sozinhas no Início. Sem a conta, use **Coleções de um arquivo** com o endereço do JSON exportado pelo Nuvio.

Algumas pastas usam o TMDB e pedem uma chave gratuita: em [themoviedb.org](https://www.themoviedb.org/settings/api), abra **Configurações > API**.

## Desconectar

Escolha o serviço na lista e confirme. **Sair da conta** Nuvio não desconecta os serviços.
