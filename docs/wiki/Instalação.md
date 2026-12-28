# Instalação

O Varanda não está na loja da Roku. Ele entra pelo **modo desenvolvedor**, que toda Roku tem.

## 1. Ligue o modo desenvolvedor

1. Na tela inicial da Roku, aperte no controle: **Início** 3 vezes, **Cima** 2 vezes, **Direita**, **Esquerda**, **Direita**, **Esquerda**, **Direita**.
2. Anote o endereço IP que aparece.
3. Escolha *Enable installer and restart*, aceite os termos e crie uma senha.

## 2. Envie o app

1. Baixe o `varanda.zip` da [última versão](https://github.com/JP-Redes/varanda-roku/releases/latest). Não descompacte.
2. No computador, na mesma rede da TV, abra `http://IP-DA-TV` no navegador.
3. Entre com o usuário `rokudev` e a senha que você criou.
4. Clique em **Upload**, escolha o `varanda.zip` e depois em **Install**.

O app abre sozinho e passa a aparecer entre os canais da TV.

## Atualizar

![Aviso de versão nova](https://raw.githubusercontent.com/JP-Redes/varanda-roku/main/docs/imagens/atualizacao.png)

Quando sai uma versão nova, o app avisa ao abrir, com as notas e um QR code para baixar. Depois, repita o passo 2: conta, perfis e progresso continuam.

- **Lembrar depois** adia o aviso por 3 dias.
- **Ignorar esta versão** só volta a avisar na próxima.
- Para procurar na hora, abra **Ajustes** e escolha **Procurar atualização**.

O aviso existe a partir da versão 0.6.

## Bom saber

- A Roku aceita **um só app** instalado dessa forma. Instalar outro apaga o Varanda.
- Uma restauração de fábrica desliga o modo desenvolvedor.

## Pela linha de comando

    ROKU_HOST=IP-DA-TV ROKU_DEV_PASSWORD=senha python tools/deploy.py
