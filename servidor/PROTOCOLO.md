# Protocolo Varanda, versão 1

HTTP/1.1 na rede de casa. O servidor atende na porta **11480**; a TV escuta na **11481** só com a tela Torrents ou Serviços aberta. Respostas em JSON, UTF-8. Uma conexão por pedido.

## Conectar

1. A pessoa abre **Ajustes > Torrents** na TV.
2. No painel do servidor, ela escolhe a TV. O servidor cria uma chave de 128 bits e envia:

   ```
   POST http://<tv>:11481/parear
   server=http://192.168.0.20:11480&token=<32 hex>&name=<nome do servidor>
   ```

3. A TV pede confirmação na tela. Com o sim, ela chama `GET /v1/ola` com a chave, e só então o servidor passa a aceitá-la. Essa primeira chamada precisa vir do endereço da própria TV e até 5 minutos depois do pedido.

A TV recusa pedidos feitos por páginas: com `Origin`, `Referer` ou `Sec-Fetch-*`, ou com um nome em `Host` no lugar do IP. Enquanto houver uma pergunta aberta na tela, outro pedido é ignorado.

A chave vai em `Authorization: Bearer <chave>` e só vale vinda do endereço em que a TV foi conectada. Se a TV mudar de endereço, o servidor responde `401` e é preciso conectar de novo. Desconectar a TV no painel também a invalida.

## Configurar os serviços da TV

Só com **Ajustes > Serviços** aberta na TV, na porta 11481. O app cria uma chave de 128 bits para cada TV, que vai em `Authorization: Bearer <chave>` em todos os pedidos e só vale até a tela fechar, vinda do aparelho que recebeu a permissão. Ele só fala com a TV que a pessoa escolheu. Corpos e respostas são formulários.

| Pedido | Resposta |
|---|---|
| `POST /servicos` com `action=entrar&name=<nome>` | `200`; a TV pergunta na tela se permite, mostrando o endereço de quem pediu. `409` se já houver a pergunta de outro aparelho na tela |
| `GET /servicos` | `401` sem permissão (`wait=1` enquanto a TV espera a resposta); `200` com o quadro |
| `POST /servicos` com `action=conectar&service=<serviço>&text=<texto>` | `200`, `400` ou `401` |

Cada `addon` e cada endereço de `jellyfin` enviados também precisam ser confirmados na TV.

Serviços: `addon`, `jellyfin`, `iptv`, `guide`, `mdblist`, `tmdb`, `collections` e `premiumize` levam o endereço ou a chave em `text`; `realdebrid` e `torbox` devolvem um código no quadro. `trakt` e `simkl` fazem os dois: `text` leva o Client ID (no Trakt, também o Client Secret, separados por espaço) e o quadro devolve o código. Com as chaves já na TV, `text` pode ir vazio.

Quadro: `note` (aviso da TV), `on` (serviço ligado, pode repetir) e, com um código à espera, `login`, `code` e `link`. O app só abre `link` se ele for do próprio serviço; no `jellyfin`, se for do endereço que ele enviou.

## Pedidos

| Pedido | Chave | Resposta |
|---|---|---|
| `GET /v1/ola` | opcional | `{"app":"varanda-servidor","protocol":1,"version","name","paired"}`; sem a chave de uma TV conectada, `name` vem vazio |
| `POST /v1/sessions` | sim | `201` e a sessão |
| `GET /v1/sessions/<id>` | sim | a sessão; também avisa que a TV continua ali |
| `DELETE /v1/sessions/<id>` | sim | `204`; para tudo e apaga o vídeo |
| `GET` ou `HEAD /v1/stream/<id>.<ext>` | o `id` já é secreto | o vídeo, com `Range` |

Corpo de `POST /v1/sessions`, como formulário:

| Campo | |
|---|---|
| `hash` | obrigatório, 40 hex |
| `file` | número do arquivo; `-1` escolhe o maior vídeo |
| `name` | nome esperado, usado quando `file` não serve |
| `resume` | de onde a pessoa vai assistir, de 0 a 1; esse trecho também é preparado |
| `title`, `art` | opcionais: título e imagem para os apps do servidor mostrarem; a imagem só vale se for `https` de `images.metahub.space` ou `image.tmdb.org` |
| `tr` | tracker `udp://` ou `http://`; pode repetir |

Sessão:

```json
{"id":"…","state":"buffering","error":null,"stream":"/v1/stream/….mkv","name":"Filme.mkv",
 "size":1234,"peers":12,"speed":5000000,"percent":40,"downloaded":1,"uploaded":0,"title":"Filme","art":""}
```

`state`: `searching` (procurando), `buffering` (baixando o começo e o fim, `percent` diz quanto), `ready` (pode tocar) ou `error`.
`error`: `disk` (sem espaço), `empty` (sem arquivo para tocar) ou `unsupported` (formato não aceito).
`speed` em bytes por segundo.

Erros HTTP trazem `{"error":"token"}` (401), `request` (400), `closed` ou `path` (404), `searching` ou `closed` (503; `closed` quando o servidor está desligando).

## Regras

- Um vídeo por vez. Abrir outro encerra o anterior; repetir o mesmo devolve a sessão que já existe.
- Sem pedido nem leitura por 3 minutos, o servidor encerra e apaga o vídeo. Em pausa, a TV consulta a sessão a cada 45 segundos.
- Só atende endereços da rede local. Trackers e participantes que apontem para dentro da rede são recusados.
- O painel (`/` e `/painel/...`) só responde ao próprio aparelho e com a chave criada a cada início.
