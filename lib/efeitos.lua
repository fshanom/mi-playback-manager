-- Efeitos da GP-200 na linha do tempo: módulos trocados de estado por um trecho.
--
-- O trecho ("<cc>:1") faz o contrário do que o patch dali traz: liga o que está desligado, desliga o que está
-- ligado, e no fim devolve. O que cada patch traz vem do escaneamento (preset.mod); sem isso, vale desligado.
-- "<cc>:0" é o formato antigo, que sempre desliga.
--
-- Cada trecho é um item MIDI na faixa do módulo (pasta PEDALBOARD CTL), com P_EXT:MI_EFEITO = "<cc>:<1 liga | 0 desliga>".
-- Arrastar ou aparar o item no REAPER muda o trecho. O comando vai UMA vez no começo e uma depois de cada
-- troca de patch, que recarrega os módulos. Não repetir: até 2026-12-30 ia a cada 0,25 s, e o Filipe ouviu o
-- som cortando com o PRE ligado. Play ou pulo no meio do trecho: E.vigiar manda de novo, uma vez.
--
-- As faixas ficam ACIMA da PEDALBOARD. Medido no REAPER 7.66: ao dar play ele reenvia o último valor de
-- cada CC, mesmo o de outra música, na ordem das faixas. Vindo antes, o "desliga" velho é apagado pelo
-- patch que carrega em seguida; dentro do trecho, E.vigiar põe o efeito de volta. Parando, ele manda 0.

-- CTL não serve aqui: ele inverte a cada mensagem, com qualquer valor (medido no mesmo dia), e o REAPER
-- manda mensagens a mais ao dar play e ao parar. Trecho de CTL que já exista fica sem mandar nada.

local P = require 'pedaleira'
local CMD = require 'comandos_gp200'

local E = {}

local MARCA = 'P_EXT:MI_EFEITO'
local JUNTO = 0.02       -- s: pontas a essa distância são a mesma
local CARREGA = 0.1      -- s: do envio do patch até a GP-200 aceitar o módulo (o som novo chega inteiro em 0,04)
local PULO = 0.3         -- s: diferença entre a posição e o relógio que conta como pulo (loop, seek)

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

for _, cc in ipairs { 48, 57, 49, 50, 51, 52, 53, 54, 55, 56 } do   -- na ordem do sinal
  P.controles[#P.controles + 1] = { cc, nomes[cc .. ':1'] }
end
table.insert(P.marcas, { MARCA, function(chave) return E.serve(chave) and partes_da_chave(chave) or nil end })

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
  for _, i in ipairs(P.itens_ctl()) do
    local it = i.item
    local _, chave = reaper.GetSetMediaItemInfo_String(it, MARCA, '', false)
    if nomes[chave] then
      local pos = reaper.GetMediaItemInfo_Value(it, 'D_POSITION')
      lista[#lista + 1] = { item = it, chave = chave, cc = partes_da_chave(chave), pos = pos,
        fim = pos + reaper.GetMediaItemInfo_Value(it, 'D_LENGTH'), mudo = i.mudo }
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

-- Quando o comando do trecho sai, em ordem.
function E.envios(t, trocas)
  local tempos, com_patch = {}, false
  for _, v in ipairs(trocas) do
    local sai = v.pos - v.adianto
    if not v.mudo and v.pos < t.fim and sai + CARREGA > t.pos then
      if sai < t.pos + JUNTO then com_patch = true end   -- o patch apagaria o comando do começo
      tempos[#tempos + 1] = sai + CARREGA
    end
  end
  if not com_patch then tempos[#tempos + 1] = t.pos end
  table.sort(tempos)
  return tempos
end

-- O estado que o trecho deixa no fim.
function E.volta(trocas, t)
  local v = E.no_patch(trocas, t.cc, t.fim - 0.01 - 0.005)   -- antes de um patch que comece no fim
  if v == nil then return not E.liga(trocas, t.chave, t.pos) end
  return v
end

local function eventos(t, trocas)
  if not E.serve(t.chave) then return {} end
  local cc = partes_da_chave(t.chave)
  local liga = E.liga(trocas, t.chave, t.pos)
  local volta = E.volta(trocas, t)
  local valor = liga and 127 or 0
  local st = 0xB0 | P.dados.canal - 1
  local ate = P.antes_da_troca(trocas, t.fim)
  if ate - 0.01 < t.pos then return {} end
  local tempos = {}
  for _, seg in ipairs(E.envios(t, trocas)) do if seg < ate - 0.03 then tempos[#tempos + 1] = seg end end
  local ev = {}
  for _, seg in ipairs(tempos) do ev[#ev + 1] = { seg, string.char(st, cc, valor) } end
  ev[#ev + 1] = { ate - 0.01, string.char(st, cc, volta and 127 or 0) }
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
  local it = reaper.CreateNewMIDIItemInProj(P.criar_faixa_ctl(partes_da_chave(chave)), de, ate, false)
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
local visto_em, repor_em

-- O patch no ar traz este módulo ligado? Numa música sem troca, o do último patch antes dela, que é o que o
-- REAPER manda.
local function no_ar(trocas, cc, pos)
  local v = E.no_patch(trocas, cc, pos)
  if v ~= nil or P.valendo(trocas, pos) then return v end
  local ultima
  for _, t in ipairs(trocas) do if not t.mudo and t.pos <= pos then ultima = t end end
  local mod = ultima and ultima.preset and ultima.preset.mod
  if mod and indice[cc] then return mod:sub(indice[cc], indice[cc]) == '1' end
end

-- Play, loop ou pulo: o REAPER reenvia o último comando de cada módulo, mesmo o de outra música, junto com o
-- patch. Ali um "desliga" velho apagava o DLY e o RVB que o patch traz ligados (visto pelo Filipe em 2026-12-31),
-- mesmo saindo antes do patch (medido numa porta virtual). Aqui cada módulo volta ao que vale, uma vez só.
local function repor(pos)
  local trocas, trechos = P.trocas(), E.trechos()
  local ultimo, dentro = {}, {}      -- por cc: o último trecho que já começou, e o que vale agora
  for _, t in ipairs(trechos) do
    if E.serve(t.chave) and not t.mudo and t.pos <= pos + JUNTO then
      ultimo[t.cc] = t
      if pos < t.fim - JUNTO then dentro[t.cc] = t end
    end
  end
  for cc, t in pairs(ultimo) do
    local d = dentro[cc]
    if d then
      local perto = false       -- o MIDI do trecho acabou de mandar, ou já vai mandar
      for _, seg in ipairs(E.envios(d, trocas)) do if math.abs(pos - seg) < 0.2 then perto = true end end
      if not perto then P.mandar_cc(cc, E.liga(trocas, d.chave, d.pos) and 127 or 0) end
    else
      local vale = no_ar(trocas, cc, pos)
      if vale ~= nil and vale ~= E.volta(trocas, t) then P.mandar_cc(cc, vale and 127 or 0) end
    end
  end
end

function E.vigiar()
  if not P.proj or not reaper.ValidatePtr(P.proj, 'ReaProject*') then return end
  local estado = reaper.GetPlayStateEx(P.proj)
  local agora = reaper.time_precise()
  if estado & 1 == 1 then
    local comecou = tocava ~= P.proj
    local pos = reaper.GetPlayPositionEx(P.proj)
    local esperada = not comecou and onde + (agora - visto_em) * reaper.Master_GetPlayRate(P.proj)
    if comecou or math.abs(pos - esperada) > PULO then repor_em = agora + 0.12 end
    tocava, onde, devolver_em, visto_em = P.proj, pos, nil, agora
    if repor_em and agora >= repor_em and estado & 2 == 0 then repor_em = nil; repor(pos) end
    if E.ao_tocar and estado & 2 == 0 then E.ao_tocar(onde, agora, comecou) end   -- valores.lua
    return
  end
  repor_em = nil
  if tocava == P.proj then devolver_em = agora + 0.05 end
  tocava = nil
  if not devolver_em or agora < devolver_em then return end
  devolver_em = nil
  local trocas, trechos, vistos = P.trocas(), E.trechos(), {}
  if E.ao_parar then E.ao_parar(trocas, onde, estado & 2 == 2) end   -- valores.lua
  for _, t in ipairs(trechos) do
    if E.serve(t.chave) and not vistos[t.cc] then
      vistos[t.cc] = true
      local vale = no_ar(trocas, t.cc, onde)
      local aqui = estado & 2 == 2 and E.valendo(trechos, t.chave, onde)
      if aqui then vale = E.liga(trocas, t.chave, aqui.pos) end
      if vale ~= nil then P.mandar_cc(t.cc, vale and 127 or 0) end
    end
  end
end

return E
