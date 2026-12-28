# Varanda Servidor

Baixa torrents e entrega o vídeo ao [Varanda](https://github.com/JP-Redes/varanda-roku) na TV Roku, pela rede de casa. Roda em computador e Android.

Escrito do zero em Rust, sem nenhuma dependência: BitTorrent, DHT, trackers, SHA-1, HTTP e o [protocolo com a TV](PROTOCOLO.md).

## Usar

1. Abra o `varanda-servidor-instalador.exe` e escolha **Instalar**. Não pede senha de administrador. Também dá para usar sem instalar.
2. Na TV, abra **Ajustes > Torrents**.
3. No programa, clique em **Ligar o servidor**, depois em **Conectar** ao lado da TV e confirme na tela dela.

Se o Windows perguntar, permita o acesso em redes privadas. Fechar a janela não desliga o servidor: ele fica no ícone perto do relógio, onde também se desliga ou sai. Com um vídeo aberto, o programa pergunta antes de desligar.

As animações seguem a configuração do Windows. Para escolher só no programa, use **Animações**.

O programa avisa quando há versão nova; baixar e instalar fica por sua conta. Para remover, use **Aplicativos** nas configurações do Windows.

`--ajuda` lista as opções de porta, espaço em disco e limite de envio. Fora do Windows, o programa roda no terminal e abre o painel no navegador.

### Android

Instale o `varanda-servidor.apk` (Android 7 ou mais novo) e abra. Toque em **Ligar o servidor**. Ele continua ligado com a tela apagada, com um aviso na barra de notificações, até você usar **Desligar**. Ao sair do Wi-Fi, o vídeo aberto é encerrado. No Android 14 ou mais novo, o sistema pode economizar no Wi-Fi com a tela apagada; se o vídeo engasgar, deixe a tela do celular acesa.

## O que ele faz com o torrent

- Baixa primeiro o começo e o fim do vídeo, depois segue de onde a pessoa está.
- Ao sair do vídeo, para de baixar e de compartilhar e apaga o arquivo.
- Só baixa. Enviar partes a outras pessoas é opcional, no painel (até 500 KB/s no computador e 300 KB/s no Android).
- Mesmo sem enviar, quem participa do torrent vê o endereço da sua rede. Use só com conteúdo que você tem o direito de ver e compartilhar.

## Registros

**Registros** mostra o que o servidor fez: quando ligou, que TVs responderam, como andou cada vídeo e que erros apareceram. **Enviar por e-mail** abre uma mensagem para jp.redes@outlook.com.br com o relatório; no Windows, é preciso anexar o arquivo que ele salva em Downloads. **Exportar relatório** só salva o arquivo. Nada é enviado sozinho. O relatório não inclui nomes de vídeos, chaves nem endereços de outras pessoas; os endereços são os da sua rede de casa e o sistema do aparelho.

O arquivo `registro.txt` guarda até 3000 linhas, só neste aparelho.

## Limites

- A janela do Windows funciona com teclado, mas ainda não é lida por leitores de tela. Com um leitor, use **Abrir no navegador**, no rodapé da janela ou no menu do ícone perto do relógio: o painel é uma página comum.
- Não recebe conexões de fora, só inicia; não usa uTP nem conexões cifradas. Torrents com pouca gente podem demorar mais do que em outros programas.
- Trackers `https` são ignorados.
- Torrents só na versão 2 do formato não abrem.

## Compilar

Android: `python android/montar.py <pasta das ferramentas>`, no Windows. O começo do arquivo explica o que a pasta precisa ter.

`cargo build --release` e `cargo test`. Para o ícone no Windows, aponte `WINDRES` para um `windres` ou `llvm-windres`. O instalador é o próprio programa, com o nome `varanda-servidor-instalador.exe`. O Rust com a opção `-gnu` no Windows não aceita acentos no caminho: aponte `CARGO_TARGET_DIR` para uma pasta sem eles. Com a opção `-msvc`, use `RUSTFLAGS="-C target-feature=+crt-static"`: sem isso, o programa não abre em um Windows sem o Visual C++ instalado.

As letras são a [Figtree](https://github.com/erikdkennedy/figtree), renomeada, sob a licença OFL (`desktop/OFL-Figtree.txt`). O nome e os títulos usam a [Outfit](https://github.com/Outfitio/Outfit-Fonts), também renomeada e sob a OFL (`desktop/OFL-Outfit.txt`).
