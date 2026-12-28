# Desempenho

Medições em uma AOC 43S5195 (Roku OS 16), com 8 addons e 24 fileiras. Cada versão foi medida pelo mesmo roteiro automático: 2 vezes na 0.4 e 4 vezes na 0.5.

| Medida | 0.4 | 0.5 |
|---|---|---|
| 24 fileiras prontas, com cache | não havia cache | 2,5 a 2,7 s |
| 24 fileiras prontas, sem cache | 7,0 s em uma rodada; na outra, só 20 em 18,6 s | 7,7 s |
| Abrir os detalhes, com cache | não havia cache | menos de 0,1 s |
| Abrir os detalhes, sem cache | 0,5 a 0,8 s | 0,7 s |
| Tela travada ao entrar no início, somando as pausas | 1,4 a 2,1 s | 0,3 a 1,0 s |
| App preparar o vídeo escolhido | 1,8 a 2,4 s | 0,8 a 1,4 s |
| Vídeo na tela depois da escolha | 4,3 a 5,0 s | 3,2 a 7,8 s |

A última linha depende do servidor da fonte. Na rodada de 7,8 s, o app ficou pronto em 1,2 s e o resto foi espera pelos dados.

## O que ainda pesa

- **Voltar do vídeo** trava a tela por cerca de 0,4 s, enquanto a Roku desmonta o player.
- **Rolar entre fileiras novas** ainda tem pausas de até 0,1 s, quando os cartões são criados.
- **A Roku pode esvaziar o cache** quando quiser. Nesse caso, a abertura volta a depender da internet.

## Onde veio o ganho

- Fileiras, detalhes e traduções guardados em disco.
- Uma fonte por tamanho para o app inteiro, em vez de uma por cartão.
- Barra e legenda criadas só nos cartões de "Continuar assistindo".
- O início é montado por trás da escolha de perfil.
- Legendas buscadas enquanto você escolhe a fonte, e formato verificado em paralelo.
