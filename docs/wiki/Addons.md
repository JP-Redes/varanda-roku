# Addons

O Varanda usa addons compatíveis com o protocolo do Stremio. São eles que trazem catálogos, detalhes, fontes e legendas.

## Adicionar

- **Pela conta:** os addons do seu perfil na Nuvio chegam sozinhos.
- **Pelo celular:** abra **Ajustes > Addons**, aponte a câmera para o QR code e cole o endereço do addon. Depois, confirme na TV. O celular precisa estar na mesma rede Wi-Fi. Vale só enquanto a tela está aberta.
- **Pelo controle:** escolha **Digitar URL**.

O endereço costuma terminar em `/manifest.json`.

Um addon da internet não pode apontar vídeos ou legendas para aparelhos da sua rede. Um addon instalado na sua própria rede pode.

## O que funciona

| Recurso | Situação |
|---|---|
| Catálogos e busca | Sim |
| Detalhes e episódios | Sim |
| Fontes `http` e `https` diretas | Sim |
| Legendas | Sim, nos idiomas preferidos em **Ajustes > Áudio e legendas** |
| Canais ao vivo | Sim, em **TV ao vivo** |
| Torrent | Com o Varanda Servidor ou um serviço pago. Veja [Torrents](#torrents) |
| Usenet, YouTube, links externos | Não. Veja [Limitações](Limitações) |

## Canais ao vivo

Se um addon tem catálogo do tipo `tv`, os canais dele entram em **TV ao vivo**, junto com os das listas M3U, com grupos, busca e favoritos. Quando o addon informa a programação, ela aparece no guia.

Se o canal tiver mais de uma fonte e a primeira falhar, o Varanda tenta a seguinte. A lista é renovada a cada hora; **Atualizar canais** renova na hora. Canais em torrent não abrem.

Com mais de uma lista ou addon, o primeiro item do menu, **Todas as fontes**, escolhe de onde ver os canais. O app lembra a escolha.

O Varanda não oferece canais. Use addons que você tem o direito de usar.

## Torrents

A Roku não baixa torrents sozinha. Há dois caminhos.

**Real-Debrid, TorBox ou Premiumize (com assinatura).** O serviço baixa o torrent e entrega um link direto. Conecte em **Ajustes > Serviços**. Costuma começar mais rápido, e nada precisa ficar ligado em casa. Só um por vez. Se o seu addon já traz a chave do serviço no endereço, também funciona. Veja [Serviços](Serviços).

**Varanda Servidor (grátis).** Um computador ou celular Android da casa baixa o torrent e envia o vídeo para a TV.

1. Baixe o Varanda Servidor na [última versão](https://github.com/JP-Redes/varanda-roku/releases/latest): `varanda-servidor-instalador.exe` para Windows ou `varanda-servidor.apk` para Android 7 ou mais novo. Instale e abra. Se o Windows perguntar, permita o acesso em redes privadas.
2. Na TV, abra **Ajustes > Torrents** e deixe essa tela aberta.
3. No servidor, use **Ligar o servidor** e depois **Conectar** ao lado da TV. Confirme na TV.

<img src="https://raw.githubusercontent.com/JP-Redes/varanda-roku/main/docs/imagens/servidor-pc.png" alt="Varanda Servidor no Windows, com a TV da sala conectada" width="520">

<img src="https://raw.githubusercontent.com/JP-Redes/varanda-roku/main/docs/imagens/servidor-celular.png" alt="Varanda Servidor no celular, com um vídeo pronto para tocar" width="250">

O servidor precisa ficar ligado enquanto você assiste. No Windows, fechar a janela não o desliga: ele continua no ícone perto do relógio. O tempo para começar depende de quantas pessoas compartilham o arquivo. Os torrents aparecem depois dos links diretos na lista de fontes.

O servidor só baixa; enviar partes do arquivo a outras pessoas é opcional. Nos dois casos, quem participa do torrent vê o endereço da sua rede. Se algo falhar, **Registros > Enviar por e-mail** prepara um relatório para o desenvolvedor. Ao sair do vídeo, ele para e apaga o arquivo. Use só com conteúdo que você tem o direito de ver e compartilhar.

## Já vêm no app

Sem conta, o Varanda começa com o Cinemeta (catálogo) e o OpenSubtitles (legendas). Nenhum dos dois oferece vídeos.
