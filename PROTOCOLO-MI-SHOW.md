# Protocolo MI Show (v1)

Como o MI Playback Manager e o REAPER contam ao MI Stage Designer o que está acontecendo no
show, **sem polling**. Tudo passa por um barramento IAC chamado **MI Show**, no mesmo Mac.

```
REAPER ──── MIDI clock + SPP ────┐
                                 ├──► IAC "MI Show" ──► Stage Designer (native/midiin)
MI Playback ── SysEx (estado) ───┘
```

- **O REAPER dá o tempo:** clock (24 por semínima) e SPP, nativos, com precisão do áudio.
- **O MI Playback dá o significado:** qual música, qual é a próxima, como termina, pausa ou parada,
  emenda armada, e o setlist inteiro.

Nenhum dos dois depende do outro para funcionar: sem o MI Playback, o clock continua chegando;
sem o Stage Designer, o MI Playback manda para o nada.

## O que o teste mostrou (REAPER 7.66, Show OQPF, 16/12/2026)

| Situação | O que chega pelo clock |
|---|---|
| GO / PLAY | SPP + CONTINUE |
| PARAR | STOP + SPP (onde parou) |
| PAUSA / CONTINUA | STOP + SPP, depois CONTINUE (**igual à parada**) |
| Emenda com pulo / LOOP voltando | STOP + SPP + CONTINUE no mesmo instante do pulo |
| Emenda contígua | nada (o clock só muda de andamento) |
| Cursor andando parado | SPP |
| A cada play | reset nos 16 canais (CC 120/123/64, pitch bend) — ignorar |

Clock contra a posição real: ~0,04 semínima (~20 ms), tremida de 1–2 ms, segue o mapa de tempo.
**O SPP dá a volta em 4096 semínimas** (16384 semicolcheias): no Show OQPF, de *Suspenso* em diante
a posição chega errada por 4096 ou 8192. Por isso a música vem do SysEx (abaixo).

## Configuração (uma vez)

1. *Configuração de Áudio e MIDI → Estúdio MIDI → Driver IAC*: porta **MI Show**.
2. REAPER, *Preferences → Audio → MIDI Devices*:
   - saída **MI Show**: habilitada, com **Send clock/SPP**;
   - entrada **MI Show**: **desligada** (senão o REAPER recebe de volta o que mandou).
3. A checagem do MI Playback avisa se a saída sumir (só em quem já usou o MI Show).

## Unidade de posição: semínimas do projeto (QN)

Todas as posições musicais são em **semínimas desde o início do projeto** (`TimeMap2_timeToQN`),
a mesma unidade do clock: `qn = SPP / 4 + clocks desde o SPP / 24`.
Posições em segundos vão junto (`seg`) para a tela e para conferência.

Dentro de uma música: `qn_na_musica = ((qn_clock − musica.qn[1]) mod 4096 + 4096) mod 4096`.
Vale porque nenhuma música chega perto de 4096 semínimas (no Show OQPF, nenhuma passa de 780).

## SysEx

```
F0 7D 4D 49 01 <JSON> F7
   │  └─┬─┘ │
   │    │   └ versão do protocolo (1). Outra versão: ignorar a mensagem.
   │    └ "MI"
   └ 7D = fabricante "não comercial" (uso privado)
```

- O JSON vai **só em ASCII**: acento e qualquer caractere fora do ASCII viram `\uXXXX`
  (par substituto acima de U+FFFF). Assim todo byte fica abaixo de 0x80, como o SysEx exige.
  O `lib/json.lua` ganha um modo `ascii` para isso.
- **Mensagem grande** (> 1000 bytes de JSON) vai em pedaços:
  `F0 7D 4D 49 01 7E <id> <i> <n> <pedaço do JSON> F7`
  (`7E` nunca começa um JSON; `id` 0–127 identifica a mensagem, `i` é o pedaço a partir de 0,
  `n` o total). O receptor junta os `n` pedaços do mesmo `id`; pedaço faltando = descarta.

### `estado` — a cada mudança e a cada 1 s (batimento)

```json
{
  "t": "estado", "n": 1834, "v": 17, "motivo": "emenda",
  "transporte": "tocando",
  "qn": 780.29, "seg": 368.637,
  "atual": {
    "uid": "2936cd9c2ee5", "guid": "{F8F0EB62-…}", "nome": "Chuva de Tinta",
    "qn": [780, 1416], "seg": [368.504, 657.595], "fim": "para"
  },
  "proxima": {
    "uid": "3ad2c0bda210", "guid": "{…}", "nome": "Suspiro de Jó",
    "qn": [1432, 2108], "seg": [664.868, 944.592], "entrada": "go"
  },
  "armada": false,
  "fora": false
}
```

| Campo | |
|---|---|
| `n` | sequência (cresce sempre; o receptor descarta `n` menor que o último). Parte do relógio do Mac, então continua crescendo quando a janela é reaberta |
| `v` | versão do setlist (muda a cada edição); diferente da cópia do Stage Designer = esperar o próximo `setlist` |
| `motivo` | `go`, `play` (play do REAPER), `parou`, `fim` (parou no fim da música), `pausou`, `continuou`, `emenda`, `contigua`, `loop`, `troca` (a atual mudou parada ou por cursor mexido, ou entrou/saiu de `fora`), `proxima` (mudou a próxima, como a atual termina ou `armada`), `cursor` (mexeram no cursor, sem tocar), `setlist`, `batida` |
| `transporte` | `tocando`, `pausado`, `parado` |
| `qn`, `seg` | onde o REAPER estava ao mandar (confere o clock; detecta clock desligado) |
| `atual.fim` | `para`, `segue`, `loop`, `ultima` |
| `proxima.entrada` | `emenda` (pulo), `contigua` (a timeline segue), `go` (espera o GO); `proxima` = `null` na última. Com `atual.fim` = `loop`, é como ela entra quando o loop for solto |
| `armada` | o pulo da emenda já foi pedido ao REAPER (últimos 4 s) |
| `comandos` | versão dos comandos aceitos do Stage Designer (2); sem o campo = MI Playback antigo, não manda nada |
| `fora` | tocando fora de qualquer música do setlist (passagem de som) |

### `setlist` — ao mudar (setlist, regiões ou projeto) e a cada 5 s

```json
{
  "t": "setlist", "v": 17, "proj": "Show OQPF",
  "id": "2487be09c7c4", "nome": "Show OQPF", "pausa_padrao": 15,
  "itens": [
    { "uid": "439b1e339e54", "guid": "{74C520CB-…}", "nome": "A Tela + Sobre a Tela",
      "qn": [16, 764], "seg": [7.559, 360.945],
      "fim": "segue", "loop": false, "pular": false, "pausa": null, "nota": "" }
  ],
  "regioes": [
    { "guid": "{74C520CB-…}", "num": 1, "nome": "A Tela + Sobre a Tela",
      "qn": [16, 764], "seg": [7.559, 360.945], "bpm": 127,
      "partes": [ { "guid": "{…}", "nome": "Refrão 1", "qn": 144, "seg": 68.031 } ],
      "tempo": [ [16, 7.559, 127] ],
      "compassos": [ [16, 4, 4] ] }
  ]
}
```

Item cuja região sumiu do projeto vai com `qn` e `seg` nulos.

`regioes` traz **todas** as regiões do projeto (não só as do setlist): é dali que o Stage Designer
cria as músicas (*Do Reaper*) sem a interface web.

Cada região leva o mapa da música (`lib/mapa.lua`), em posições do projeto:

| Campo | |
|---|---|
| `partes` | os markers dentro da região (menos os que começam com `!` ou `=`), com o GUID |
| `tempo` | `[qn, seg, bpm]`: entre um ponto e outro o andamento é constante; mudança gradual vira um ponto por semínima. O primeiro é o começo da região |
| `compassos` | `[qn, num, den]` a cada troca de fórmula, no começo do compasso |

São campos a mais na v1: receptor antigo ignora, e sem eles o Stage Designer fica com o último mapa. O Show OQPF inteiro dá uns 5 KB (5 pedaços).

## Como o Stage Designer junta as duas coisas

1. **Tempo:** do clock. BPM pela média dos últimos 24 intervalos.
2. **Música, a cada SPP:** procura, nesta ordem, `atual`, `proxima`, os itens do setlist e as regiões,
   a primeira em que `(qn_spp − qn[1]) mod 4096` cai dentro da duração. Assim o pulo da emenda troca
   a música **na hora**, antes de o `estado` do MI Playback chegar (~30 ms depois).
3. **Emenda contígua:** passou do fim da `atual`, `atual.fim` é `segue` e `proxima.entrada` é
   `contigua` → troca.
4. **STOP + SPP + CONTINUE juntos (< 10 ms)** = pulo, não parada.
5. **STOP sozinho:** espera até 100 ms pelo `estado`: `pausado` mantém a cena
   da cue (os efeitos seguem no andamento); `parado`
   (ou nada chegou) vai para a cena de espera.
6. **O `estado` manda:** quando chega, corrige o que o passo 2 adivinhou.

### Se algo falhar

| Falha | O que acontece |
|---|---|
| MI Playback fechado ou travado (sem batimento por 3 s) | Stage Designer segue só no clock, com a última cópia do setlist (passo 2), e avisa. Pausa vira parada. |
| Stage Designer fechado | Nada: o MI Playback manda para o nada. |
| Barramento MI Show ausente | MI Playback avisa na checagem; Stage Designer fica "esperando o MI Show". |
| Clock desligado no REAPER | `estado.qn` anda e o clock não: o Stage Designer avisa. |

## Consequências no Stage Designer (fora do protocolo)

- Música ligada pelo **GUID** da região (nome fica de reserva).
- **Cues em semínimas** a partir do começo da região, no lugar de segundos. A gravação já encaixa na
  batida mais próxima; a migração é `qn = (tempo − offset) × bpm / 60` por música.
- `lib/reaper.mjs` (interface web) fica de reserva: entra sozinho sem o MI Playback.

## Em aberto

1. ~~Tamanho máximo de SysEx~~: medido em 16/12/2026 (REAPER 7.66, IAC), 60.000 bytes chegam
   inteiros. Os pedaços de 1000 bytes ficam, com folga.
2. ~~Comandos do Stage Designer para o MI Playback~~: pela interface web do REAPER,
   `SET/EXTSTATE/MI_PLAYBACK/cmd/<comando>` (a mesma fila das ações avulsas, lida a cada quadro).
   Comandos: `go`, `pausar` (só pausa, nunca dispara), `parar`, `comeco`, `anterior`, `proxima` e
   `selecionar-<uid do item>` (tocando, muda só a próxima), `ir-<uid>-<ms>` (cursor nesse ponto da
   música; tocando, não faz nada) e `tocar-<uid>-<ms>` (toca dali, mesmo já tocando). O Stage Designer só manda com o
   `estado` chegando e com `comandos` nele; ao abrir, a janela descarta o que sobrou na fila.
3. Um mesmo projeto aberto em duas abas do REAPER: o MI Playback só fala da aba ativa (como hoje).
