# MI Playback Manager: memória do projeto

Extensão do REAPER (Lua 5.4 + ReaImGui 0.9) para montar setlists e disparar o VS ao vivo.
Cada região do projeto é uma música. Família `mi-*`; veja o README para o uso.

## Idioma e tom
- Tudo em **pt-BR**: código, variáveis, commits (`tipo(escopo): descrição`), UI e docs.
- Textos da UI curtos; rótulos em caixa alta (fonte Demi).

## Regras do motor (lib/motor.lua) — não quebrar
- **Quem faz parada/loop/emenda é o REAPER**, não o laço do script (30 Hz não é preciso):
  para = loop points na região + repeat off + `stopendofloop`; loop = repeat on;
  emenda = loop points na região + `GoToRegion` 4 s antes do fim (smooth seek);
  emenda contígua = loop points limpos, sem `GoToRegion`.
- Medido no REAPER 7.66 (veja o cabeçalho de `motor.lua`): seek pendente vence loop/stop;
  re-chamar `GoToRegion` troca o destino; `GoToRegion(própria região)` = loop de uma vez;
  stop cancela o pendente; `GoToRegion` para região contígua não faz nada (o stop venceria).
- O script só corrige se o REAPER falhar (plano B com aviso). Se o script morrer, as paradas
  continuam e nenhuma emenda segue para a música errada.
- **Pausa não é parada** (`GetPlayState` = 2): não chama `ao_parar`. Ao continuar,
  `ao_comecar(pos, true)` mantém `armado_real` e zera `armado_uid`, para re-pedir o
  `GoToRegion` (funciona se o REAPER manteve ou descartou o seek na pausa; os dois casos
  estão nos testes). Conferido no REAPER real: pausa/continua, pausa com emenda armada,
  LOOP ligado durante a pausa.
- Fim natural é detectado pela posição estimada (última vista + relógio × playrate), porque
  depois do stop o REAPER devolve o cursor para onde o play começou.
- Decisões usam `GetPlayPosition2` (bloco em processamento); a tela usa `GetPlayPosition`.
- O estado do motor referencia itens por `uid` (o setlist pode ser reordenado tocando).
- Parado, o motor não mexe em loop points (para não brigar com a edição/time selection);
  só no GO, no play e quando uma música termina.

## ReaImGui 0.9
- `require 'imgui' '0.9'`. `End*`/`EndChild` só quando o `Begin*` devolveu true.
- Assinaturas: `~/Library/Application Support/REAPER/Data/reaper_imgui_doc.html`.
- Fontes criadas e anexadas uma vez (`tema.fontes`); se a tela quebrar, o contexto é recriado.

## Testar
- `testes/teste_motor.lua` roda o motor contra um REAPER simulado (ambiente isolado: função
  não simulada dá erro em vez de chamar o REAPER real). Rode dentro do REAPER com
  `REAPER -nonewinst <caminho absoluto>`; o resultado vai para `testes/resultado.txt`.
- O simulador codifica o comportamento esperado do REAPER; mudanças no transporte pedem
  conferência no REAPER de verdade (master mudo).
- Armadilha já pega: `pcall(f)` devolve `ok, ret1, ret2` — `GetSetProjectInfo_String` tem dois retornos.

## Transporte manual
- PARAR no meio deixa o edit cursor onde a música parou (o REAPER o devolveria ao início do
  play); PLAY continua dali. DO COMEÇO = stop + cursor no início + play (o seek suave
  esperaria o fim da região) e cancela emenda pendente.
- Pausado, ANTERIOR/PRÓXIMA viram parada (`sair_da_pausa`) e deixam a nova no começo.

## MIDI (lib/midi.lua)
- `MIDI_GetRecentInputEvent(i)`: i=0 é o mais novo; o retval é um número de sequência.
- O projeto da banda manda MIDI de volta como entrada (REAPER Loopback, IAC "Luz"): o
  aprender ignora essas entradas e o disparo exige o mesmo **nome** de dispositivo.
- Mapa em `ExtState('MI_PLAYBACK', 'midi')` persistente (global, não por projeto).
- Testar sem controlador: `StuffMIDIMessage(0, ...)` entra como "Virtual MIDI Keyboard".
- MIDI de entrada é processado na thread de áudio: com `Audio_IsRunning() == 0` nada chega.
  `audiocloseinactive=1` fecha o áudio parado em segundo plano — a checagem avisa e desliga.

## Dados
- Setlists em `ProjExtState('MI_PLAYBACK', 'dados')` (JSON) — vão junto no .RPP.
- Música atual em `ExtState('MI_PLAYBACK', 'atual:<arquivo do projeto>')` (não persistente).
- Comandos das ações: `ExtState('MI_PLAYBACK', 'cmd')` (fila separada por `;`);
  batimento da janela em `ExtState('MI_PLAYBACK', 'vivo')`.
