-- Efeitos da GP-200 na linha do tempo: módulos trocados de estado por um trecho.
--
-- O trecho ("<cc>:1") faz o contrário do que o patch dali traz: liga o que está desligado, desliga o que está
-- ligado, e no fim devolve. O que cada patch traz vem do escaneamento (preset.mod); sem isso, vale desligado.
-- "<cc>:0" é o formato antigo, que sempre desliga.
--
-- Cada trecho é um item MIDI na faixa PEDALBOARD CTL, com P_EXT:MI_EFEITO = "<cc>:<1 liga | 0 desliga>".
-- Arrastar ou aparar o item no REAPER muda o trecho. O comando vai repetido (a cada 0,25 s
-- e logo depois de cada troca de patch): o módulo obedece ao valor (medido na GP-200 do
-- Filipe em 2026-12-29), e assim o efeito se acerta depois que o patch carrega, ao dar play no
-- meio e se o sem fio perder uma mensagem.
--
-- A faixa fica ACIMA da PEDALBOARD. Medido no REAPER 7.66: ao dar play ele reenvia o último valor de
-- cada CC, mesmo o de outra música, na ordem das faixas. Vindo antes, o "desliga" velho é apagado pelo
-- patch que carrega em seguida; dentro do trecho, a repetição põe o efeito de volta. Parando, ele manda 0.

-- CTL não serve aqui: ele inverte a cada mensagem, com qualquer valor (medido no mesmo dia), e o REAPER
-- manda mensagens a mais ao dar play e ao parar. Trecho de CTL que já exista fica sem mandar nada.

local P = require 'pedaleira'
local CMD = require 'comandos_gp200'

local E = {}

local MARCA = 'P_EXT:MI_EFEITO'
local JUNTO = 0.02       -- s: pontas a essa distância são a mesma
local DEPOIS = { 0, 0.1, 0.3 }   -- s: repetições depois do começo e de cada troca de patch
local REPETE = 0.25      -- s
E.MAX = 8

local nomes = {}
for _, c in ipairs(CMD.ctl) do nomes[c[2] .. ':1'] = c[1] .. ' (não manda)' end
for _, c in ipairs(CMD.modulos) do
  nomes[c[2] .. ':1'] = c[1]
  nomes[c[2] .. ':0'] = c[1] .. ' desl.'
end
function E.nome(chave) return nomes[chave] end

local eh_modulo = {}
for _, c in ipairs(CMD.modulos) do eh_modulo[c[2]] = true end
function E.serve(chave) return nomes[chave] ~= nil and eh_modulo[tonumber(chave:match('^%d+'))] == true end

local function partes_da_chave(chave)
  local cc, liga = chave:match('^(%d+):([01])$')
  return tonumber(cc), liga == '1' and 127 or 0
end

local indice = {}
for i, c in ipairs(CMD.modulos) do indice[c[2]] = i end

-- O patch que vale em pos traz este módulo ligado? nil se não se sabe.
function E.no_patch(trocas, cc, pos)
  local t = P.valendo(trocas, pos)
  local mod = t and t.preset and t.preset.mod
  if mod and indice[cc] then return mod:sub(indice[cc], indice[cc]) == '1' end
end

-- O trecho liga (true) ou desliga (false)? Quem decide é o patch de onde ele começa.
function E.liga(trocas, chave, pos)
  local cc, valor = partes_da_chave(chave)
  return valor == 127 and not E.no_patch(trocas, cc, pos)
end

-- O módulo está ligado em pos?
function E.ligado(trocas, trechos, chave, pos)
  local t = E.valendo(trechos, chave, pos)
  if t then return E.liga(trocas, chave, t.pos) end
  local cc, valor = partes_da_chave(chave)
  local no_patch = E.no_patch(trocas, cc, pos)
  if no_patch == nil then return valor == 0 end
  return no_patch
end

-- Os trechos do projeto, em ordem: { item, chave, cc, pos, fim }.
function E.trechos()
  local lista = {}
  local tr = P.faixa_ctl()
  for i = 0, tr and reaper.CountTrackMediaItems(tr) - 1 or -1 do
    local it = reaper.GetTrackMediaItem(tr, i)
    local _, chave = reaper.GetSetMediaItemInfo_String(it, MARCA, '', false)
    if nomes[chave] then
      local pos = reaper.GetMediaItemInfo_Value(it, 'D_POSITION')
      lista[#lista + 1] = { item = it, chave = chave, cc = partes_da_chave(chave), pos = pos,
        fim = pos + reaper.GetMediaItemInfo_Value(it, 'D_LENGTH'), mudo = reaper.GetMediaItemInfo_Value(it, 'B_MUTE') == 1 }
    end
  end
  table.sort(lista, function(a, b) if a.pos == b.pos then return a.chave < b.chave end return a.pos < b.pos end)
  return lista
end

-- O trecho deste efeito que vale numa posição.
function E.valendo(trechos, chave, pos)
  for _, t in ipairs(trechos) do
    if t.chave == chave and not t.mudo and pos > t.pos - JUNTO and pos < t.fim - JUNTO then return t end
  end
end

function E.rotulo(trocas, t)
  local desliga = E.serve(t.chave) and t.chave:sub(-1) == '1' and not E.liga(trocas, t.chave, t.pos)
  return E.nome(t.chave) .. (desliga and ' desl.' or '')
end

local function eventos(t, trocas)
  if not E.serve(t.chave) then return {} end
  local cc = partes_da_chave(t.chave)
  local liga = E.liga(trocas, t.chave, t.pos)
  local volta = E.no_patch(trocas, cc, t.fim - 0.01 - 0.005)   -- antes de um patch que comece no fim
  if volta == nil then volta = not liga end
  local valor = liga and 127 or 0
  local st = 0xB0 | P.dados.canal - 1
  local tempos = {}
  local function por(seg) if seg >= t.pos and seg < t.fim - 0.03 then tempos[#tempos + 1] = seg end end
  for _, d in ipairs(DEPOIS) do por(t.pos + d) end
  for _, v in ipairs(trocas) do
    if v.pos > t.pos + 0.001 and v.pos < t.fim then for _, d in ipairs(DEPOIS) do por(v.pos + d) end end
  end
  for i = 1, math.floor((t.fim - t.pos) / REPETE) do por(t.pos + i * REPETE) end
  table.sort(tempos)
  local ev = {}
  for _, seg in ipairs(tempos) do ev[#ev + 1] = { seg, string.char(st, cc, valor) } end
  ev[#ev + 1] = { t.fim - 0.01, string.char(st, cc, volta and 127 or 0) }
  return ev
end

-- Refaz o MIDI do que mudou (arrastado, aparado, patch ou andamento novo). Sem ponto de undo.
function E.acertar(trocas)
  local n = 0
  for _, t in ipairs(E.trechos()) do
    if t.fim - t.pos > 0.05 and P.arrumar_item(t, t.fim, E.rotulo(trocas, t), eventos(t, trocas)) then n = n + 1 end
  end
  return n
end
P.acertar_efeitos = E.acertar

local function criar(chave, de, ate)
  local it = reaper.CreateNewMIDIItemInProj(P.criar_faixa_ctl(), de, ate, false)
  reaper.GetSetMediaItemInfo_String(it, MARCA, chave, true)
end

-- Liga ou desliga um efeito em [de, ate], sem mexer no que ele faz fora dali.
function E.definir(chave, de, ate, liga)
  local cc = partes_da_chave(chave)
  P.com_undo((liga and 'põe ' or 'tira ') .. E.nome(chave), function()
    for _, t in ipairs(E.trechos()) do
      if t.cc == cc and t.fim > de - JUNTO and t.pos < ate + JUNTO then
        local tr = reaper.GetMediaItemTrack(t.item)
        if liga and t.chave == chave then          -- encosta ou cruza: vira um trecho só
          de, ate = math.min(de, t.pos), math.max(ate, t.fim)
          reaper.DeleteTrackMediaItem(tr, t.item)
        elseif t.fim > de + JUNTO and t.pos < ate - JUNTO then
          if t.fim > ate + JUNTO then criar(t.chave, ate, t.fim) end
          if t.pos < de - JUNTO then reaper.SetMediaItemInfo_Value(t.item, 'D_LENGTH', de - t.pos)
          else reaper.DeleteTrackMediaItem(tr, t.item) end
        end
      end
    end
    if liga then criar(chave, de, ate) end
    P.acertar_trocas()
  end)
end

function E.tirar(t) E.definir(t.chave, t.pos, t.fim, false) end

-- Troca o estado do efeito em pos, até o fim da música; de novo, devolve em pos. Devolve se começou um
-- trecho e, no 2º clique em cima do 1º, que ele sumiu.
function E.apertar(chave, r, pos)
  local trechos = E.trechos()
  local t = E.valendo(trechos, chave, pos)
  P.mandar_cc(partes_da_chave(chave), E.ligado(P.trocas(), trechos, chave, pos) and 0 or 127)
  if t then
    E.definir(chave, pos, t.fim, false)
    return false, pos < t.pos + JUNTO
  end
  local ate = r.fim
  for _, o in ipairs(trechos) do
    if o.cc == partes_da_chave(chave) and o.pos > pos and o.pos - 0.05 < ate then
      ate = math.max(pos + 0.06, o.pos - 0.05)   -- sem encostar: juntos, o 2º clique apagaria o que já estava adiante
    end
  end
  E.definir(chave, pos, ate, true)
  return true
end

-- Ao parar, o REAPER manda 0 em todo CC que ficou diferente de 0, e isso desligaria um módulo que o patch
-- traz ligado. Logo depois, devolve cada módulo usado ao que vale ali. Chamar a cada quadro.
local tocava, onde, devolver_em
function E.vigiar()
  if not P.proj or not reaper.ValidatePtr(P.proj, 'ReaProject*') then return end
  local estado = reaper.GetPlayStateEx(P.proj)
  local agora = reaper.time_precise()
  if estado & 1 == 1 then
    tocava, onde, devolver_em = P.proj, reaper.GetPlayPositionEx(P.proj), nil
    return
  end
  if tocava == P.proj then devolver_em = agora + 0.15 end
  tocava = nil
  if not devolver_em or agora < devolver_em then return end
  devolver_em = nil
  local trocas, trechos, vistos = P.trocas(), E.trechos(), {}
  for _, t in ipairs(trechos) do
    if E.serve(t.chave) and not vistos[t.cc] then
      vistos[t.cc] = true
      local vale = E.no_patch(trocas, t.cc, onde)
      local aqui = estado & 2 == 2 and E.valendo(trechos, t.chave, onde)
      if aqui then vale = E.liga(trocas, t.chave, aqui.pos) end
      if vale ~= nil then P.mandar_cc(t.cc, vale and 127 or 0) end
    end
  end
end

-- Os efeitos à mão numa música: os escolhidos e os que ela já usa.
function E.da_musica(r, trechos)
  local m = P.achar_pads(r)
  local lista, tem = {}, {}
  local function por(c) if E.serve(c) and not tem[c] and #lista < E.MAX then tem[c] = true; lista[#lista + 1] = c end end
  for _, c in ipairs(m and m.efeitos or { '55:1', '56:1', '54:1', '49:1' }) do por(c) end
  for _, t in ipairs(trechos) do if P.musica_em(t.pos) == r then por(t.chave) end end
  return lista
end

function E.guardar(r, pads, lista)
  P.fixar_pads(r, pads)
  P.achar_pads(r).efeitos = lista
  P.salvar()
end

return E
