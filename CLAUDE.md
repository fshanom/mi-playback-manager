# MI Playback Manager: memória do projeto

Extensão do REAPER (Lua 5.4 + ReaImGui 0.9) para montar setlists e disparar o VS ao vivo.
Cada região do projeto é uma música. Família `mi-*`; veja o README para o uso.

**Em andamento:** integração com o MI Stage Designer por MIDI (clock + SysEx no IAC "MI Show").
Contexto, testes e próximos passos em `INTEGRACAO-MI-SHOW.md`; protocolo em `PROTOCOLO-MI-SHOW.md`.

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
- No 1º quadro depois do play o `GetPlayPosition2` ainda é o antigo: todo play do motor passa por
  `tocar()`, e o `tick` espera a posição chegar perto do cursor (`M.play_desde`, até 0,25 s) antes de
  decidir a música. O MI Show também espera.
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

## MI Show (lib/mishow.lua)
- Só lê o motor; roda depois do `M.tick()` num `xpcall` próprio (se falhar, o show continua).
- O `motivo` sai da comparação com o quadro anterior. O que só o motor sabe vem em
  `M.dica_tocou` / `M.dica_parou` (GO, plano B, fim natural).
- `n` e `v` partem de `os.time()*100`: reabrir a janela não faz a sequência voltar.
- Toda edição do setlist precisa passar por `D.marcar()` (sobe `D.revisao`), senão não é mandada.
- Na tabela, campo vazio é `json.nulo` (nil some do JSON).

## Folha em PDF (lib/folha.lua, lib/pdf.lua)
- `pdf.lua` escreve o PDF em Lua puro (Windows-1252): sem programa de fora, vale no Windows. Embute a Avant Garde
  instalada (`PDF.usar_fontes`) ou cai em Helvetica. As fontes não vão no repositório (são comerciais).
- `marca.lua` tem o selo e a palavra SETLIST em vetor. Papel branco de propósito; creme só nas faixas e etiquetas.
- `folha.lua` monta a página a partir do motor (`M.lista`, `M.cronograma`), então exporta o setlist ativo.
- Duas versões em `F.montar(sl, versao)`: `producao` (completa) e `palco` (escala a letra até `ESCALA_MIN`
  para caber numa folha).
- `it.afinacao` (texto) e `it.drop` (semitons, 0 a 24) são só informação, não mandam MIDI; para mostrar, `D.som(it)`.
- A pausa não é um item do setlist: é da música anterior (`it.pausa`, `it.nota_pausa`) e aparece se `M.tem_pausa(i)`.
- `it.nota` pode ter várias linhas: em lista ou texto corrido, passe por `U.uma_linha`. Para o MI Show
  vai numa linha e cortada em 300 caracteres (o limite do Stage Designer).

## Pedalboard (lib/pedaleira.lua, lib/ui_pedaleira.lua, MI Pedalboard.lua)
- Na tela é "pedalboard" (pedido do Filipe); por dentro ficou `pedaleira` (módulos, ExtState, P_EXT) para
  não perder o que já está marcado nos projetos.
- Itens MIDI com `P_EXT:MI_PATCH` = id do preset; dados em `ProjExtState('MI_PLAYBACK', 'pedaleira')`
  e cópia em `ExtState` persistente (semente dos próximos projetos).
  Sem nenhuma das duas, ou com a lista vazia, vale `lib/patches_gp200.lua`; não trocar os ids dela.
- GP-200: CC0 = 0 é 01-A a 32-D, 1 é 33-A a 64-D (o contrário do manual), depois o PC.
- `acertar_trocas()` tem que ser idempotente (roda a cada mudança do projeto) e não cria undo, senão
  o ⌘Z trava nela.
- `I_MIDIHWOUT` = dispositivo << 5, só até o 31. A saída ligada só se sabe pelo `midiouts` do reaper.ini.
- Medido no REAPER 7.66: o chase manda a última troca antes do ponto, mesmo de outra região, e no mesmo
  instante a que começa ali (a certa chega por último). Loop e parada no fim não vazam a vizinha.
  CC com valor diferente de 0 volta a 0 ao parar (por isso o BPM é opcional).
- Adiantamento (`P.dados.adianto`, 40 ms, medido em 2026-12-30): `D_PLAY_OFFSET` só na PEDALBOARD, posto por `P.acertar_trocas`
  junto com o MIDI. `t.adianto` é quanto cada troca sai antes: 0 se colada em outra música (o MIDI vai para dentro do item, senão
  vaza no loop e na parada). Trecho de bloco, volume ou knob que acaba numa troca para antes de o patch sair.
- Trocas gravadas no play entram na faixa na hora do clique, na posição ouvida (`GetPlayPosition`), sem encaixe.
  Medido no 7.66: o REAPER só repete o mesmo patch, no mesmo instante; desfazer tocando volta ao anterior.
  O pad age no apertar (`IsItemClicked`), não no soltar.
- Aviso do Bluetooth: só com o receptor (`MidiPortA`) conectado. O Chocolate (`FootCtrlPlus`) tem o mesmo nome de
  porta no REAPER; quem diferencia é o `system_profiler`, em segundo plano.
- GP-200 medida pelo USB em 2026-12-29: CTL (CC 69) inverte a cada mensagem, com 127 ou 0; módulo (CC 56) obedece
  ao valor. Por isso só módulo entra na linha do tempo; trecho de CTL antigo fica vazio.
- Controles: pasta PEDALBOARD CTL (marca `ctl`, não manda nada) com uma faixa por controle (`ctl:<cc>`), criada no 1º uso por
  `P.criar_faixa_ctl(cc)`. `P.arrumar_faixas` (dentro de `acertar_trocas`) leva item colado na faixa errada para a certa e
  separa projetos da 0.8.0; não mexe em faixa muda. A 0.8.0 não entende projeto já separado.
- Volume e knobs: o que vale é o MIDI do item (editável à mão; as curvas são do REAPER). Nos módulos o MIDI é sempre refeito.
  Ao cortar um item, o REAPER recomeça o PPQ do 2º pedaço e põe ele mesmo o valor da curva no corte.
- `lib/efeitos.lua`: trechos de módulo, em faixas acima da PEDALBOARD: não inverter, senão
  o "desliga" de outra música chega depois do patch (chase na ordem das faixas). O manager também aponta a saída dela, por `P.acertar_saida`.
- Trecho `<cc>:1` = contrário do patch de onde começa (`preset.mod`, lido no escaneamento; os blocos do patch
  foram conferidos na GP-200 dele em 2026-12-29). Ao parar, o REAPER manda 0 nos CCs: `E.vigiar` (nas duas
  janelas) devolve o módulo que o patch traz ligado.
- Comando de módulo não se repete: um no começo do trecho e um 0,1 s depois de cada patch sair. Até 2026-12-30 ia a cada
  0,25 s e o Filipe ouviu o som cortar com o PRE. No play, loop ou pulo no meio do trecho o patch apaga o efeito, e
  `E.vigiar` manda de novo uma vez: precisa de uma das duas janelas aberta. Fora de trecho também: o "desliga" velho que o
  REAPER reenvia (mesmo de outra música) apagava o DLY e o RVB que o patch traz ligados (2026-12-31), embora saia antes do
  patch, com ou sem adiantamento (medido numa porta virtual). Só vai quando o velho difere do que vale ali.
- `lib/valores.lua`: volume do patch pelo knob 3 (CC 20) e knobs 1 e 2 (CC 16 e 18). Nunca usar o CC 7: ao parar, o REAPER 7.66 manda 127 nele.
  No CC 20 ele manda 0, e `ao_parar` devolve o do patch. A expressão (CC 11) ficou de fora: a GP-200 reaplica a
  posição do pedal físico a cada patch, e o 0 ao parar mudaria o volume.
  Os knobs 1 e 2 estavam vazios nos patches do show em 2026-12-29; cada barra só aparece se o patch usa o knob.
  O escaneamento lê bloco, parâmetro e valor (`preset.k1`, `k2`); a escala vem de `G.medir`, que manda 0 e 50 pelo
  dongle com o volume em 0 e lê a resposta no USB, e fica em `P.dados.faixas['<efeito>:<parâmetro>']`. As tabelas de
  parâmetros públicas são GPL-3: não copiar para cá.
- `lib/gp200.lua` (escanear): SysEx não oficial, só leitura; confere o número do patch na resposta e
  não importa nada se algo vier errado. `MIDI_GetRecentInputEvent` entrega blocos de 384 bytes. Funcionou
  na GP-200 dele em 2026-12-29; numa porta virtual o macOS corta depois de uns 100 KB (não é o REAPER).
- Testar sem encostar no REAPER aberto: `REAPER -newinst -cfgfile <pasta>/reaper.ini <script.lua>`.

## Instaladores e Windows
- Mac/Windows mexem no `reaper.ini` só com o REAPER fechado (ele regrava ao fechar), só na
  seção `[reaper]` (o nome pode vir em minúsculas!), só em `stopendofloop`, `smoothseek`
  (liga os bits 1|2 sem mexer nos outros) e `audiocloseinactive`; backup só quando muda,
  com nome que nunca sobrescreve outro. Windows lê/grava o ini em Latin-1 (byte a byte).
- `instalar-windows.ps1` precisa de UTF-8 **com BOM** e CRLF (PowerShell 5.1); `.bat` só ASCII.
  `.gitattributes` marca os dois como `-text`. Valide com o parser do PowerShell 7.
- Testar os instaladores numa pasta falsa: `--recursos <pasta>` / `-Recursos <pasta>`, e
  `MI_PM_IGNORAR_ABERTO=1` no Mac para não esperar o REAPER fechar.
- O código Lua roda no Windows: nada de caminho fixo do Mac (fontes procuradas nas pastas dos
  dois sistemas; atalho de salvar vem de `tema.atalho_salvar`).
- Zip de instalação: `./empacotar.sh` (git archive: nomes UTF-8, `.command` executável,
  sem testes/CLAUDE.md). `./empacotar.sh <arquivo...>` leva esses arquivos como estão na pasta, sem commit.
- O ReaImGui vai no pacote: além do binário em `UserPlugins`, precisa do `imgui.lua` em
  `Scripts/ReaTeam Extensions/API` (sem ele o `require 'imgui'` falha). SHA256 em `extensoes/SHA256SUMS`.
- O instalador se recusa a mexer num REAPER que já usa a extensão de outra pasta (o Mac de desenvolvimento).
- Guias: `documentos/*.html` + `guia.css`; `documentos/gerar.sh` faz os PDFs pelo Chrome. Mudou uma tela, um botão
  ou a versão que aparece neles? Refaça o print e os PDFs antes de empacotar.
- A Avant Garde não tem `‹ › ← →` (aparece `?`): na tela, use `<`, `>` e palavras.

## Dados
- Setlists em `ProjExtState('MI_PLAYBACK', 'dados')` (JSON) — vão junto no .RPP.
- Música atual em `ExtState('MI_PLAYBACK', 'atual:<arquivo do projeto>')` (não persistente).
- Comandos das ações: `ExtState('MI_PLAYBACK', 'cmd')` (fila separada por `;`);
  batimento da janela em `ExtState('MI_PLAYBACK', 'vivo')`.
