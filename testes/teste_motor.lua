-- Testes do motor contra um transporte simulado (não toca no REAPER de verdade).
--
-- Rodar: Actions > Load ReaScript... > este arquivo, ou pelo terminal:
--   /Applications/REAPER.app/Contents/MacOS/REAPER -nonewinst testes/teste_motor.lua
-- O resultado vai para testes/resultado.txt.

local BASE = debug.getinfo(1, 'S').source:match('^@(.*[/\\])') .. '../'
local SAIDA = BASE .. 'testes/resultado.txt'

-- REAPER simulado -------------------------------------------------------------------

local function novo_reaper(regioes, opcoes)
  opcoes = opcoes or {}
  local S = {
    t = 1000, tocando = false, pausado = false, pos = 0, cursor = 0,
    ls = 0, le = 0, rep = false,
    stopendofloop = opcoes.stopendofloop == nil and 1 or opcoes.stopendofloop,
    smoothseek = opcoes.smoothseek or 3,
    seek_quebrado = opcoes.seek_quebrado or false,
    pendente = nil,        -- { alvo, quando }
    ext = {},
    mudancas = 1,
    log = {},
  }
  local R = {}

  local function regiao_em(pos)
    for _, r in ipairs(regioes) do
      if pos >= r.ini and pos < r.fim then return r end
    end
  end

  function R.EnumProjectMarkers3(_, i)
    local r = regioes[i + 1]
    if r then return 1, true, r.ini, r.fim, r.nome, r.idx, 0 end
    local m = (opcoes.markers or {})[i + 1 - #regioes]
    if not m then return 0 end
    return 1, false, m[1], 0, m[2], 100 + i, 0
  end
  function R.GetSetProjectInfo_String(_, chave)
    local i = tonumber(chave:match('MARKER_GUID:(%d+)'))
    local r = i and regioes[i + 1]
    if not r and i and (opcoes.markers or {})[i + 1 - #regioes] then return true, '{M' .. (i + 1 - #regioes) .. '}' end
    return r ~= nil, r and ('{G' .. r.idx .. '}') or ''
  end
  function R.GetProjectStateChangeCount() return S.mudancas end
  function R.ColorFromNative() return 0, 0, 0 end

  function R.GetPlayState()
    return (S.tocando and 1 or 0) | (S.pausado and 2 or 0)
  end
  function R.GetPlayPosition() return S.pos end
  function R.GetPlayPosition2() return S.velha and S.velha.pos or S.pos end
  function R.GetCursorPosition() return S.cursor end
  function R.SetEditCurPos(t) S.cursor = t end
  function R.OnPlayButton()
    if not S.tocando then
      -- medido: no primeiro quadro depois do play a posição ainda é a antiga
      if opcoes.pos_velha then S.velha = { pos = opcoes.pos_velha, quadros = 2 } end
      S.pos = S.cursor
    end
    S.tocando, S.pausado = true, false
    S.log[#S.log + 1] = ('play @%.2f'):format(S.pos)
  end
  function R.OnStopButton()
    if S.tocando then S.log[#S.log + 1] = ('stop @%.2f'):format(S.pos) end
    S.tocando, S.pausado, S.pendente = false, false, nil
  end
  function R.OnPauseButton()
    if S.tocando then
      S.tocando, S.pausado = false, true
      if opcoes.pausa_limpa_seek then S.pendente = nil end
      S.log[#S.log + 1] = ('pausa @%.2f'):format(S.pos)
    elseif S.pausado then
      S.tocando, S.pausado = true, false
      S.log[#S.log + 1] = ('continua @%.2f'):format(S.pos)
    end
  end
  function R.GetSet_LoopTimeRange2(_, set, _, a, b)
    if set then S.ls, S.le = a, b end
    return S.ls, S.le
  end
  function R.GetSetRepeat(v)
    if v == 0 then S.rep = false elseif v == 1 then S.rep = true end
    return S.rep and 1 or 0
  end
  function R.GoToRegion(_, idx)
    local alvo
    for _, r in ipairs(regioes) do if r.idx == idx then alvo = r end end
    local atual = regiao_em(S.pos)
    -- medido no REAPER 7.66: GoToRegion para a região que começa onde a atual termina não faz nada
    local contigua = alvo and atual and math.abs(alvo.ini - atual.fim) < 1e-6
    if alvo and atual and not S.seek_quebrado and not contigua then
      S.pendente = { alvo = alvo.ini, quando = atual.fim }
    end
    S.log[#S.log + 1] = ('GoToRegion(%d) @%.2f'):format(idx, S.pos)
  end
  function R.SetExtState(sec, k, v) S.ext[sec .. k] = v end
  function R.GetExtState(sec, k) return S.ext[sec .. k] or '' end
  function R.SNM_GetIntConfigVar(nome, padrao)
    if nome == 'stopendofloop' then return S.stopendofloop end
    if nome == 'smoothseek' then return S.smoothseek end
    if nome == 'audiocloseinactive' then return S.audiocloseinactive or 0 end
    return padrao
  end
  function R.SNM_SetIntConfigVar(nome, v) S[nome] = v; return true end
  function R.get_config_var_string() return false, '' end
  function R.TimeMap_GetTimeSigAtTime() return 4, 4, 120 end
  function R.Audio_IsRunning() return S.audio_off and 0 or 1 end
  function R.Audio_Init() S.audio_off = false end
  function R.time_precise() return S.t end
  -- MIDI de entrada: S.midi[1] é o mais novo
  S.midi, S.midi_seq = {}, 5000
  S.disp = { [3] = 'nanoKONTROL2', [19] = 'REAPER Loopback 1', [62] = 'Virtual MIDI Keyboard' }
  function S.enviar(dev, b1, b2, b3)
    S.midi_seq = S.midi_seq + 1
    table.insert(S.midi, 1, { seq = S.midi_seq, buf = string.char(b1, b2, b3), dev = dev })
  end
  function R.MIDI_GetRecentInputEvent(i)
    local e = S.midi[i + 1]
    if not e then return 0, '', 0, 0, 0, 0 end
    return e.seq, e.buf, 0, e.dev, 0, 0
  end
  function R.GetMIDIInputName(dev) return S.disp[dev] ~= nil, S.disp[dev] or '' end
  function R.Master_GetPlayRate() return 1 end
  -- MIDI de saída: 120 BPM fixo (2 semínimas por segundo)
  S.saidas, S.sysex = { 'Driver IAC Barramento 1', 'Driver IAC MI Show' }, {}
  function R.APIExists() return true end
  function R.GetNumMIDIOutputs() return #S.saidas end
  function R.GetMIDIOutputName(i) return S.saidas[i + 1] ~= nil, S.saidas[i + 1] or '' end
  function R.SendMIDIMessageToHardware(dev, msg) S.sysex[#S.sysex + 1] = { dev = dev, msg = msg } end
  -- mapa de tempo: 120 BPM em 4/4, ou opcoes.mapa = { { seg, bpm, num, den, gradual } } (o 1º em 0)
  local mapa = opcoes.mapa or { { 0, 120, 4, 4 } }
  local function bpm_de(i, t)
    local a, b = mapa[i], mapa[i + 1]
    if a[5] and b then return a[2] + (b[2] - a[2]) * (t - a[1]) / (b[1] - a[1]) end
    return a[2]
  end
  function R.TimeMap2_timeToQN(_, t)
    local q = 0
    for i, a in ipairs(mapa) do
      local ate = mapa[i + 1] and math.min(t, mapa[i + 1][1]) or t
      if ate > a[1] then q = q + (ate - a[1]) * (a[2] + bpm_de(i, ate)) / 2 / 60 end
    end
    return q
  end
  function R.TimeMap2_QNToTime(_, q)
    local a, b = 0, 1e5
    for _ = 1, 60 do
      local m = (a + b) / 2
      if R.TimeMap2_timeToQN(0, m) < q then a = m else b = m end
    end
    return b
  end
  function R.CountTempoTimeSigMarkers() return #mapa end
  function R.GetTempoTimeSigMarker(_, i)
    local m = mapa[i + 1]
    if not m then return false, 0 end
    return true, m[1], 0, 0, m[2], m[3] or 0, m[4] or 0, m[5] or false
  end
  local compassos = {}   -- { de, ate, num, den } em semínimas; fórmula nova começa compasso
  local num, den = 4, 4
  for i, m in ipairs(mapa) do
    num, den = m[3] or num, m[4] or den
    local q = m[3] and R.TimeMap2_timeToQN(0, m[1]) or compassos[#compassos][2]
    local fim = 12000
    for j = i + 1, #mapa do if mapa[j][3] then fim = R.TimeMap2_timeToQN(0, mapa[j][1]) break end end
    while m[3] and q < fim - 1e-6 do
      compassos[#compassos + 1] = { q, math.min(fim, q + num * 4 / den), num, den }
      q = q + num * 4 / den
    end
  end
  function R.TimeMap_GetMeasureInfo(_, k)
    local c = compassos[k + 1]
    if not c then return 0 end
    return 0, c[1], c[2], c[3], c[4], 120
  end
  function R.TimeMap2_timeToBeats(_, t)
    local q = R.TimeMap2_timeToQN(0, t)
    for k, c in ipairs(compassos) do if q < c[2] then return 0, k - 1 end end
    return 0, #compassos
  end
  function R.EnumProjects() return 'proj', '/shows/Show OQPF.RPP' end

  -- avança o tempo do transporte simulado (como o motor de áudio do REAPER)
  function S.avancar(dt)
    S.t = S.t + dt
    if S.velha then
      S.velha.quadros = S.velha.quadros - 1
      if S.velha.quadros == 0 then S.velha = nil end
    end
    if not S.tocando then return end
    local novo = S.pos + dt
    if S.pendente and S.pos < S.pendente.quando and novo >= S.pendente.quando then
      S.log[#S.log + 1] = ('seek %.2f -> %.2f'):format(S.pendente.quando, S.pendente.alvo)
      novo = S.pendente.alvo + (novo - S.pendente.quando)
      S.pendente = nil
    elseif S.le > S.ls and S.pos < S.le and novo >= S.le then
      if S.rep then
        novo = S.ls + (novo - S.le)
        S.log[#S.log + 1] = ('loop %.2f -> %.2f'):format(S.le, S.ls)
      elseif S.stopendofloop == 1 then
        S.pos = S.le
        S.log[#S.log + 1] = ('fim do loop: stop @%.2f'):format(S.le)
        S.tocando = false
        return
      end
    end
    S.pos = novo
  end

  setmetatable(R, { __index = function(_, k) error('reaper.' .. k .. ' não simulado', 2) end })
  return R, S
end

-- carrega os módulos com o REAPER simulado ------------------------------------------

local function carregar(reaper_falso)
  local env = setmetatable({ reaper = reaper_falso }, { __index = _G })
  local cache = {}
  env.require = function(nome)
    if cache[nome] then return cache[nome] end
    local fn = assert(loadfile(BASE .. 'lib/' .. nome .. '.lua', 't', env))
    cache[nome] = fn()
    return cache[nome]
  end
  return env.require
end

-- regiões reais da sessão Show OQPF (recorte)
local REGIOES = {
  { idx = 2, nome = 'Chuva de Tinta', ini = 368.504, fim = 657.595 },
  { idx = 3, nome = 'Suspiro de Jó', ini = 664.868, fim = 944.592 },
  { idx = 4, nome = 'O Que Posso Fazer', ini = 949.557, fim = 1207.012 },
  { idx = 6, nome = 'Movediça', ini = 1442.843, fim = 1649.141 },
  { idx = 7, nome = 'Anestesiado', ini = 1649.141, fim = 1926.641 },
  { idx = 15, nome = 'Memórias Idôneas', ini = 3937.827, fim = 4144.444 },
}

-- mini framework ---------------------------------------------------------------------

local linhas, falhas, total = {}, 0, 0
local function ok(cond, desc)
  total = total + 1
  if not cond then falhas = falhas + 1 end
  linhas[#linhas + 1] = (cond and '  ok    ' or '  FALHA ') .. desc
end
local function secao(t) linhas[#linhas + 1] = '\n' .. t end

-- monta um cenário: setlist com as regiões pedidas (por nome) e transições
local function cenario(itens, opcoes)
  opcoes = opcoes or {}
  local R, S = novo_reaper(REGIOES, opcoes)
  local req = carregar(R)
  local Rg, D, M = req('regioes'), req('dados'), req('motor')
  local MiShow = opcoes.mishow and req('mishow')
  Rg.atualizar(0)
  D.dados = { setlists = {} }
  local sl = { id = 'x', nome = 'teste', alvo_min = 0, pausa_padrao = 15, itens = {} }
  for _, spec in ipairs(itens) do
    local r = Rg.por_nome[spec[1]]
    local it = D.item_da_regiao(r)
    it.transicao = spec[2] or 'para'
    it.loop = spec.loop or false
    it.pular = spec.pular or false
    sl.itens[#sl.itens + 1] = it
  end
  M.restaurar('teste')
  M.definir(sl)
  local function nome_atual() local i = M.idx_atual(); return i and M.lista[i].it.nome end
  -- roda `seg` segundos de show a 30 quadros/s
  local function rodar(seg)
    local dt = 1 / 30
    for _ = 1, math.floor(seg / dt + 0.5) do
      S.avancar(dt)
      M.definir(sl)
      M.tick()
      if MiShow then MiShow.tick() end
    end
  end
  -- pula o transporte para perto do fim da música atual (para não simular 5 minutos)
  local function ir_para_fim(antes)
    local r = M.lista[M.idx_atual()].r
    S.pos = r.fim - antes
  end
  return { MiShow = MiShow, req = req, R = R, S = S, M = M, D = D, Rg = Rg, sl = sl, rodar = rodar, atual = nome_atual, ir_para_fim = ir_para_fim }
end

-- testes -----------------------------------------------------------------------------

secao('PARA: o REAPER para no fim e a próxima fica pronta')
do
  local c = cenario({ { 'Chuva de Tinta', 'para' }, { 'Suspiro de Jó', 'para' } })
  c.M.go()
  ok(c.S.tocando, 'GO começa a tocar')
  ok(math.abs(c.S.pos - 368.504) < 1e-6, 'GO toca do início da região')
  c.rodar(0.2)
  ok(c.S.ls == 368.504 and c.S.le == 657.595 and not c.S.rep, 'loop points = região, repeat desligado')
  c.ir_para_fim(2); c.rodar(3)
  ok(not c.S.tocando, 'parou sozinho no fim da região')
  ok(math.abs(c.S.pos - 657.595) < 1e-6, 'parou exatamente no fim (657.595)')
  ok(c.atual() == 'Suspiro de Jó', 'a próxima virou a atual')
  ok(math.abs(c.S.cursor - 664.868) < 1e-6, 'cursor no início da próxima')
  ok(c.M.tocadas[c.sl.itens[1].uid] == true, 'primeira marcada como tocada')
  c.M.go(); c.rodar(0.2)
  ok(c.S.tocando and c.atual() == 'Suspiro de Jó', 'segundo GO toca a próxima')
end

secao('EMENDA: entra na próxima sem parar (regiões separadas na timeline)')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' } })
  c.M.go(); c.rodar(0.2)
  ok(c.S.ls == 368.504 and c.S.le == 657.595 and not c.S.rep, 'emenda: loop points na região (rede de segurança)')
  ok(c.M.armado_uid == nil, 'ainda não armou (longe do fim)')
  c.ir_para_fim(3); c.rodar(1.6)
  ok(c.M.armado_uid ~= nil, 'armou a emenda nos últimos segundos')
  ok(c.M.emenda_travada(), 'emenda armada trava a troca para PARA')
  local seeks = 0
  for _, l in ipairs(c.S.log) do if l:find('GoToRegion') then seeks = seeks + 1 end end
  ok(seeks == 1, 'pediu GoToRegion uma vez só')
  c.rodar(2)
  ok(c.S.tocando, 'continua tocando depois do fim da região')
  ok(c.atual() == 'O Que Posso Fazer', 'a atual agora é a próxima')
  ok(c.S.pos > 949.557 and c.S.pos < 952, 'posição dentro do começo da próxima')
  ok(c.S.ls == 949.557 and c.S.le == 1207.012, 'loop points já na nova música (para no fim)')
  ok(not c.S.rep, 'repeat desligado')
end

secao('EMENDA contígua (Movediça -> Anestesiado): não precisa pular')
do
  local c = cenario({ { 'Movediça', 'segue' }, { 'Anestesiado', 'para' } })
  c.M.go(); c.ir_para_fim(3); c.rodar(5)
  local seeks = 0
  for _, l in ipairs(c.S.log) do if l:find('GoToRegion') then seeks = seeks + 1 end end
  ok(seeks == 0, 'nenhum GoToRegion (a timeline já emenda)')
  ok(c.S.tocando and c.atual() == 'Anestesiado', 'seguiu para Anestesiado tocando')
end

secao('LOOP: repete a região e solta')
do
  local c = cenario({ { 'Chuva de Tinta', 'para', loop = true }, { 'Suspiro de Jó', 'para' } })
  c.M.go(); c.rodar(0.2)
  ok(c.M.loop and c.S.rep, 'música com loop começa com repeat ligado')
  c.ir_para_fim(1); c.rodar(2)
  ok(c.S.tocando and c.atual() == 'Chuva de Tinta', 'voltou para o início da mesma música')
  ok(c.S.pos < 370, 'posição de volta no começo')
  c.M.alternar_loop(); c.rodar(0.1)
  ok(not c.S.rep, 'soltar o loop desliga o repeat')
  c.ir_para_fim(1); c.rodar(2)
  ok(not c.S.tocando and c.atual() == 'Suspiro de Jó', 'depois de soltar, para no fim e prepara a próxima')
end

secao('LOOP numa música de EMENDA: solta e emenda')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' } })
  c.M.go(); c.M.alternar_loop(); c.rodar(0.1)
  ok(c.S.rep and c.S.le > c.S.ls, 'loop ligado: loop points na região e repeat')
  c.ir_para_fim(1); c.rodar(2)
  ok(c.atual() == 'Chuva de Tinta' and c.S.tocando, 'repetiu')
  c.M.alternar_loop()
  c.ir_para_fim(3); c.rodar(4)
  ok(c.S.tocando and c.atual() == 'O Que Posso Fazer', 'soltou e emendou na próxima')
end

secao('LOOP apertado depois da emenda armada (medido: o seek venceria o repeat)')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' } })
  c.M.go(); c.ir_para_fim(3); c.rodar(0.5)
  ok(c.M.armado_real, 'emenda armada')
  c.M.alternar_loop(); c.rodar(0.1)
  local rearmou = false
  for _, l in ipairs(c.S.log) do if l:find('GoToRegion%(2%)') then rearmou = true end end
  ok(rearmou, 're-armou para o início da própria música')
  c.rodar(3)
  ok(c.S.tocando and c.atual() == 'Chuva de Tinta' and c.S.pos < 372, 'repetiu em vez de emendar')
  ok(not c.M.armado_real, 'depois da volta, nada pendente')
  c.M.alternar_loop()
  c.ir_para_fim(3); c.rodar(4)
  ok(c.S.tocando and c.atual() == 'O Que Posso Fazer', 'soltou o loop e emendou')
end

secao('Script travado antes de armar a emenda')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' }, { 'Suspiro de Jó', 'para' } })
  c.M.go(); c.rodar(0.2)
  c.ir_para_fim(4.5); c.rodar(1 / 30)            -- último quadro visto: 4,5 s antes do fim
  for _ = 1, 150 do c.S.avancar(1 / 30) end   -- 5 s sem o script rodar
  ok(not c.S.tocando and math.abs(c.S.pos - 657.595) < 1e-6,
    'o REAPER parou no fim (não seguiu pela timeline para outra música)')
  c.rodar(0.5)
  ok(c.S.tocando and c.atual() == 'O Que Posso Fazer', 'ao voltar, o plano B entra na próxima')
  ok(#c.M.avisos == 1, 'e avisa')
end

secao('Espaço: GO, pausa e continua de onde parou')
do
  local c = cenario({ { 'Chuva de Tinta', 'para' }, { 'Suspiro de Jó', 'para' } })
  c.M.pausar_continuar(); c.rodar(10)
  ok(c.S.tocando and c.atual() == 'Chuva de Tinta', 'parado: espaço = GO')
  local pos = c.S.pos
  c.M.pausar_continuar(); c.rodar(5)
  ok(c.S.pausado and not c.S.tocando, 'tocando: espaço pausa')
  ok(math.abs(c.S.pos - pos) < 0.05, 'pausado, a posição não anda')
  ok(math.abs(c.M.pos - c.S.pos) < 1e-9, 'a tela mostra a posição da pausa')
  ok(c.atual() == 'Chuva de Tinta' and not c.M.tocadas[c.sl.itens[1].uid], 'pausa não conta como fim da música')
  c.M.pausar_continuar(); c.rodar(1)
  ok(c.S.tocando and math.abs(c.S.pos - (pos + 1)) < 0.05, 'espaço de novo: continua de onde parou')
  ok(c.S.ls == 368.504 and c.S.le == 657.595, 'a parada no fim continua armada')
  c.ir_para_fim(1); c.rodar(2)
  ok(not c.S.tocando and c.atual() == 'Suspiro de Jó', 'depois de continuar, para no fim e prepara a próxima')
end

for _, limpa in ipairs({ false, true }) do
  secao('Pausa com a emenda armada (REAPER ' .. (limpa and 'descarta' or 'mantém') .. ' o seek na pausa)')
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' } }, { pausa_limpa_seek = limpa })
  c.M.go(); c.ir_para_fim(3); c.rodar(0.5)
  ok(c.M.armado_real, 'emenda armada')
  c.M.pausar_continuar(); c.rodar(3)
  ok(c.S.pausado and c.atual() == 'Chuva de Tinta', 'pausado na mesma música')
  ok(c.M.emenda_travada(), 'pausado, a troca para PARA continua travada')
  c.M.pausar_continuar(); c.rodar(4)
  ok(c.S.tocando and c.atual() == 'O Que Posso Fazer', 'continuou e emendou na próxima')
  ok(#c.M.avisos == 0, 'sem plano B (a emenda foi feita pelo REAPER)')
end

secao('Pausa e LOOP')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' } })
  c.M.go(); c.ir_para_fim(3); c.rodar(0.5)
  c.M.pausar_continuar(); c.rodar(0.5)
  c.M.alternar_loop()                     -- liga o loop com o show pausado
  c.M.pausar_continuar(); c.rodar(4)
  ok(c.S.tocando and c.atual() == 'Chuva de Tinta' and c.S.pos < 372, 'repetiu em vez de emendar')
end

secao('Parar a partir da pausa')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' } })
  c.M.go(); c.ir_para_fim(3); c.rodar(0.5)
  c.M.pausar_continuar(); c.rodar(0.3)
  c.M.parar(); c.rodar(0.3)
  ok(not c.S.tocando and not c.S.pausado, 'parou')
  ok(c.atual() == 'Chuva de Tinta', 'não avançou')
  ok(not c.M.armado_real and not c.M.emenda_travada(), 'emenda desarmada (o stop cancela)')
  c.M.pausar_continuar(); c.rodar(0.2)
  ok(c.S.tocando, 'espaço volta a ser GO')
end

secao('DO COMEÇO')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' } })
  c.M.go(); c.ir_para_fim(3); c.rodar(0.5)
  ok(c.M.armado_real, 'tocando com a emenda armada')
  c.M.do_comeco(); c.rodar(1)
  ok(c.S.tocando and c.atual() == 'Chuva de Tinta', 'tocando: recomeçou a mesma música')
  ok(c.S.pos > 368.504 and c.S.pos < 370, 'do início da região')
  ok(c.S.pendente == nil and not c.M.armado_real, 'a emenda pendente foi cancelada')
  c.M.pausar_continuar(); c.rodar(0.5)
  c.M.do_comeco(); c.rodar(0.5)
  ok(c.S.tocando and c.S.pos < 369.1, 'pausado: recomeça do início tocando')
  c.M.parar(); c.rodar(0.2)
  c.M.do_comeco(); c.rodar(0.2)
  ok(c.S.tocando and c.S.pos < 368.8, 'parado: toca do início')
end

secao('PARAR e PLAY continua de onde parou')
do
  local c = cenario({ { 'Chuva de Tinta', 'para' }, { 'Suspiro de Jó', 'para' } })
  c.M.go(); c.rodar(20)
  local onde = c.S.pos
  c.M.parar(); c.rodar(0.2)
  ok(not c.S.tocando and math.abs(c.S.cursor - onde) < 0.1, 'o cursor ficou onde parou')
  ok(c.M.vai_continuar(), 'a tela sabe que o PLAY vai continuar')
  c.M.pausar_continuar(); c.rodar(0.1)
  ok(c.S.tocando and math.abs(c.S.pos - onde) < 0.2, 'PLAY continuou dali')
  c.M.pausar_continuar(); c.rodar(0.5)
  local pausado_em = c.S.pos
  c.M.parar(); c.rodar(0.2)
  ok(math.abs(c.S.cursor - pausado_em) < 0.05, 'parar a partir da pausa: o cursor fica onde pausou')
end

secao('Pausado: anterior/próxima trocam a música e deixam no começo')
do
  local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' }, { 'O Que Posso Fazer' } })
  c.M.go(); c.rodar(5)
  c.M.pausar_continuar(); c.rodar(0.2)
  c.M.proxima(); c.rodar(0.2)
  ok(not c.S.tocando and not c.S.pausado, 'a pausa virou parada')
  ok(c.atual() == 'Suspiro de Jó' and math.abs(c.S.cursor - 664.868) < 1e-6, 'próxima pronta no começo')
  ok(not c.M.vai_continuar(), 'o PLAY vai tocar do começo')
  c.M.pausar_continuar(); c.rodar(0.2)
  ok(c.S.tocando and c.S.pos < 665.2, 'PLAY toca a nova do começo')
end

secao('MIDI learn')
do
  local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' }, { 'O Que Posso Fazer' } })
  local MIDI = carregar(c.R)('midi')
  -- a requisição acima carrega um motor novo; usa o do cenário para executar
  local executados = {}
  local function executar(cmd) executados[#executados + 1] = cmd end
  local function ler() c.S.t = c.S.t + 0.3; MIDI.ler(executar) end
  c.S.enviar(3, 0xB0, 20, 127)                  -- antigo: chegou antes da janela abrir
  ler()
  ok(#executados == 0, 'ignora o que chegou antes de abrir')
  MIDI.aprender('pausa')
  c.S.enviar(19, 0xB0, 20, 127)                 -- loopback durante o aprender
  ler()
  ok(MIDI.aprendendo == 'pausa' and MIDI.mapa.pausa == nil, 'aprender ignora o REAPER Loopback')
  c.S.enviar(3, 0xB0, 20, 127); c.S.enviar(3, 0xB0, 20, 0)
  ler()
  ok(MIDI.aprendendo == nil and MIDI.mapa.pausa and MIDI.mapa.pausa.num == 20, 'aprendeu CC 20 do nanoKONTROL2')
  ok(#executados == 0, 'aprender não dispara o comando')
  ok(c.S.ext['MI_PLAYBACKmidi'] ~= nil, 'mapa guardado')
  c.S.enviar(3, 0xB0, 20, 127); c.S.enviar(3, 0xB0, 20, 0)
  ler()
  ok(executados[1] == 'pausa' and #executados == 1, 'o CC dispara uma vez (o 0 do soltar não conta)')
  c.S.enviar(19, 0xB0, 20, 127)
  ler()
  ok(#executados == 1, 'a mesma mensagem vinda do Loopback (track de luz) não dispara')
  c.S.enviar(3, 0xB0, 20, 127)
  ler()
  ok(#executados == 2, 'CC que só manda 127 também dispara a cada toque')
  c.S.enviar(3, 0xB0, 20, 127); c.S.enviar(3, 0xB0, 20, 127)
  ler()
  ok(#executados == 3, 'repique no mesmo instante conta uma vez')
  MIDI.aprender('proxima')
  c.S.enviar(3, 0x99, 36, 100)                 -- nota 36 canal 10
  ler()
  ok(MIDI.mapa.proxima and MIDI.mapa.proxima.tipo == 'nota' and MIDI.mapa.proxima.canal == 10, 'aprendeu nota no canal 10')
  c.S.enviar(3, 0x89, 36, 0); c.S.enviar(3, 0x99, 36, 0)
  ler()
  ok(#executados == 3, 'note off (e note on com velocity 0) não dispara')
  c.S.enviar(3, 0x99, 36, 90)
  ler()
  ok(executados[4] == 'proxima', 'a nota dispara PRÓXIMA')
  c.S.enviar(3, 0x9A, 36, 90)                  -- mesma nota, outro canal
  ler()
  ok(#executados == 4, 'outro canal não dispara')
  MIDI.aprender('loop')
  c.S.enviar(3, 0x99, 36, 90)
  ler()
  ok(MIDI.mapa.loop and MIDI.mapa.proxima == nil, 'reaproveitar a mensagem tira do comando antigo')
  ok(MIDI.curto('loop') == 'C2' and MIDI.descrever(MIDI.mapa.loop, true) == 'nota C2 (36) · canal 10 · nanoKONTROL2',
    'descrição: ' .. tostring(MIDI.descrever(MIDI.mapa.loop, true)))
  MIDI.esquecer('loop')
  ok(MIDI.mapa.loop == nil, 'esquecer')
  local MIDI2 = carregar(c.R)('midi')
  MIDI2.carregar()
  ok(MIDI2.mapa.pausa and MIDI2.mapa.pausa.disp == 'nanoKONTROL2', 'o mapa volta ao reabrir a janela')
end

secao('Escolher a próxima na mão durante o show')
do
  local c = cenario({ { 'Chuva de Tinta', 'para' }, { 'Suspiro de Jó', 'para' }, { 'Memórias Idôneas', 'para' } })
  c.M.go(); c.rodar(0.2)
  c.M.selecionar(3)
  ok(c.M.idx_proxima() == 3, 'clicar numa música tocando = vira a próxima')
  ok(c.atual() == 'Chuva de Tinta', 'a atual não muda')
  c.ir_para_fim(1); c.rodar(2)
  ok(c.atual() == 'Memórias Idôneas', 'no fim, pulou para a escolhida')
  ok(c.M.tocadas[c.sl.itens[2].uid] == nil, 'a pulada não conta como tocada')
end

secao('Botões do MI Stage Designer: só pausar e escolher pelo item')
do
  local c = cenario({ { 'Chuva de Tinta', 'para' }, { 'Suspiro de Jó', 'para' }, { 'Memórias Idôneas', 'para' } })
  local uid = function(i) return c.sl.itens[i].uid end
  c.M.pausar(); c.rodar(0.1)
  ok(not c.S.tocando, 'PAUSAR parado não dispara o show')
  c.M.selecionar_uid(uid(2)); c.rodar(0.1)
  ok(c.atual() == 'Suspiro de Jó' and not c.S.tocando, 'parado: a escolhida fica pronta')
  c.M.go(); c.rodar(0.5)
  c.M.selecionar_uid(uid(1))
  ok(c.atual() == 'Suspiro de Jó' and c.M.idx_proxima() == 1, 'tocando: a escolhida vira a próxima')
  c.M.selecionar_uid('naoexiste')
  ok(c.M.idx_proxima() == 1 and c.S.tocando, 'item que não existe mais não muda nada')
  c.M.pausar(); c.rodar(0.1)
  ok(c.S.pausado, 'PAUSAR tocando pausa')
  c.M.pausar(); c.rodar(0.1)
  ok(c.S.pausado, 'PAUSAR de novo não continua')
  ok(uid(1):match('^%w+$') ~= nil, 'o uid cabe no endereço do comando')
end

secao('Linha do tempo do MI Stage Designer: ir e tocar de um ponto')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'Suspiro de Jó', 'para' } })
  local a, b = c.sl.itens[1].uid, c.sl.itens[2].uid
  local ini2 = c.M.lista[2].r.ini
  c.M.ir(a, 30, false); c.rodar(0.1)
  ok(not c.S.tocando and math.abs(c.S.cursor - 398.5) < 0.1, 'parado: o cursor vai pro ponto')
  c.M.go(); c.rodar(0.5)
  ok(c.S.tocando and c.S.pos > 398 and c.S.pos < 400, 'o PLAY toca dali')
  c.M.ir(b, 10, false); c.rodar(0.1)
  ok(c.atual() == 'Chuva de Tinta' and c.S.pos < 400, 'tocando, IR não mexe no show')
  c.M.pausar(); c.rodar(0.1)
  c.M.ir(a, 60, false); c.rodar(0.2)
  ok(not c.S.tocando and not c.S.pausado and math.abs(c.S.cursor - 428.5) < 0.1, 'pausado: vai pro ponto e fica parado lá')
  c.M.ir(b, 12.5, true); c.rodar(0.5)
  ok(c.S.tocando and c.atual() == 'Suspiro de Jó' and c.S.pos > ini2 + 12 and c.S.pos < ini2 + 14, 'TOCAR troca de música e sai do ponto')
  ok(next(c.M.tocadas) == nil, 'pular não marca música como tocada')
  c.M.alternar_loop()
  c.M.ir(b, 40, true); c.rodar(0.5)
  ok(c.S.tocando and c.M.loop and c.S.pos > ini2 + 39 and c.S.pos < ini2 + 41, 'TOCAR já tocando pula; o LOOP continua')
  c.M.alternar_loop()
  c.ir_para_fim(1); c.rodar(2)
  ok(not c.S.tocando, 'depois do pulo, o fim da música continua parando')
  -- pulo nos últimos segundos, com a emenda já armada
  c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'Suspiro de Jó', 'para' } })
  c.M.go(); c.rodar(0.2); c.ir_para_fim(2); c.rodar(0.3)
  ok(c.M.armado_uid ~= nil, 'emenda armada')
  c.M.ir(c.sl.itens[1].uid, 20, true); c.rodar(3)
  ok(c.S.tocando and c.atual() == 'Chuva de Tinta' and c.S.pos < 395, 'voltar desarma: não emenda no meio')
  c.ir_para_fim(2); c.rodar(4)
  ok(c.S.tocando and c.atual() == 'Suspiro de Jó', 'e no fim emenda normalmente')
  c.M.ir('naoexiste', 5, true); c.rodar(0.1)
  ok(c.atual() == 'Suspiro de Jó' and c.S.tocando, 'item que não existe não faz nada')
end

secao('Setas durante o show mudam a próxima; parado mudam a atual')
do
  local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' }, { 'O Que Posso Fazer' } })
  c.M.proxima()
  ok(c.atual() == 'Suspiro de Jó', 'parado: → avança a atual')
  c.M.anterior()
  ok(c.atual() == 'Chuva de Tinta', 'parado: ← volta')
  c.M.go(); c.rodar(0.1)
  c.M.proxima()
  ok(c.M.idx_proxima() == 3, 'tocando: → passa a próxima para a 3ª')
  c.M.anterior()
  ok(c.M.idx_proxima() == 2, 'tocando: ← volta a próxima para a 2ª')
  c.M.anterior()
  ok(c.M.idx_proxima() == 2, 'tocando: ← não escolhe a própria música atual')
end

secao('Parar no meio não avança')
do
  local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' } })
  c.M.go(); c.rodar(10)
  c.M.parar(); c.rodar(0.1)
  ok(not c.S.tocando and c.atual() == 'Chuva de Tinta', 'continua na mesma música')
end

secao('Pular e região faltando')
do
  local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó', pular = true }, { 'O Que Posso Fazer' } })
  ok(c.M.idx_proxima() == 3, 'a próxima ignora a música marcada para pular')
  c.sl.itens[3].guid = '{nao-existe}'; c.sl.itens[3].nome = 'Música apagada'
  c.M.definir(c.sl)
  ok(c.M.idx_proxima() == nil, 'região apagada não entra na sequência')
  local ch = c.M.checar()
  local achou = false
  for _, a in ipairs(ch) do if a.texto:find('não encontrada') then achou = true end end
  ok(achou, 'checagem avisa a região não encontrada')
end

secao('Play pelo REAPER (fora do GO) é acompanhado')
do
  local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' } })
  c.S.cursor = 700
  c.R.OnPlayButton(); c.rodar(0.1)
  ok(c.atual() == 'Suspiro de Jó', 'adotou a música sob o cursor')
  ok(c.S.ls == 664.868 and c.S.le == 944.592, 'preparou a parada dela')
end

secao('Emenda que falha (smooth seek quebrado) cai no plano B')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer', 'para' } }, { seek_quebrado = true })
  c.M.go(); c.ir_para_fim(3); c.rodar(4)
  ok(c.S.tocando and c.atual() == 'O Que Posso Fazer', 'pulou na hora para a próxima')
  ok(#c.M.avisos == 1, 'registrou um aviso')
end

secao('Sem stopendofloop: o script para (plano B) e a checagem avisa')
do
  local c = cenario({ { 'Chuva de Tinta', 'para' }, { 'Suspiro de Jó' } }, { stopendofloop = 0 })
  local ch = c.M.checar()
  ok(#ch == 1 and ch[1].acao ~= nil, 'checagem oferece LIGAR')
  c.M.go(); c.ir_para_fim(1); c.rodar(2)
  ok(not c.S.tocando, 'parou mesmo assim')
  ok(c.S.pos - 657.595 < 0.1, 'parou menos de 100 ms depois do fim')
  ok(c.atual() == 'Suspiro de Jó', 'preparou a próxima')
  ch[1].acao()
  ok(c.S.stopendofloop == 1, 'o botão LIGAR liga a preferência')
end

secao('Checagem do áudio (MIDI e PLAY dependem dele)')
do
  local c = cenario({ { 'Chuva de Tinta' } })
  c.S.audiocloseinactive, c.S.audio_off = 1, true
  local ch = c.M.checar()
  ok(#ch == 2, 'avisa "fecha o áudio em segundo plano" e "áudio desligado"')
  for _, a in ipairs(ch) do a.acao() end
  ok(c.S.audiocloseinactive == 0 and not c.S.audio_off, 'DESLIGAR e LIGAR consertam')
  ok(#c.M.checar() == 0, 'checagem limpa')
end

secao('Fim do set')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' } })
  ok(c.M.modo_saida() == 'fim', 'última música: modo fim (para)')
  c.M.go(); c.ir_para_fim(1); c.rodar(2)
  ok(not c.S.tocando and c.M.fim_do_set, 'parou e marcou fim do set')
  c.M.go(); c.rodar(0.1)
  ok(not c.S.tocando, 'GO depois do fim não dispara nada')
end

secao('Duração do set')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'Suspiro de Jó', 'para' }, { 'O Que Posso Fazer', 'para' } })
  c.sl.itens[2].pausa = 30
  local cr = c.M.cronograma()
  local musica = (657.595 - 368.504) + (944.592 - 664.868) + (1207.012 - 949.557)
  ok(math.abs(cr.musica - musica) < 1e-6, ('música = %.1f s'):format(cr.musica))
  ok(cr.pausas == 30, 'pausas: emenda conta 0, a da 2ª é 30 s, a última não tem pausa')
  ok(math.abs(cr.total - (musica + 30)) < 1e-6, 'total = música + pausas')
  ok(cr.inicio[2] == 657.595 - 368.504, 'a 2ª entra logo depois da 1ª (emenda)')
  ok(math.abs(c.M.restante() - cr.total) < 1e-6, 'parado no início: resta o set inteiro')
end

secao('JSON')
do
  local json = carregar(novo_reaper(REGIOES))('json')
  local t = { nome = 'Memórias Idôneas — "set" ç', n = 3, x = 1.5, lista = { 1, 2, { a = true } }, vazio = {} }
  local volta = json.decode(json.encode(t))
  ok(volta.nome == t.nome and volta.n == 3 and volta.x == 1.5, 'texto com acento, aspas e números')
  ok(json.encode({ 780.29, 0.1 + 0.2 }) == '[780.29,0.30000000000000004]', 'números curtos quando não perdem precisão')
  ok(json.encode_ascii({ 'ç🎸\xFF', json.nulo }) == '["\\u00e7\\ud83c\\udfb8\\ufffd",null]', 'ASCII: ' .. json.encode_ascii({ 'ç🎸\xFF', json.nulo }))
  ok(volta.lista[3].a == true and #volta.lista == 3, 'listas e objetos aninhados')
end

-- remonta as mensagens do MI Show como o Stage Designer vai fazer; zera a caixa
local function receber(c)
  local json = c.req('json')
  local out, partes, limpo = {}, {}, true
  for _, e in ipairs(c.S.sysex) do
    local m = e.msg
    if e.dev ~= 1 or m:sub(1, 5) ~= '\xF0\x7DMI\x01' or m:sub(-1) ~= '\xF7'
      or m:sub(2, -2):find('[\x80-\xFF]') or #m > 1010 then limpo = false end
    local corpo = m:sub(6, -2)
    if corpo:byte(1) == 0x7E then
      local id, i, n = corpo:byte(2, 4)
      partes[id] = partes[id] or {}
      partes[id][i + 1] = corpo:sub(5)
      if #partes[id] == n then out[#out + 1] = json.decode(table.concat(partes[id])) end
    else
      out[#out + 1] = json.decode(corpo)
    end
  end
  c.S.sysex = {}
  local estados, setlists, motivos = {}, {}, {}
  for _, m in ipairs(out) do
    if m.t == 'setlist' then setlists[#setlists + 1] = m
    else
      estados[#estados + 1] = m
      if m.motivo ~= 'batida' then motivos[#motivos + 1] = m.motivo end
    end
  end
  return { estados = estados, setlists = setlists, motivos = table.concat(motivos, ' '),
    ultimo = estados[#estados], limpo = limpo, primeiro = out[1] }
end
local MS = { mishow = true }

secao('Posição velha no primeiro quadro do play (medido no REAPER 7.66)')
do
  -- 1500 cai dentro de Movediça; 2500 fora de tudo
  for _, velha in ipairs({ 1500, 2500 }) do
    local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' }, { 'Movediça' } }, { pos_velha = velha })
    c.M.alternar_loop(); c.M.go(); c.rodar(0.5)
    ok(c.M.loop and c.S.rep, ('LOOP ligado antes do GO continua ligado (velha = %d)'):format(velha))
    ok(c.atual() == 'Chuva de Tinta' and next(c.M.tocadas) == nil, 'atual certa, nada marcado como tocado')
    c.M.alternar_loop(); c.ir_para_fim(1); c.rodar(2)
    ok(not c.S.tocando and c.atual() == 'Suspiro de Jó', 'para no fim e prepara a próxima')
  end
  -- DO COMEÇO nos últimos segundos: a posição velha (perto do fim) não arma a emenda
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer' } }, { pos_velha = 655 })
  c.M.go(); c.rodar(0.5); c.M.do_comeco(); c.rodar(0.5)
  ok(not c.M.armado_real and c.S.pos < 370, 'DO COMEÇO não arma a emenda pela posição velha')
  -- parar enquanto ainda espera a posição
  c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' } }, { pos_velha = 1500 })
  c.M.go(); c.rodar(1 / 30); c.M.parar(); c.rodar(0.2)
  ok(not c.S.tocando and c.atual() == 'Chuva de Tinta' and math.abs(c.S.cursor - 368.5) < 0.2, 'GO e PARAR em seguida: fica no começo da mesma')
end

secao('MI Show: formato, setlist e batimento')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'Suspiro de Jó', 'para' } }, MS)
  c.rodar(0.1)
  local r = receber(c)
  ok(r.limpo, 'cabeçalho certo, saída certa, só ASCII, até 1000 bytes de JSON por SysEx')
  ok(#r.setlists == 1 and r.primeiro.t == 'setlist', 'o setlist vai primeiro')
  local s = r.setlists[1]
  ok(s.proj == 'Show OQPF' and #s.itens == 2 and #s.regioes == 6, 'projeto, itens e todas as regiões')
  ok(s.itens[2].nome == 'Suspiro de Jó' and s.itens[2].guid == '{G3}', 'nome com acento e GUID')
  ok(s.itens[1].fim == 'segue' and s.itens[1].qn[1] == 737.008 and s.itens[1].seg[2] == 657.595, 'fim, semínimas e segundos')
  local e = r.ultimo
  ok(e.v == s.v and e.transporte == 'parado' and e.atual.nome == 'Chuva de Tinta', 'estado: mesma versão, parado, atual')
  ok(e.atual.fim == 'segue' and e.proxima.nome == 'Suspiro de Jó' and e.proxima.entrada == 'emenda', 'estado: fim e próxima')
  c.rodar(6)
  local r2 = receber(c)
  ok(r2.motivos == '' and #r2.estados >= 5 and #r2.estados <= 6, 'parado: só a batida de 1 s')
  ok(#r2.setlists == 1 and r2.setlists[1].v == s.v, 'setlist repetido a cada 5 s, mesma versão')
  ok(r2.estados[1].n == e.n + 1, 'a sequência cresce de 1 em 1')
  c.D.marcar(); c.rodar(0.5)
  ok(#receber(c).setlists == 0, 'marcar sem mudar nada não manda de novo')
  c.sl.itens[1].nota = 'afinação em Ré 🎸'; c.D.marcar(); c.rodar(0.1)
  local r3 = receber(c)
  ok(#r3.setlists == 1 and r3.setlists[1].v > s.v and r3.motivos == 'setlist', 'editar sobe a versão e manda na hora')
  ok(r3.limpo and r3.setlists[1].itens[1].nota == 'afinação em Ré 🎸', 'emoji vai e volta (par substituto)')
end

secao('MI Show: partes, compassos e andamento')
do
  local function perto(a, b) return math.abs(a - b) < 0.002 end
  -- Movediça: 1442.843 a 1649.141; Anestesiado começa onde ela acaba
  local c = cenario({ { 'Movediça', 'segue' }, { 'Anestesiado' } }, {
    mishow = true,
    markers = {
      { 1442.843, 'Intro' }, { 1460.843, 'Refrão 1' }, { 1500, '!1007' }, { 1600, '' },
      { 1649.135, 'Verso' }, { 3000, 'fora' },
    },
    mapa = { { 0, 120, 4, 4 }, { 1442.843, 60, 4, 4 }, { 1458.843, 60, 5, 4 }, { 1468.843, 120, 7, 8 },
      { 1508.843, 90 }, { 1649.141, 120, 4, 4 } },
  })
  c.rodar(0.1)
  local r = receber(c)
  ok(r.limpo, 'continua só ASCII e em pedaços')
  local mov, ane
  for _, g in ipairs(r.setlists[1].regioes) do
    if g.nome == 'Movediça' then mov = g elseif g.nome == 'Anestesiado' then ane = g end
  end
  ok(#mov.partes == 3 and mov.partes[2].nome == 'Refrão 1' and mov.partes[2].guid == '{M2}', 'partes: sem ação "!", com identificador')
  ok(perto(mov.partes[2].seg, 1460.843) and perto(mov.partes[2].qn - mov.qn[1], 18), 'parte em segundos e em batidas')
  ok(mov.partes[3].nome == '', 'marker sem nome também é parte')
  ok(#ane.partes == 1 and perto(ane.partes[1].seg, ane.seg[1]), 'marker colado no começo é da música que começa')
  local t = mov.tempo
  ok(#t == 3 and t[1][3] == 60 and t[2][3] == 120 and t[3][3] == 90, 'andamento: 60, 120 e 90 BPM')
  ok(perto(t[2][1] - mov.qn[1], 26) and perto(t[3][1] - mov.qn[1], 106), 'andamento: nas batidas certas')
  local b = mov.compassos
  ok(b[1][2] == 4 and b[2][2] == 5 and b[3][2] == 7 and b[3][3] == 8, 'compassos: 4/4, 5/4 e 7/8')
  ok(perto(b[1][1], mov.qn[1]) and perto(b[2][1] - mov.qn[1], 16) and perto(b[3][1] - mov.qn[1], 26), 'compassos: onde trocam')
  ok(#ane.tempo == 1 and ane.compassos[1][2] == 4, 'música sem troca: um ponto só')

  c = cenario({ { 'Movediça' } }, { mishow = true,
    mapa = { { 0, 120, 4, 4 }, { 1450.843, 60, 4, 4, true }, { 1460.843, 120, 4, 4 } } })
  c.rodar(0.1)
  for _, g in ipairs(receber(c).setlists[1].regioes) do if g.nome == 'Movediça' then mov = g end end
  t = mov.tempo
  ok(#t > 12 and t[2][3] < 62 and t[#t][3] == 120, 'mudança gradual vira um ponto por batida')
end

secao('MI Show: motivos')
do
  local c = cenario({ { 'Chuva de Tinta', 'para' }, { 'Suspiro de Jó', 'para' } }, MS)
  c.rodar(0.1); receber(c)
  c.M.go(); c.rodar(0.5)
  local r = receber(c)
  ok(r.motivos == 'go' and r.ultimo.transporte == 'tocando', 'GO: ' .. r.motivos)
  c.M.pausar_continuar(); c.rodar(0.3); r = receber(c)
  ok(r.motivos == 'pausou' and r.ultimo.transporte == 'pausado', 'pausa: ' .. r.motivos)
  c.M.pausar_continuar(); c.rodar(0.3); r = receber(c)
  ok(r.motivos == 'continuou', 'continua: ' .. r.motivos)
  c.M.parar(); c.rodar(0.3); r = receber(c)
  ok(r.motivos == 'parou' and r.ultimo.atual.nome == 'Chuva de Tinta', 'parar no meio: ' .. r.motivos)
  c.R.OnPlayButton(); c.rodar(0.3); r = receber(c)
  ok(r.motivos == 'play', 'play pelo REAPER: ' .. r.motivos)
  c.M.do_comeco(); c.rodar(0.3); r = receber(c)
  ok(r.motivos == 'go', 'DO COMEÇO tocando: ' .. r.motivos)
  c.ir_para_fim(1); c.rodar(2); r = receber(c)
  ok(r.motivos == 'fim' and r.ultimo.atual.nome == 'Suspiro de Jó' and r.ultimo.atual.fim == 'ultima'
    and r.ultimo.proxima == nil, 'fim natural: ' .. r.motivos)
  c.M.anterior(); c.rodar(0.1); r = receber(c)
  ok(r.motivos == 'troca', 'trocar parado: ' .. r.motivos)
end

secao('MI Show: emenda, contígua, loop e plano B')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer' }, { 'Suspiro de Jó' } }, MS)
  c.M.go(); c.rodar(0.2); c.ir_para_fim(3); receber(c)
  c.rodar(1); local r = receber(c)
  ok(r.ultimo.armada and r.motivos == 'proxima', 'emenda armada: ' .. r.motivos)
  c.rodar(3); r = receber(c)
  ok(r.motivos == 'emenda' and r.ultimo.atual.nome == 'O Que Posso Fazer' and not r.ultimo.armada, 'emenda: ' .. r.motivos)

  c = cenario({ { 'Movediça', 'segue' }, { 'Anestesiado' } }, MS)
  c.M.go(); c.rodar(0.2); c.ir_para_fim(1); receber(c); c.rodar(2); r = receber(c)
  ok(r.motivos == 'contigua' and r.ultimo.atual.nome == 'Anestesiado', 'contígua: ' .. r.motivos)

  c = cenario({ { 'Chuva de Tinta', 'para', loop = true }, { 'Suspiro de Jó' } }, MS)
  c.M.go(); c.rodar(0.2); c.ir_para_fim(1); r = receber(c)
  ok(r.ultimo.atual.fim == 'loop', 'loop ligado aparece no fim da atual')
  c.rodar(2); r = receber(c)
  ok(r.motivos == 'loop', 'volta do loop: ' .. r.motivos)
  c.M.alternar_loop(); c.rodar(0.1); r = receber(c)
  ok(r.motivos == 'proxima' and r.ultimo.atual.fim == 'para', 'soltar o loop: ' .. r.motivos)

  c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'O Que Posso Fazer' } }, { mishow = true, seek_quebrado = true })
  c.M.go(); c.rodar(0.2); c.ir_para_fim(3); c.rodar(0.2); receber(c); c.rodar(4); r = receber(c)
  ok(r.ultimo.transporte == 'tocando' and r.ultimo.atual.nome == 'O Que Posso Fazer' and r.motivos:find('emenda$'),
    'plano B termina em emenda: ' .. r.motivos)

  c = cenario({ { 'Chuva de Tinta' } }, MS)
  c.S.cursor = 2500; c.R.OnPlayButton(); c.rodar(0.2); r = receber(c)
  ok(r.ultimo.fora and r.ultimo.transporte == 'tocando', 'tocando fora do setlist')
end

secao('MI Show: posição velha no primeiro quadro do play')
do
  for _, velha in ipairs({ 2500, 1500 }) do   -- fora do setlist; dentro de outra música (Movediça)
    local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' }, { 'Movediça' } }, { mishow = true, pos_velha = velha })
    c.rodar(0.1); receber(c)
    c.M.go(); c.rodar(0.5)
    local r = receber(c)
    local e = r.estados[1]
    ok(r.motivos == 'go' and e.atual.nome == 'Chuva de Tinta' and not e.fora and math.abs(e.seg - 368.5) < 0.2,
      ('GO sai uma vez só, com a música e a posição certas (velha = %d): %s'):format(velha, r.motivos))
    c.M.do_comeco(); c.rodar(0.5); r = receber(c)
    ok(r.motivos == 'go' and math.abs(r.estados[1].seg - 368.5) < 0.2, 'DO COMEÇO também: ' .. r.motivos)
  end
end

secao('MI Show: cursor movido com tudo parado')
do
  local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' } }, MS)
  c.rodar(1.5); receber(c)
  c.M.ir(c.sl.itens[1].uid, 30, false); c.rodar(0.3)
  local r = receber(c)
  ok(r.motivos == 'cursor' and math.abs(r.ultimo.seg - 398.5) < 0.1, 'avisa na hora: ' .. r.motivos)
end

secao('MI Show: saída ausente, voltando, e região apagada')
do
  local c = cenario({ { 'Chuva de Tinta' }, { 'Suspiro de Jó' } }, MS)
  c.S.saidas = { 'Outra' }
  c.M.go(); c.rodar(3)
  ok(#c.S.sysex == 0 and c.S.tocando, 'sem a saída, nada é mandado e o show toca')
  ok(#c.MiShow.checar() == 0, 'quem nunca usou o MI Show não recebe aviso')
  c.S.saidas = { 'Outra', 'Driver IAC MI Show' }; c.rodar(2.2)
  local r = receber(c)
  ok(#r.setlists == 1 and r.ultimo and r.ultimo.transporte == 'tocando', 'apareceu: manda setlist e estado')
  c.S.saidas = {}; c.rodar(2.2)
  ok(#c.MiShow.checar() == 1, 'sumiu: a checagem avisa')
  c.S.saidas = { 'Outra', 'Driver IAC MI Show' }
  c.sl.itens[2].guid, c.sl.itens[2].nome = '{X}', 'Sumiu'; c.D.marcar(); c.rodar(2.2)
  r = receber(c)
  ok(r.setlists[1].itens[2].nome == 'Sumiu' and r.setlists[1].itens[2].qn == nil and r.ultimo.proxima == nil,
    'item sem região vai com qn nulo e não é a próxima')
end

secao('Anotações e folha em PDF')
do
  local c = cenario({ { 'Chuva de Tinta', 'segue' }, { 'Suspiro de Jó' }, { 'Movediça', pular = true } }, MS)
  c.sl.itens[1].nota = 'Trocar (guitarra) \\ Ré\n' .. ('ã'):rep(400)
  c.D.marcar(); c.rodar(0.5)
  local r = receber(c)
  local nota = r.setlists[#r.setlists].itens[1].nota
  ok(utf8.len(nota) == 300 and not nota:find('\n') and nota:find('Ré / ã', 1, true), 'MI Show recebe a nota numa linha, até 300')

  local PDF, Folha = c.req('pdf'), c.req('folha')
  ok(PDF.codificar('Jo\u{301} c\u{327}a – ♭ 🎸') == 'J\xF3 \xE7a \x96 b ?', 'acentos juntos, soltos e fora da fonte')
  local cabem = true
  for _, l in ipairs(PDF.quebrar(('palavra '):rep(60) .. ('x'):rep(300), 11, 200)) do
    if #l > 60 then cabem = false end
  end
  ok(cabem, 'linha longa e palavra gigante quebram')

  local function xref_ok(b)
    local n = 0
    for ini in b:match('xref\n.*'):gmatch('(%d%d%d%d%d%d%d%d%d%d) 00000 n') do
      n = n + 1
      if b:sub(ini + 1, ini + #tostring(n) + 6) ~= n .. ' 0 obj' then return false end
    end
    return n > 0 and b:sub(tonumber(b:match('startxref\n(%d+)')) + 1):sub(1, 4) == 'xref'
  end
  local b = Folha.montar(c.sl)
  ok(xref_ok(b), 'índice do PDF aponta para os objetos')
  ok(b:find('Trocar \\(guitarra\\) \\\\ R\xE9', 1, true), 'parênteses e barra escapados')
  ok(not b:find('(PAUSA)', 1, true), 'emenda e última não têm pausa')
  c.sl.itens[3].pular = false; c.sl.itens[2].nota_pausa = 'Falar do disco'
  b = Folha.montar(c.sl)
  ok(select(2, b:gsub('%(PAUSA%)', '')) == 1 and b:find('(Falar do disco)', 1, true) and b:find('(0:15)', 1, true),
    'pausa entre as músicas, com tempo e anotação')
  c.sl.itens[1].afinacao, c.sl.itens[1].drop, c.sl.itens[2].drop = 'Drop D', 2, 1
  b = Folha.montar(c.sl)
  ok(b:find('(Afina\xE7\xE3o Drop D  \xB7  Drop 2 semitons)', 1, true) and b:find('(Drop 1 semitom)', 1, true)
    and select(2, b:gsub('semito', '')) == 2, 'afinação e drop no PDF, só em quem tem')
  local palco = Folha.montar(c.sl, 'palco')
  ok(xref_ok(palco) and palco:find('/Count 1 ', 1, true) and palco:find('(DROP D)', 1, true)
    and palco:find('(CHUVA DE TINTA)', 1, true) and palco:find('(Falar do disco)', 1, true)
    and not palco:find('BPM', 1, true), 'palco: uma folha, com afinação e fala, sem BPM')
  c.sl.onde, c.sl.data = 'Garagem Bar', '17/01/2027'
  ok(Folha.montar(c.sl):find('(Garagem Bar  \xB7  17/01/2027)', 1, true)
    and Folha.montar(c.sl, 'palco'):find('(Garagem Bar  \xB7  17/01/2027)', 1, true), 'local e data nas duas folhas')
  c.sl.data = ''
  ok(c.D.onde_e_quando(c.sl) == 'Garagem Bar', 'só o local, sem ponto sobrando')
  ok(PDF.usar_fontes({ normal = '/nao/existe' }) == false and xref_ok(Folha.montar(c.sl)), 'sem a fonte da banda, sai em Helvetica')
  c.D.dados = { ativo = 'x', setlists = { c.sl } }
  local novo = c.D.item_da_regiao(c.Rg.por_nome['Chuva de Tinta'])
  ok(novo.afinacao == 'Drop D' and novo.drop == 2, 'a mesma música em outro ponto já vem com afinação e drop')
  novo = c.D.item_da_regiao(c.Rg.por_nome['Anestesiado'])
  ok(novo.afinacao == '' and novo.drop == 0 and c.D.som(novo) == '', 'música sem afinação fica vazia')
  c.sl.itens[2].pausa = 0
  ok(c.M.tem_pausa(2), 'pausa zerada continua se tem anotação')
  c.sl.itens[2].nota_pausa = ''
  ok(not c.M.tem_pausa(2), 'pausa zerada e sem anotação some')
  c.sl.itens[2].nota_pausa = ('fala\n'):rep(150)
  ok(xref_ok(Folha.montar(c.sl)), 'fala maior que uma folha continua na próxima')
  c.sl.itens[2].nota_pausa = ('fala longa '):rep(900)
  palco = Folha.montar(c.sl, 'palco')
  ok(xref_ok(palco) and not palco:find('/Count 1 ', 1, true), 'palco: o que não cabe continua em outra folha')
  c.sl.itens[2].nota = ('linha de anotação\n'):rep(150)
  b = Folha.montar(c.sl)
  ok(xref_ok(b) and tonumber(b:match('/Count (%d+)')) >= 3, 'anotação maior que uma folha continua na próxima')
  c.sl.itens = {}; c.M.definir(c.sl)
  ok(xref_ok(Folha.montar(c.sl)) and xref_ok(Folha.montar(c.sl, 'palco')), 'setlist vazio não quebra')
end

local f = io.open(SAIDA, 'w')
f:write(('%d testes, %d falhas\n'):format(total, falhas))
f:write(table.concat(linhas, '\n'), '\n')
f:close()
