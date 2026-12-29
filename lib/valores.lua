-- Valores da GP-200 na linha do tempo: volume do patch (knob 3, CC 20) e knobs 1 e 2 (CC 16 e 18), de 0 a 100.
--
-- O volume vai pelo knob 3: nos patches dele esse knob é o volume do patch (o escaneamento confere). O CC 7
-- faria o mesmo, mas ao parar o REAPER 7.66 manda 127 nele, ou seja, volume no máximo. Nestes ele manda 0, e
-- ao_parar devolve o valor do patch em seguida (medido em 2026-12-29).
--
-- Knobs 1 e 2 mexem no parâmetro que cada patch pôs neles (preset.k1, k2). A escala (o 0 e o 100 do knob, na
-- unidade do parâmetro) sai de uma medição na pedaleira (gp200.lua) e fica em P.dados.faixas.
--
-- Cada mudança é um item na faixa PEDALBOARD CTL com a marca do controle = "<s desde o começo>:<valor>;...".
-- Vale até a próxima mudança do mesmo controle ou a próxima troca de patch, que carrega os valores dela.

local P = require 'pedaleira'
local E = require 'efeitos'

local JUNTO = 0.02       -- s
local REPETE = 0.25      -- s: repõe o valor depois de um play no meio (o patch carrega por último)

local todos = {}

-- c = { id, cc, nome, marca, base(preset) }. base: o valor do patch de 0 a 100; nil não se sabe; -1 não dá.
local function controle(c)
local V = { id = c.id, cc = c.cc, nome = c.nome, base = c.base }
local MARCA, CC = c.marca, c.cc

function V.niveis()
  local lista = {}
  local tr = P.faixa_ctl()
  for i = 0, tr and reaper.CountTrackMediaItems(tr) - 1 or -1 do
    local it = reaper.GetTrackMediaItem(tr, i)
    local _, txt = reaper.GetSetMediaItemInfo_String(it, MARCA, '', false)
    local pontos = {}
    for s, v in txt:gmatch('([%d.]+):(%d+)') do
      pontos[#pontos + 1] = { tonumber(s), math.min(100, math.floor(tonumber(v))) }
    end
    if #pontos > 0 then
      local pos = reaper.GetMediaItemInfo_Value(it, 'D_POSITION')
      lista[#lista + 1] = { item = it, pos = pos, fim = pos + reaper.GetMediaItemInfo_Value(it, 'D_LENGTH'),
        pontos = pontos, mudo = reaper.GetMediaItemInfo_Value(it, 'B_MUTE') == 1 }
    end
  end
  table.sort(lista, function(a, b) return a.pos < b.pos end)
  return lista
end

local function valor_em(n, pos)
  local v = n.pontos[1][2]
  for _, p in ipairs(n.pontos) do if p[1] <= pos - n.pos + 0.0005 then v = p[2] end end
  return v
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
  if n then return valor_em(n, pos) end
  return V.do_patch(trocas, pos)
end

local function eventos(n, fim, volta)
  local st = string.char(0xB0 | P.dados.canal - 1, CC)
  local ev = {}
  local function por(seg, v) if seg < fim - 0.012 then ev[#ev + 1] = { seg, st .. string.char(v), #ev } end end
  for _, p in ipairs(n.pontos) do por(n.pos + p[1], p[2]) end
  for _, d in ipairs { 0.1 } do por(n.pos + d, valor_em(n, n.pos + d)) end
  for i = 1, math.floor((fim - n.pos) / REPETE) do
    local seg = n.pos + i * REPETE
    por(seg, valor_em(n, seg))
  end
  table.sort(ev, function(a, b) if a[1] == b[1] then return a[3] < b[3] end return a[1] < b[1] end)
  if volta and volta >= 0 then ev[#ev + 1] = { fim - 0.01, st .. string.char(volta) } end
  return ev
end

function V.rotulo(n)
  local de, ate = n.pontos[1][2], n.pontos[#n.pontos][2]
  local un = c.id == 'volume' and '' or '%'
  return de == ate and c.nome .. ' ' .. ate .. un or ('%s %d a %d%s'):format(c.nome, de, ate, un)
end

-- Encurta cada mudança até a próxima ou até a troca de patch, e refaz o MIDI. Sem ponto de undo.
function V.acertar(trocas)
  local niveis, mexeu = V.niveis(), 0
  for i, n in ipairs(niveis) do
    local fim, seguido = n.fim, false
    local function ate(pos) if pos > n.pos + JUNTO and pos < fim + JUNTO then fim, seguido = math.min(fim, pos), true end end
    for _, t in ipairs(trocas) do if not t.mudo then ate(t.pos) end end
    for j = i + 1, #niveis do if not niveis[j].mudo then ate(niveis[j].pos) end end
    local volta = not seguido and V.do_patch(trocas, fim - 0.015) or nil
    if fim - n.pos > 0.03 and P.arrumar_item(n, fim, V.rotulo(n), eventos(n, fim, volta)) then mexeu = mexeu + 1 end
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
    for i, p in ipairs(pontos) do txt[i] = ('%.3f:%d'):format(p[1], p[2]) end
    local it = reaper.CreateNewMIDIItemInProj(P.criar_faixa_ctl(), pos, r.fim, false)
    reaper.GetSetMediaItemInfo_String(it, MARCA, table.concat(txt, ';'), true)
    P.acertar_trocas()
  end)
end

-- Uma subida (ou descida) de v0 até v em dur segundos, um passo de volume por vez.
function V.rampa(v0, v, dur)
  if not v0 or v0 < 0 or v0 == v or dur <= 0 then return { { 0, v } } end
  local passos = math.min(math.abs(v - v0), math.max(1, math.floor(dur / 0.02)))
  local pontos = {}
  for i = 1, passos do pontos[i] = { dur * i / passos, math.floor(v0 + (v - v0) * i / passos + 0.5) } end
  table.insert(pontos, 1, { 0, v0 })
  return pontos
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

local efeitos = P.acertar_efeitos
P.acertar_efeitos = function(trocas)
  local n = efeitos(trocas)
  for _, V in ipairs(todos) do n = n + V.acertar(trocas) end
  return n
end
E.ao_parar = function(...) for _, V in ipairs(todos) do V.ao_parar(...) end end

return M
