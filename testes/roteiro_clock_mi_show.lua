-- Roteiro do teste do clock MIDI no Show OQPF, com o MI Playback Manager aberto.
-- Rodar junto com o espião do Stage Designer (veja INTEGRACAO-MI-SHOW.md):
--   cd ~/DEV/mi-stage-designer && node scripts/espiar-midi.mjs "Driver IAC MI Show" <log>
--   REAPER -nonewinst "<caminho absoluto deste arquivo>"
-- O resultado do REAPER vai para testes/roteiro_clock_mi_show.txt.
-- Silencia master, Drums (saída direta para a placa) e Luz MIDI; devolve tudo no fim (atexit).
-- Manda pela saída MI Show (32) SysEx F0 7D <json> F7 com o passo e a posição real do REAPER.

local SAIDA = 32
local LOG = debug.getinfo(1, 'S').source:match('^@(.*[/\\])') .. 'roteiro_clock_mi_show.txt'
local proj = 0
local flog = io.open(LOG, 'w')
local function L(s) flog:write(string.format('%8.3f  %s\n', reaper.time_precise(), s)); flog:flush() end

-- confere que é o projeto certo e que a saída é a MI Show
local _, arquivo = reaper.EnumProjects(-1)
local ok, nomeSaida = reaper.GetMIDIOutputName(SAIDA, '')
if not arquivo:find('Show OQPF.RPP', 1, true) or not ok or not nomeSaida:find('MI Show', 1, true) then
  L('ABORTADO: projeto ' .. tostring(arquivo) .. ' / saída ' .. tostring(nomeSaida))
  flog:close()
  return
end

local function regiao(idx)
  local _, nm, nr = reaper.CountProjectMarkers(proj)
  for i = 0, nm + nr - 1 do
    local _, isr, ini, fim, _, n = reaper.EnumProjectMarkers3(proj, i)
    if isr and n == idx then return { ini = ini, fim = fim } end
  end
  error('região ' .. idx .. ' não existe')
end
local ATELA, CHUVA, MOVEDICA, SUSPENSO, INSENSATO = regiao(1), regiao(2), regiao(6), regiao(8), regiao(17)

local function sysex(json) reaper.SendMIDIMessageToHardware(SAIDA, '\240\125' .. json .. '\247') end
local function marca(txt) L(txt); sysex('{"passo":"' .. txt .. '"}') end
local function cmd(c)
  local fila = reaper.GetExtState('MI_PLAYBACK', 'cmd')
  reaper.SetExtState('MI_PLAYBACK', 'cmd', (fila ~= '' and (fila .. ';') or '') .. c, false)
end

-- silêncio (e o estado anterior, para devolver)
local master = reaper.GetMasterTrack(proj)
local mudos = {}
local function mutar(tr)
  mudos[#mudos + 1] = { tr = tr, antes = reaper.GetMediaTrackInfo_Value(tr, 'B_MUTE') }
  reaper.SetMediaTrackInfo_Value(tr, 'B_MUTE', 1)
end
mutar(master)
for i = 0, reaper.CountTracks(proj) - 1 do
  local tr = reaper.GetTrack(proj, i)
  local _, nome = reaper.GetTrackName(tr)
  if nome == 'Drums' or nome == 'Luz MIDI' then mutar(tr) end
end
local cursorAntes = reaper.GetCursorPosition()

local devolvido = false
local function devolver()
  if devolvido then return end
  devolvido = true
  if reaper.GetPlayState() & 1 == 1 or reaper.GetPlayState() & 2 == 2 then reaper.OnStopButton() end
  for _, m in ipairs(mudos) do
    if reaper.ValidatePtr(m.tr, 'MediaTrack*') then reaper.SetMediaTrackInfo_Value(m.tr, 'B_MUTE', m.antes) end
  end
  reaper.SetEditCurPos(cursorAntes, true, false)
  L('devolvido: mudos e cursor')
  flog:close()
end
reaper.atexit(devolver)

local function ir(pos) reaper.SetEditCurPos(pos, true, false) end
local passos = {
  { 0.5, function() marca('inicio (mudos: master, Drums, Luz MIDI)'); if reaper.GetPlayState() ~= 0 then reaper.OnStopButton() end end },
  { 1.5, function() ir(ATELA.ini + 20); marca('A: GO em A Tela, 20 s depois do inicio'); cmd('go') end },
  { 7.5, function() marca('A: PARAR'); cmd('parar') end },
  { 9.0, function() marca('B: GO de novo (continua de onde parou)'); cmd('go') end },
  { 12.0, function() marca('C: PAUSA'); cmd('pausa') end },
  { 13.5, function() marca('C: CONTINUA'); cmd('pausa') end },
  { 16.5, function() marca('C: PARAR'); cmd('parar') end },
  { 18.0, function() ir(ATELA.fim - 8); marca('D: GO 8 s antes do fim de A Tela (emenda longe -> Chuva de Tinta)'); cmd('go') end },
  { 32.0, function() marca('D: PARAR'); cmd('parar') end },
  { 33.5, function() ir(CHUVA.fim - 6); marca('E: GO 6 s antes do fim de Chuva de Tinta'); cmd('go') end },
  { 34.5, function() marca('E: LOOP ligado'); cmd('loop') end },
  { 43.5, function() marca('E: LOOP desligado + PARAR'); cmd('loop'); cmd('parar') end },
  { 45.0, function() ir(CHUVA.fim - 5); marca('F: GO 5 s antes do fim de Chuva de Tinta (para no fim)'); cmd('go') end },
  { 53.0, function() marca('F: depois do fim (o REAPER deve ter parado sozinho)') end },
  { 54.0, function() ir(MOVEDICA.fim - 8); marca('G: play do REAPER 8 s antes do fim de Movedica (emenda contigua)'); reaper.OnPlayButton() end },
  { 66.0, function() marca('G: PARAR'); cmd('parar') end },
  { 67.5, function() ir(SUSPENSO.fim - 8); marca('H: play 8 s antes do fim de Suspenso (emenda longe, depois do tempo 4096)'); reaper.OnPlayButton() end },
  { 81.0, function() marca('H: PARAR'); cmd('parar') end },
  { 82.5, function() ir(INSENSATO.ini + 10); marca('I: play em O Insensato (tempo ~10400)'); reaper.OnPlayButton() end },
  { 88.0, function() marca('I: PARAR'); cmd('parar') end },
  { 89.5, function() marca('J: ANTERIOR, LOOP e GO (o loop tem que continuar ligado)'); cmd('anterior'); cmd('loop'); cmd('go') end },
  { 92.5, function() marca('J: LOOP desligado + PARAR'); cmd('loop'); cmd('parar') end },
  { 94.0, function() marca('fim') end },
}

local t0 = reaper.time_precise()
local prox, ultimaRef = 1, 0
local function laco()
  local agora = reaper.time_precise() - t0
  while passos[prox] and agora >= passos[prox][1] do
    passos[prox][2]()
    prox = prox + 1
  end
  local ps = reaper.GetPlayState()
  if ps & 1 == 1 and agora - ultimaRef >= 0.5 then
    ultimaRef = agora
    local pos = reaper.GetPlayPosition2()
    local _, _, _, beats = reaper.TimeMap2_timeToBeats(proj, pos)
    sysex(string.format('{"p":%.3f,"b":%.3f,"ps":%d}', pos, beats, ps))
  end
  if passos[prox] then reaper.defer(laco) else devolver() end
end
reaper.defer(laco)
