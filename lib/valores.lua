-- Valores da GP-200 na linha do tempo: volume do patch (knob 3, CC 20) e knobs 1 e 2 (CC 16 e 18), de 0 a 100.
--
-- O volume vai pelo knob 3: nos patches dele esse knob é o volume do patch (o escaneamento confere). O CC 7
-- faria o mesmo, mas ao parar o REAPER 7.66 manda 127 nele, ou seja, volume no máximo. Nestes ele manda 0, e
-- ao_parar devolve o valor do patch em seguida (medido em 2026-12-29).
--
-- Knobs 1 e 2 mexem no parâmetro que cada patch pôs neles (preset.k1, k2). A escala (o 0 e o 100 do knob, na
-- unidade do parâmetro) sai de uma medição na pedaleira (gp200.lua) e fica em P.dados.faixas.
--
-- Cada mudança é um item na faixa do controle, com a marca dele (P_EXT). O que vale é o MIDI do item: cada CC é
-- um ponto, e pode ser editado à mão no editor MIDI, com as curvas do REAPER. Os poucos CCs que o programa
-- acrescenta (repetir depois do patch, devolver no fim) ficam anotados na marca, "m2;<ppq>:<valor>;...", para
-- não virarem pontos. Marca sem "m2" é um item novo ou da 0.8.0: "<s desde o começo>:<valor>[:<forma>];...".
-- Vale até a próxima mudança do mesmo controle ou a próxima troca de patch, que carrega os valores dela.

local P = require 'pedaleira'
local E = require 'efeitos'

local JUNTO = 0.02       -- s
local DEPOIS = 0.1       -- s depois do patch, que carrega por último
local REPETE = 0.5       -- s: tocando, a janela aberta repete o valor parado (play no meio, mensagem perdida)
local CURVA = '^\xFF\x0FCCBZ '

local todos = {}

-- c = { id, cc, nome, marca, base(preset) }. base: o valor do patch de 0 a 100; nil não se sabe; -1 não dá.
local function controle(c)
local V = { id = c.id, cc = c.cc, nome = c.nome, base = c.base }
local MARCA, CC = c.marca, c.cc

table.insert(P.marcas, { MARCA, function() return CC end })

-- Os pontos do item: { s desde o começo, valor, forma (0 a 5, do REAPER), tensao, mudo }.
local function ler(it, pos, fim, txt)
  local pontos = {}
  if txt:sub(1, 2) ~= 'm2' then
    for s, v, f in txt:gmatch('([%d.]+):(%d+):?(%d*)') do
      pontos[#pontos + 1] = { tonumber(s), math.min(100, math.floor(tonumber(v))), tonumber(f) or 0 }
    end
    return pontos
  end
  local take = reaper.GetActiveTake(it)
  if not take or not reaper.TakeIsMIDI(take) then return pontos end
  local autos = {}
  for a, v in txt:gmatch('(%d+:(%d+))') do autos[a], autos[v] = true, true end
  local _, buf = reaper.MIDI_GetAllEvts(take, '')
  local i, ppq, ultimo = 1, 0, nil
  while i <= #buf do
    local salto, bits, msg
    salto, bits, msg, i = ('i4Bs4'):unpack(buf, i)
    ppq = ppq + salto
    if #msg == 3 and msg:byte(1) & 0xF0 == 0xB0 and msg:byte(2) == CC then
      ultimo = nil
      local seg = reaper.MIDI_GetProjTimeFromPPQPos(take, ppq)
      -- cortando, o REAPER recomeça a contagem no 2º pedaço: ali o automático do fim se acha pelo lugar
      local no_fim = math.abs(seg - fim + 0.015) < 0.01 and autos[tostring(msg:byte(3))]
      if not no_fim and not autos[('%d:%d'):format(ppq, msg:byte(3))] then
        ultimo = { seg - pos, math.min(100, msg:byte(3)), bits >> 4, nil, bits & 2 == 2 }
        pontos[#pontos + 1] = ultimo
      end
    elseif ultimo and msg:find(CURVA) and #msg >= 12 then
      ultimo[4] = ('<f'):unpack(msg, 9)
    end
  end
  return pontos
end

function V.niveis()
  local lista = {}
  for _, i in ipairs(P.itens_ctl()) do
    local it = i.item
    local _, txt = reaper.GetSetMediaItemInfo_String(it, MARCA, '', false)
    if txt ~= '' then
      local pos = reaper.GetMediaItemInfo_Value(it, 'D_POSITION')
      local fim = pos + reaper.GetMediaItemInfo_Value(it, 'D_LENGTH')
      lista[#lista + 1] = { item = it, marca = txt, pos = pos, fim = fim,
        pontos = ler(it, pos, fim, txt), mudo = i.mudo }
    end
  end
  table.sort(lista, function(a, b) return a.pos < b.pos end)
  return lista
end

-- As curvas do editor, por aproximação: servem para mostrar e repetir; quem toca a curva é o REAPER.
local FORMAS = { function(x) return x end, function(x) return x * x * (3 - 2 * x) end,
  function(x) return 1 - (1 - x) ^ 3 end, function(x) return x ^ 3 end, function(x) return x end }

-- O valor em pos e o ponto de onde ele vem. nil antes do primeiro ponto.
local function valor_em(n, pos)
  local s = pos - n.pos + 0.0005
  local a, b
  for _, p in ipairs(n.pontos) do
    if not p[5] then
      if p[1] <= s or not a and p[1] <= DEPOIS + 0.02 then a, b = p, nil elseif a and not b then b = p end
    end
  end
  if not a then return nil end
  local forma = b and FORMAS[a[3]]
  if not forma or b[1] <= a[1] then return a[2], a end
  local x = math.max(0, math.min(1, (s - a[1]) / (b[1] - a[1])))
  return math.floor(a[2] + (b[2] - a[2]) * forma(x) + 0.5), a, b
end

local function valendo(niveis, pos)
  local achou
  for _, n in ipairs(niveis) do
    if not n.mudo and pos > n.pos - JUNTO and pos < n.fim - JUNTO then achou = n end
  end
  return achou
end
V.valendo = valendo

function V.do_patch(trocas, pos)
  local t = P.valendo(trocas, pos)
  return t and t.preset and c.base(t.preset)
end

function V.em(trocas, niveis, pos)
  local n = valendo(niveis, pos)
  return n and valor_em(n, pos) or V.do_patch(trocas, pos)
end

local function eventos(n, fim, volta, com_patch)
  local st = string.char(0xB0 | P.dados.canal - 1, CC)
  local ev = {}
  local function por(seg, v, forma, tensao, mudo, auto)
    ev[#ev + 1] = { seg, st .. string.char(v), (forma or 0) << 4 | (mudo and 2 or 0), tensao, auto = auto, ordem = #ev }
  end
  -- item cortado ou aparado pela frente: começa no valor em que a curva estava
  local v, de, ate = valor_em(n, n.pos)
  if v and de[1] < -0.0005 then por(n.pos, v, ate and de[3], de[4]) end
  for _, p in ipairs(n.pontos) do if p[1] >= -0.0005 then por(n.pos + math.max(0, p[1]), p[2], p[3], p[4], p[5]) end end
  local function automatico(seg, forma)
    local agora, a, b = valor_em(n, seg)
    if agora then por(seg, agora, forma or b and a[3], not forma and a[4] or nil, nil, true) end
  end
  if com_patch and n.pos + DEPOIS < fim - 0.03 then automatico(n.pos + DEPOIS) end
  if volta and volta >= 0 then
    local _, _, b = valor_em(n, fim - 0.02)
    if b then automatico(fim - 0.02, 0) end          -- senão a linha deslizaria até o valor do patch
    por(fim - 0.01, volta, 0, nil, nil, true)
  end
  table.sort(ev, function(x, y) if x[1] == y[1] then return x.ordem < y.ordem end return x[1] < y[1] end)
  return ev
end

function V.rotulo(n)
  local de, ate = valor_em(n, n.pos), valor_em(n, n.fim - 0.02)
  if not ate then return c.nome .. ' (vazio)' end
  de = de or ate
  local un = c.id == 'volume' and '' or '%'
  return de == ate and c.nome .. ' ' .. ate .. un or ('%s %d a %d%s'):format(c.nome, de, ate, un)
end

-- Repete o valor que vale em pos, se ele não estiver deslizando ali.
function V.repetir(pos)
  local n = valendo(V.niveis(), pos)
  if not n or pos < n.pos + DEPOIS or pos > n.fim - 0.2 then return end
  local v = valor_em(n, pos)
  if v and v == valor_em(n, pos - 0.1) and v == valor_em(n, pos + 0.15) then V.mandar(v) end
end

-- Encurta cada mudança até a próxima ou até a troca de patch, e refaz o MIDI. Sem ponto de undo.
function V.acertar(trocas)
  local niveis, mexeu = V.niveis(), 0
  for i, n in ipairs(niveis) do
    local fim, seguido, com_patch = n.fim, false, false
    local function ate(pos) if pos > n.pos + JUNTO and pos < fim + JUNTO then fim, seguido = math.min(fim, pos), true end end
    for _, t in ipairs(trocas) do
      if not t.mudo then
        -- acaba antes de o patch sair: um deslize que passasse dali mexeria no patch novo
        ate(t.pos - t.adianto > n.pos + JUNTO and t.pos - t.adianto or t.pos)
        if t.pos > fim and t.pos - fim < P.MAX_ADIANTO / 1000 + JUNTO then seguido = true end
        if math.abs(t.pos - n.pos) < DEPOIS then com_patch = true end
      end
    end
    for j = i + 1, #niveis do if not niveis[j].mudo then ate(niveis[j].pos) end end
    local volta = not seguido and V.do_patch(trocas, fim - 0.015) or nil
    if fim - n.pos > 0.03 then
      local ev = eventos(n, fim, volta, com_patch)
      n.fim = fim
      local nome = V.rotulo(n)
      n.fim = n.pos + reaper.GetMediaItemInfo_Value(n.item, 'D_LENGTH')
      local mudou, autos = P.arrumar_item(n, fim, nome, ev)
      local marca = 'm2;' .. autos
      if marca ~= n.marca then
        reaper.GetSetMediaItemInfo_String(n.item, MARCA, marca, true)
        mudou = true
      end
      if mudou then mexeu = mexeu + 1 end
    end
  end
  return mexeu
end

local function apagar(n) reaper.DeleteTrackMediaItem(reaper.GetMediaItemTrack(n.item), n.item) end

-- Tira de [de, ate] o que já houver, sem ponto de undo.
function V.abrir_espaco(de, ate)
  for _, n in ipairs(V.niveis()) do
    if n.pos > de - JUNTO and n.pos <= ate then apagar(n)
    elseif n.pos <= de - JUNTO and n.fim > de then reaper.SetMediaItemInfo_Value(n.item, 'D_LENGTH', de - n.pos) end
  end
end

-- Grava uma mudança em pos. pontos = { { s desde pos, volume }, ... }. Vale até a próxima, a próxima troca ou o fim.
function V.gravar(r, pos, pontos)
  P.com_undo(c.nome .. ' ' .. pontos[#pontos][2], function()
    V.abrir_espaco(pos, pos + pontos[#pontos][1])
    local txt = {}
    for i, p in ipairs(pontos) do txt[i] = ('%.3f:%d:%d'):format(p[1], p[2], p[3] or 0) end
    local it = reaper.CreateNewMIDIItemInProj(P.criar_faixa_ctl(CC), pos, r.fim, false)
    reaper.GetSetMediaItemInfo_String(it, MARCA, table.concat(txt, ';'), true)
    P.acertar_trocas()
  end)
end

-- Uma subida (ou descida) de v0 até v em dur segundos: dois pontos ligados por uma linha.
function V.rampa(v0, v, dur)
  if not v0 or v0 < 0 or v0 == v or dur <= 0 then return { { 0, v } } end
  return { { 0, v0, 1 }, { dur, v } }
end

function V.tirar(n) P.com_undo('tira ' .. c.nome, function() apagar(n); P.acertar_trocas() end) end

-- Daqui em diante, o volume do patch.
function V.voltar(n, pos)
  P.com_undo(c.nome .. ' do patch', function()
    if pos < n.pos + JUNTO then apagar(n) else reaper.SetMediaItemInfo_Value(n.item, 'D_LENGTH', pos - n.pos) end
    P.acertar_trocas()
  end)
end

function V.mandar(v) P.mandar_cc(CC, v) end

-- O REAPER acabou de parar e zerou este controle: devolve o valor. Sem isso o volume ficaria mudo.
function V.ao_parar(trocas, onde, pausado)
  local niveis = V.niveis()
  if #niveis == 0 then return end
  local v = pausado and V.em(trocas, niveis, onde) or V.do_patch(trocas, onde)
  if not v then          -- música sem patch: vale o último antes dela, que é o que o REAPER mandou
    for _, t in ipairs(trocas) do if not t.mudo and t.pos <= onde and t.preset then v = c.base(t.preset) end end
  end
  if v and v >= 0 then V.mandar(v) end
end

todos[#todos + 1] = V
return V
end

local M = { todos = todos }

M.volume = controle { id = 'volume', cc = 20, nome = 'Volume', marca = 'P_EXT:MI_VOLUME',
  base = function(p) return p.vol end }

-- A escala do parâmetro que um knob controla: { no 0, no 100 }, ou nil se ainda não foi medida.
function M.faixa(k) return k and P.dados.faixas[k.fx .. ':' .. k.param] end

for i = 1, 2 do
  M['knob' .. i] = controle { id = 'knob' .. i, cc = 14 + 2 * i, nome = 'Knob ' .. i, marca = 'P_EXT:MI_KNOB' .. i,
    base = function(p)
      local k = p['k' .. i]
      local f = M.faixa(k)
      if not k then return p.mod and -1 or nil end
      if not f then return nil end
      if f[1] == f[2] then return -1 end
      return math.max(0, math.min(100, math.floor((k.valor - f[1]) / (f[2] - f[1]) * 100 + 0.5)))
    end }
end

for _, V in ipairs { M.volume, M.knob1, M.knob2 } do P.controles[#P.controles + 1] = { V.cc, V.nome:upper() } end

local efeitos = P.acertar_efeitos
P.acertar_efeitos = function(trocas)
  local n = efeitos(trocas)
  for _, V in ipairs(todos) do n = n + V.acertar(trocas) end
  return n
end

-- Tocando. Dar play no meio carrega o patch por último, e ele apaga o valor: aqui ele volta.
local repetir_em
E.ao_tocar = function(pos, agora, comecou)
  if comecou then repetir_em = agora + 0.12 end
  if not repetir_em or agora < repetir_em then return end
  repetir_em = agora + REPETE
  for _, V in ipairs(todos) do V.repetir(pos) end
end
E.ao_parar = function(...) for _, V in ipairs(todos) do V.ao_parar(...) end end

return M
