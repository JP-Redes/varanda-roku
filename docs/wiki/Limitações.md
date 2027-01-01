# Limitações

## Da Roku

- **Torrents precisam de ajuda.** A Roku não permite um cliente de torrent dentro do app. Sem o Varanda Servidor ou um serviço pago, essas fontes são contadas e escondidas da lista. Veja [Torrents](Addons#torrents).
- **Os formatos dependem do modelo.** Muitas Roku TVs não tocam HEVC, AV1, DTS ou TrueHD. O Varanda consulta a TV e avisa nas fontes suspeitas.
- **Desfoque ao vivo não existe.** A capa desfocada do carregamento é preparada antes, em segundo plano.
- **Capturas de tela não mostram o vídeo**, só os controles.
- **Pouco espaço permanente.** São 32 KB por app, o que limita o que fica na TV: 24 títulos em andamento, 40 na biblioteca e parte dos vistos. A conta guarda o resto.
- **O app não se atualiza sozinho.** A Roku não permite, então ele avisa e você envia o arquivo.
- **Sem conexão direta com a sala.** Em Assistir junto, a TV pergunta à sala de tempos em tempos. Pausas e saltos dos outros chegam em até 3 segundos.
- **Trailers que só existem no YouTube abrem no app dele**, que precisa estar instalado na TV. Dentro do Varanda tocam só os trailers com arquivo próprio, de um addon ou do seu Jellyfin, Emby ou Plex.
- **Só um app** instalado pelo modo desenvolvedor por vez.
- **Redirecionamentos não são conferidos.** O Varanda impede que um addon da internet aponte a TV para aparelhos da sua casa, mas só vê o primeiro endereço. A Roku segue sozinha um redirecionamento ou os endereços dentro de uma playlist. Instale só addons em que você confia.
- **Legendas de fora podem sumir em algumas fontes.** A Roku envia os cabeçalhos do vídeo também a quem hospeda as legendas. Quando eles trazem uma chave, só ficam as legendas do próprio servidor do vídeo.
- **Listas muito grandes não abrem.** Acima de 100 MB para listas e 300 MB para guias, o download é cancelado quando o servidor informa o tamanho.

## Do Varanda, por enquanto

- Apagar perfil e criar PIN, só pelo app da Nuvio.
- Addons instalados na TV não são enviados para a conta.
- **Pular abertura** depende dos tempos do IntroDB, em títulos com código do IMDb, ou do AniSkip, em animes.
- Plugins do NuvioTV não foram portados.
- O Trakt e o Simkl trazem o que ficou pela metade, mas não o histórico do que você já viu.
- Com as opções de legenda no padrão, a TV desenha a legenda. Nas que vêm dentro do vídeo, a altura não muda.
- O Varanda Servidor só existe em português, inglês e espanhol. Nos outros idiomas, aparece em inglês.
- As listas de TV ao vivo têm limite de 5 endereços e 5000 canais por lista ou addon.
- Emby, Plex e os serviços pagos foram testados com respostas simuladas. Se algo falhar com a sua conta, conte em uma [issue](https://github.com/JP-Redes/varanda-roku/issues).
- Emojis são removidos dos textos, porque a Roku não tem fonte para eles.
- Os registros e relatórios do Varanda Servidor só existem em português.
- Os textos traduzidos vêm de um serviço comunitário. Quando ele falha, aparece o texto original.
- Criar um perfil e trocar entre dois perfis ainda foram pouco testados em uso real.

## Testado em

| TV | Roku OS | Quem testou |
| --- | --- | --- |
| AOC 43S5195 | 16 | JP-Redes |
| AOC 40S5045 | não informado | ene |
| Philco P58CRA | 16.0 | BossxBruto |

As medições e os testes de cada versão são feitos só na AOC 43S5195, com interface em 720p. Se você testar em outro modelo, conte em uma [issue](https://github.com/JP-Redes/varanda-roku/issues).
