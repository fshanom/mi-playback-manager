# MI Playback Manager

Setlists e disparo do VS ao vivo, dentro do REAPER. Cada **região** do projeto é uma música:
você monta a ordem do show, vê quanto o set dura e quanto falta, deixa uma música em loop
e decide como cada uma termina: **para** e espera o GO, ou **emenda** direto na próxima.

Faz parte da família `mi-*` (com o `mi-stage-designer`, o `mi-content-manager`, o
`mi-studio-manager` e o `mi-visual-studio`), com a mesma identidade visual. É uma extensão
em Lua com ReaImGui: roda dentro do REAPER, sem servidor e sem login.

## Instalar (uma vez)

1. Precisa do **ReaImGui** (ReaPack → *Browse packages* → "ReaImGui"). O **SWS** é opcional
   (serve para os botões *LIGAR* da checagem). Os dois já estão instalados neste Mac.
2. No REAPER: *Actions → Show action list → New action → Load ReaScript…* e escolha
   `Instalar no REAPER.lua` desta pasta. Ele registra a janela e as ações avulsas.
   (Neste Mac isso já foi feito.)
3. Procure **MI Playback** na lista de ações. Rodar `MI Playback Manager` abre a janela;
   rodar de novo fecha. A janela pode ser encaixada num docker do REAPER (arraste pela aba).
   Dica: dê um atalho para ela, ou ponha um botão na toolbar.

O código fica aqui em `~/DEV/mi-playback-manager`. O REAPER roda direto daqui, então
mudar o código já vale da próxima vez que a janela abrir.

## Montar o set (tela MONTAR)

- **Regiões do projeto** (à esquerda): duplo clique adiciona no fim; arrastar põe na posição.
  *Adicionar as que faltam* põe todas, na ordem da timeline.
- **Setlist** (à direita): arraste as músicas para mudar a ordem. Botão direito numa música:
  ir para a região, subir/descer, repetir, nota (ex.: "troca de guitarra"), remover.
- **No fim:** *Para* (o REAPER para no fim e espera o GO) ou *Emenda* (entra direto no
  começo da próxima, sem silêncio, mesmo que as regiões estejam longe na timeline).
- **Pausa:** tempo previsto depois de uma música que para (fala, afinação). Cinza = pausa
  padrão do setlist; botão direito volta ao padrão. Entra na conta da duração.
- **Loop:** a música começa em loop e repete a região até você soltar.
- **Pular:** fica no setlist mas não toca e não conta na duração (bom para "se der tempo").
- **Alvo:** quanto o set precisa durar. A tela mostra quanto passa ou sobra.
- Vários setlists por projeto (menu `···`): novo, duplicar, copiar como texto, excluir.

Os setlists ficam **dentro do projeto** (.RPP). Depois de mexer, salve o projeto (⌘S).

## No show (tela SHOW)

- **AGORA:** a música atual em letra grande, tempo decorrido e quanto falta, BPM e compasso,
  e como ela termina (PARA NO FIM, EMENDA, LOOP, ÚLTIMA).
- **A SEGUIR:** a próxima e como ela vai entrar.
- **Rodapé:** duração do set, quanto resta, a hora prevista de terminar, o tempo de palco
  (desde o primeiro GO) e a diferença para o alvo.
- Clicar numa música: **tocando**, ela vira a próxima (o show não para); **parado**, ela
  vira a atual.
- O botão grande faz o mesmo que o espaço: **GO** → **PAUSAR** → **CONTINUAR**. A pausa não
  conta como fim da música: a próxima, o loop e a emenda continuam valendo. Pausar com a
  emenda já armada e continuar ainda emenda certinho; ligar o LOOP durante a pausa também vale.

| Tecla (janela em foco, tela SHOW) | O que faz |
|---|---|
| `Espaço` | Parado: GO (toca a música atual do início, ou de onde o cursor está nela). Tocando: pausa. Pausado: continua exatamente de onde parou |
| `Esc` | Para na hora |
| `←` `→` | Parado: muda a música atual. Tocando: muda a próxima |
| `L` | Liga/solta o loop da música atual |
| `Home` | Volta o cursor para o início da música atual |

Com a tela SHOW em foco, o teclado é só do MI Playback (o espaço não chega no REAPER, para
não disparar duas vezes). Na tela MONTAR os atalhos do REAPER funcionam normalmente.

### Pedal, controlador MIDI, atalhos globais

As ações `MI Playback - GO / GO, pausa e continua / Parar / Próxima / Anterior / Loop /
Início da música` mandam o comando para a janela. A `GO` só dispara (nunca pausa), boa para
o pedal; a `GO, pausa e continua` faz o mesmo que o espaço. No *Actions*, selecione a ação → *Add…* → aperte o pedal/pad para
aprender a nota MIDI. Funcionam com o REAPER em qualquer janela.
Se a janela estiver fechada, só o **Parar** funciona (por segurança ele sempre para).

## Como a transição é garantida

Quem para, repete e emenda é o **próprio REAPER**, com precisão de amostra; o script só deixa
o transporte preparado para o que vem a seguir:

| Fim da música | O que o MI Playback deixa armado |
|---|---|
| Para | loop points = região, repeat desligado. Com *Stop playback at end of loop if repeat is disabled*, o REAPER para exatamente no fim da região. |
| Loop | loop points = região, repeat ligado. |
| Emenda | loop points = região e, 4 s antes do fim, `GoToRegion(próxima)`: o smooth seek do REAPER pula para o início da próxima exatamente no fim da região (o pulo pendente vence a parada). Se a próxima já começa onde a atual termina (ex.: Movediça → Anestesiado), os loop points ficam limpos e a timeline segue sozinha. |

Medido no REAPER 7.66 desta máquina, na sessão Show OQPF (master mudo): parada, loop e
emenda sem costura, com erro abaixo de 5 ms (o limite da medição).

Consequências importantes:

- **Se o script travar no meio do show, nada toca a música errada.** As paradas são do
  REAPER; numa emenda que não chegou a ser armada, o REAPER só para no fim da região. Quando
  o script volta, o plano B entra na próxima na hora e mostra um aviso.
- **Com a emenda armada (últimos 4 s), a troca para *Para* fica travada.** O REAPER não
  deixa desfazer um pulo pendente sem parar o transporte. Trocar a próxima e ligar o LOOP
  continuam funcionando até o último instante.

A **checagem** (rodapé da tela MONTAR, resumida na SHOW) avisa regiões que sumiram, nomes
de região repetidos e preferências do REAPER que atrapalham as transições, com botão para
consertar.

O play do REAPER (barra de espaço na timeline, outra superfície de controle) também é
acompanhado: o MI Playback adota a música onde o cursor está e prepara o fim dela.
Tocando fora de qualquer música do setlist (passagem de som), ele não mexe em nada.

### Convivência com o MI Stage Designer

O Stage Designer acompanha as regiões pelo nome, pela interface web do REAPER. O MI Playback
não renomeia nem move regiões, então os dois funcionam juntos: a luz segue a música que o
MI Playback disparou. Evite duas regiões com o mesmo nome (a checagem avisa).

## Desenvolvimento

```
MI Playback Manager.lua   janela: laço principal, troca de projeto, comandos das ações
Instalar no REAPER.lua    registra a janela e as ações na lista de ações
acoes/                    ações avulsas para pedal/MIDI/atalho (usam lib/comando.lua)
lib/motor.lua             transporte do show: GO, parada, loop, emenda, plano B, contas do set
lib/regioes.lua           lê as regiões (GUID, nome, número) e acha a região de cada item
lib/dados.lua             setlists guardados no projeto (ProjExtState, JSON)
lib/ui.lua                telas SHOW e MONTAR
lib/tema.lua              cores e fontes da identidade
lib/json.lua, util.lua    JSON mínimo; tempo, caixa alta com acento, uid
testes/teste_motor.lua    testes do motor contra um transporte simulado
```

Testes (não tocam no transporte de verdade; o resultado vai para `testes/resultado.txt`):

```sh
/Applications/REAPER.app/Contents/MacOS/REAPER -nonewinst "$PWD/testes/teste_motor.lua"
cat testes/resultado.txt
```

Cada item do setlist guarda o **GUID** da região (e o nome e o número como reserva), então
renomear ou renumerar regiões no REAPER não quebra o setlist.

## Identidade visual

Segue o guia em `~/memorias-idoneas-identidade/GUIA-DE-IDENTIDADE.md`: fundo Funeral
(`#111314`), texto Diagnóstico (`#E8E3D1`), cinzas de apoio, destaque por inversão
creme/preto, ITC Avant Garde (Medium nos textos, Demi nos rótulos, Bold no nome da música).
Sem a fonte instalada em `~/Library/Fonts`, cai na fonte do sistema.

> ⚠️ **Licença da fonte:** a ITC Avant Garde é comercial. Aqui ela só roda localmente, para uso da banda.
