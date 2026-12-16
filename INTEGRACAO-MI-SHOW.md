# Integração MI Playback Manager ↔ MI Stage Designer (contexto de desenvolvimento)

Arquivo para retomar o trabalho numa nova sessão do Claude Code. Junto com ele:
**[PROTOCOLO-MI-SHOW.md](PROTOCOLO-MI-SHOW.md)** (a proposta do protocolo, v1).

> Para retomar: *"Leia ~/DEV/mi-playback-manager/INTEGRACAO-MI-SHOW.md e o PROTOCOLO-MI-SHOW.md
> e continue a integração MI Show pelo próximo passo."*

Última atualização: 16/12/2026.

## Objetivo

O Stage Designer (luz, visual e letras) seguir o show disparado pelo MI Playback **sem polling** e
**sabendo o setlist**: música atual e próxima, como cada uma termina, pausa ou parada, emenda. Os dois
apps passam a compartilhar o repertório (setlist e regiões) a partir do projeto do REAPER.

## Como era antes (o que motivou)

- Os dois **não se falavam**. O único elo eram os **nomes das regiões** do REAPER.
- O Stage Designer (`mi-stage-designer/lib/reaper.mjs`) faz polling da **interface web** do REAPER:
  `TRANSPORT` a cada 50 ms e `REGION` a cada 1 s, em `127.0.0.1:<porta>` (padrão 8080). Entre as
  respostas, estima a posição pelo relógio. `lib/motor.mjs` acha a música pelo nome normalizado da
  região (`musicaDaRegiao`) e escolhe a cue por `pos − regiao.inicio` em **segundos**
  (`cue.tempo`, com `musica.bpm` e `musica.offset`). `lib/visual-vivo.mjs` e as Letras usam a mesma conexão.
- O `reaper.comando` do Stage Designer manda `SET/POS` + play/stop direto pro transporte, **passando
  por fora do MI Playback**.
- O MI Playback só guarda estado em ExtState (`atual:<arquivo>`, `cmd`, `vivo`) e o setlist no
  `ProjExtState('MI_PLAYBACK','dados')`, com o **GUID** de cada região.
- Limitações: o Stage Designer não sabe a próxima nem como termina; pausa = parada (cai na cena de
  espera); ligação só pelo nome.
- **Nesta máquina a porta 8080 não respondeu** durante a sessão (a interface web pode estar desligada).

## Decisões tomadas

1. **Integrar por MIDI**, num barramento IAC próprio, **MI Show**:
   - o **REAPER** manda **MIDI clock + SPP** (nativo) → tempo e posição;
   - o **MI Playback** manda **SysEx** (`reaper.SendMIDIMessageToHardware`, existe na 7.66) →
     significado (estado do show e o setlist).
2. **Não reescrever o Stage Designer** em outra linguagem. Ele tem ~14 mil linhas, 11 mil de interface
   (abas, painel do iPad, 16 cenas WebGL, letras). O que faltava era só **entrada MIDI no Node**: um
   helper nativo CoreMIDI no padrão do `native/dmxout.c`. O motor a 40 quadros/s (25 ms) cabe no Node.
3. O setlist **continua dentro do .RPP** (fonte da verdade). O MI Playback manda uma cópia por SysEx;
   o Stage Designer guarda só o que é dele (cues, visual) ligado ao **GUID** da região.
4. Protocolo v1: ver **PROTOCOLO-MI-SHOW.md**. Na v1 a comunicação é de mão única
   (MI Playback/REAPER → Stage Designer).

## O que já foi feito

### mi-stage-designer
- **`native/midiin.c`**: entrada CoreMIDI.
  - `midiin --listar` lista as entradas;
  - `midiin "<nome>"` escuta uma entrada pelo nome de exibição (ex.: `Driver IAC MI Show`), reconecta
    quando ela some e volta, sai quando o stdin fecha.
  - Stdout, separado por TAB: `fonte <nome>`, `sumiu <nome>`, `m <atraso_us> <bytes hex>`.
  - `atraso_us` = há quanto tempo a mensagem chegou (timestamp do CoreMIDI). **O relógio do CoreMIDI
    (mach_absolute_time) NÃO é o do Node** (`process.hrtime`/`performance.now`): o Node faz
    `agora − atraso`.
  - Pacote grande (SysEx) sai em linhas de até 256 bytes; quem junta é o JS.
- **`scripts/espiar-midi.mjs`**: mostra o que chega traduzido (clock → BPM e semínimas, SPP, START,
  CONTINUE, STOP, MTC, SysEx). Avisa engasgo do clock. SysEx `F0 7D <json> F7` com `{"passo":…}` vira
  um cabeçalho; com `{"p":seg,"b":qn,"ps":playstate}` vira uma **referência do REAPER** comparada com
  o clock (✓/✗).
  Uso: `node scripts/espiar-midi.mjs ["Driver IAC MI Show"] [arquivo.log]` ou `--listar`.
  > Ao implementar o protocolo, atualizar o espião pro cabeçalho novo `F0 7D 4D 49 01` e pros
  > pedaços `7E` (hoje ele entende `F0 7D <json> F7`, o formato do teste).
- `package.json`: scripts `build:midi` e `espiar-midi`. `.gitignore`: `native/midiin`.
- Testado com uma fonte MIDI virtual (CoreMIDI `MIDISourceCreate`): hot-plug, clock, SPP, start,
  stop, continue, MTC, SysEx de 600 bytes, SysEx com `ç`.

### mi-playback-manager
- **`PROTOCOLO-MI-SHOW.md`**: protocolo v1 (Filipe liberou o começo da implementação em 16/12/2026).
- **`lib/mishow.lua`**: o envio (estado e setlist).
- **`testes/roteiro_clock_mi_show.lua`**: roteiro automático do teste no REAPER real (abaixo).
- **`testes/resultado_clock_mi_show.log`**: log do espião no teste (sem os resets de canal).
- Este arquivo.

## Ambiente desta máquina

- REAPER **7.66** (macOS arm64). Projeto: `/Volumes/PROJETOS/Memórias Idôneas/Repertório Memórias
  Idôneas/Show OQPF/Show OQPF.RPP`, 18 regiões, 52 marcadores de tempo (BPM muda por música,
  compassos 4/4, 5/4, 6/4).
- IAC: `Barramento 1`, `MI Show` (criado nesta sessão). No REAPER: **saída MI Show = dispositivo 32**,
  habilitada, com clock/SPP (`reaper.ini`: `midiouts_h=1`, `midiouts_clock_h=1`); **entrada MI Show =
  dispositivo 51** (`midiins_h=0`, desligada).
- `stopendofloop=1`, `smoothseek=3`, `audiocloseinactive=0`.
- Roteamento que importa para testes: a track **"Drums" manda áudio direto pra placa (hw send) e não
  passa pelo master**; a track **"Luz MIDI"** manda MIDI pro IAC Barramento 1. Master mudo **não**
  silencia o show: mutar master + Drums + Luz MIDI.
- Sem permissão de captura de tela nem de acessibilidade para o Claude: não dá para ver janelas do
  REAPER (diálogo de erro de script, por exemplo).
- Setlist ativo "Show OQPF" (16 itens): A Tela (segue) → Chuva de Tinta (para) → Suspiro de Jó →
  O Que Posso Fazer → Lutar ou Fugir → Movediça (segue, **contígua**) → Anestesiado → Suspenso (segue)
  → Renovação (segue) → Máximas (segue) → Cegueira → Memórias Idôneas (segue) → Norte → Monopólio da
  Verdade → O Insensato → Culto ao Eu. *Faces* e *Sul* estão fora do setlist.

## Resultado do teste (o que o REAPER manda pelo clock)

Rodado pelo `roteiro_clock_mi_show.lua`, com o MI Playback aberto e tudo mudo.

| Situação | O que chegou | Clock contra a posição real |
|---|---|---|
| GO / PLAY | reset nos 16 canais + SPP + CONTINUE | ✓ ~0,04 semínima (~20 ms) |
| PARAR | STOP + SPP onde parou | ✓ |
| PAUSA / CONTINUA | STOP + SPP, depois CONTINUE | ✓, mas **igual à parada** |
| Emenda com pulo (A Tela → Chuva de Tinta) | STOP + SPP + CONTINUE no mesmo instante do pulo | ✓ |
| LOOP voltando ao início | igual à emenda | ✓ |
| Para no fim | STOP; depois um SPP no começo da próxima (o MI Playback move o cursor) | ✓ |
| Emenda contígua (Movediça → Anestesiado) | nada: o clock só muda de 95 para 128 BPM | ✓ |
| Cursor andando parado | SPP | ✓ |
| Depois da semínima 4096 (Suspenso, O Insensato) | **o SPP dá a volta** (mod 4096) | ✗ errado por 4096 / 8192 |

Tremida do clock: 1–2 ms. Ele segue o mapa de tempo.
Conclusão: **o clock dá o tempo; a música e a pausa precisam do SysEx do MI Playback.**

## Armadilhas já pegas

- **SPP só vai até 16383 semicolcheias = 4096 semínimas** e dá a volta. Tempo na música =
  `((qn_clock − qn_inicio) mod 4096 + 4096) mod 4096`; nenhuma música do show passa de 780 semínimas.
- **Pausa e parada são iguais no clock.** STOP + SPP + CONTINUE juntos (< 10 ms) é **pulo**, não parada.
- A cada play o REAPER manda **reset** (CC 120/123/64 e pitch bend no centro nos 16 canais): ignorar,
  ou desligar o reset na saída MI Show.
- **SysEx só aceita bytes < 0x80**: o JSON vai em ASCII com `\uXXXX`. Use
  `json.encode_ascii`.
- O clock fica ~20 ms atrás ou à frente da referência pelo script; cabe num quadro DMX (25 ms).
- **Rodar script no REAPER aberto:** `/Applications/REAPER.app/Contents/MacOS/REAPER -nonewinst
  <caminho absoluto>.lua`. Uma vez o script não rodou (sem saída, talvez com uma janela de erro no
  REAPER); rodar por um lançador com `pcall(dofile, '<script>')`, gravando `ok/err` num arquivo,
  funcionou sempre e mostra o erro.
- Testes no REAPER real mudam o estado do MI Playback: a música atual (o roteiro termina em
  *O Insensato*; dá pra voltar com 14 `anterior` pela fila `cmd`), as tocadas e o tempo de palco.
  **Não salvar o projeto** depois de um teste (ele já estava marcado como alterado antes).
- O `atexit` do roteiro devolve os mudos e o cursor mesmo se o script quebrar no meio.

## Como rodar o teste de novo

1. Show OQPF aberto, MI Playback aberto.
2. Terminal 1: `cd ~/DEV/mi-stage-designer && npm run build:midi && node scripts/espiar-midi.mjs
   "Driver IAC MI Show" /tmp/midi-teste.log`
3. Terminal 2: `/Applications/REAPER.app/Contents/MacOS/REAPER -nonewinst
   "$HOME/DEV/mi-playback-manager/testes/roteiro_clock_mi_show.lua"` (leva ~95 s).
   Antes de tocar, o roteiro confere se o projeto é o Show OQPF e se a saída 32 é a MI Show.
4. Ctrl+C no espião. Linhas `✗` = o clock discorda do REAPER.

## Decisões em aberto (perguntar ao Filipe)

1. **Cues em semínimas**, a partir do começo da região, no lugar de segundos. Recomendado: a gravação
   já encaixa na batida. Migração: `qn = (tempo − offset) × bpm / 60` por música. Muda a edição na
   aba Músicas.
2. **GO conjunto (Stage Designer → MI Playback)** fica para a v2. Opções: MIDI num 2º barramento
   ligado só para *control messages* (conferir se o `MIDI_GetRecentInputEvent` vê), OSC rodando a
   ação `MI Playback - GO`, ou interface web `SET/EXTSTATE` sob demanda.
3. **Interface web do REAPER como plano B**, desligada por padrão no Stage Designer.

## Próximos passos

### 1. MI Playback (manda) — feito em 16/12/2026
- [x] `lib/json.lua`: `encode_ascii` e `json.nulo`.
- [x] `lib/mishow.lua`: acha a saída, manda `estado` e `setlist`, divide em pedaços.
- [x] Ligado no `quadro_motor()`; `motivo` por comparação entre quadros + `M.dica_*` do motor.
- [x] Versão do setlist, checagem, testes simulados (`testes/teste_motor.lua`), README.
- [x] SysEx medido: até 60.000 bytes inteiros. Setlist real do Show OQPF: 5,8 KB, 5 ms para montar e
  mandar; quadro sem novidade, 0,008 ms.
- [x] Show **tocando** no REAPER real (`testes/resultado_mishow.log`): emenda, contígua, loop, pausa,
  continua, parada e fim natural certos; o `estado` chega 0–35 ms depois do clock.
- [x] Achado no teste: no 1º quadro do play o `GetPlayPosition2` ainda é o antigo, e o `go`/`play` saía
  com posição (e às vezes música) errada. O motor agora espera a posição ficar certa
  (`M.play_desde`) e o `mishow.lua` espera junto. No motor, a mesma causa perdia o LOOP ligado antes
  do GO e podia marcar a música errada como tocada.
- [x] Correção conferida no REAPER real: todo `go`/`play` sai uma vez só, com música e posição certas,
  e o LOOP ligado antes do GO continua ligado (passo J do roteiro).
- Para o receptor: no play, o `estado` pode chegar **antes** do SPP + CONTINUE (até ~60 ms).
  `testes/captura_mishow.txt` tem os bytes crus do teste (`segundos<TAB>hex`), boa base para o parser.

### 2. Stage Designer (recebe) — feito em 16/12/2026
- [x] `lib/midi-show.mjs`: helper, parser, clock, SPP com volta, pulo, pausa, contígua, batimento.
  Testado com os bytes gravados do REAPER real: erro máximo de 25 ms (138 referências).
- [x] `lib/fonte-show.mjs`: MI Show na frente, interface web de reserva, mesma interface de antes
  (posição em segundos), então motor, visual e letras não mudaram.
- [x] Pausa mantém a cena da cue. *Do Reaper* importa pelo SysEx, já com o BPM.
- [x] Ajustes: liga/desliga e status. `build:midi` no app e `native/midiin` no pacote. Espião no formato novo.
- [x] Os dois juntos, tocando no REAPER real (roteiro, cue no começo e 4 s antes do fim de cada música):
  todas as cues na hora certa; posição a no máximo 23 ms da do REAPER (mediana 7 ms, 140 medidas).
- [x] App gerado e instalado em 16/12/2026, com o `midiin` dentro (o anterior está em `mi-stage-designer/dist/anterior-2026-12-15`).
- [x] Botão *Sincronizar* nas abas Músicas e Show: busca o setlist na hora e explica quando não chega.
- [x] Testes do Filipe no app, com tudo ok (16/12/2026).
- [x] Repertório automático (`lib/repertorio.mjs`): o setlist recebido cria e ordena as músicas. Ordem só
  no MI Playback; cues só no Stage Designer; nunca apaga música nem cue (sai do setlist → "Fora do setlist").
  Setlist vazio também troca (já foi ignorado, e parecia que a troca não chegava). Conferido com o setlist real (16 músicas).
- [x] Música ligada por **GUID**, com o nome de reserva (outro projeto, cadastro à mão).
- [x] Próxima música marcada como "A seguir" no repertório da aba Show.
- [x] Decidido e feito: luz em semínimas, presa à parte (GUID do marker).

### 3. Linha do tempo de luz — 16/12/2026, testada pelo Filipe
- [x] MI Playback: `lib/mapa.lua` manda partes (markers), compassos e andamento de cada região. Lido do
  Show OQPF real em 1,4 ms, com os 5/4 e 6/4 e os BPMs de *Movediça* certos.
- [x] Stage Designer: `public/mapa.js` (conta igual no motor e na tela), `public/linha-do-tempo.js`,
  `public/editar-luz.js`. O leitor MIDI converte batida em segundo pelo mapa (antes era uma reta na
  região, e a posição desviava em música que muda de BPM).
- [x] Testado pelo Filipe com o MI Playback novo e o REAPER.
- [ ] Ideia seguinte: clicar na linha do tempo move o cursor do REAPER (precisa do caminho de volta).
