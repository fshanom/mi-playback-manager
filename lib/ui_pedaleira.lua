-- Janela Pedaleira (ReaImGui): escolhe o patch pelo nome e põe a troca no cursor.

local T = require 'tema'
local P = require 'pedaleira'
local Rg = require 'regioes'

local UI = {}
local ImGui, ctx, F
local C = T.cor

local edicao = nil        -- { preset = nil|preset, nome, patch, abrir }
local excluir = nil       -- preset esperando a confirmação

function UI.iniciar(imgui, contexto, fontes) ImGui, ctx, F = imgui, contexto, fontes end
function UI.trocar_contexto(contexto, fontes) ctx, F = contexto, fontes end

local function rotulo(txt, cor)
  ImGui.PushFont(ctx, F.rotulo)
  ImGui.TextColored(ctx, cor or C.cinza_c, txt)
  ImGui.PopFont(ctx)
end

local function botao(label, w, inv)
  ImGui.PushFont(ctx, F.botao)
  if inv then
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.diag)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xF5F1E4FF)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonActive, 0xCFC9B5FF)
    ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.funeral)
  end
  local ok = ImGui.Button(ctx, label, w or 0, 0)
  if inv then ImGui.PopStyleColor(ctx, 4) end
  ImGui.PopFont(ctx)
  return ok
end

local function dica(txt)
  if ImGui.IsItemHovered(ctx, ImGui.HoveredFlags_DelayNormal) then ImGui.SetTooltip(ctx, txt) end
end

-- "compasso 17.1" contado a partir do começo da música, como na linha do tempo do Stage
local function compasso(pos, r)
  local _, medida = reaper.TimeMap2_timeToBeats(P.proj, pos + 0.001)
  local batida = reaper.TimeMap2_timeToBeats(P.proj, pos + 0.001)
  local base = 0
  if r then
    local _, m = reaper.TimeMap2_timeToBeats(P.proj, r.ini + 0.001)
    base = m
  end
  return ('%d.%d'):format(medida - base + 1, math.floor(batida) + 1)
end

-- topo --------------------------------------------------------------------------------

local function ajustes()
  if not ImGui.BeginPopup(ctx, 'ajustes') then return end
  rotulo('SAÍDA DA PEDALEIRA')
  ImGui.SetNextItemWidth(ctx, 280)
  if ImGui.BeginCombo(ctx, '##saida', P.dados.saida) then
    for _, s in ipairs(P.saidas()) do
      if ImGui.Selectable(ctx, s.nome .. '##' .. s.num, P.saida and s.num == P.saida.num) then
        P.dados.saida = s.nome
        P.salvar()
        P.acertar_saida()
      end
    end
    ImGui.EndCombo(ctx)
  end
  rotulo('CANAL MIDI')
  ImGui.SetNextItemWidth(ctx, 80)
  if ImGui.BeginCombo(ctx, '##canal', tostring(P.dados.canal)) then
    for c = 1, 16 do
      if ImGui.Selectable(ctx, tostring(c), c == P.dados.canal) then
        P.dados.canal = c
        P.salvar()
        P.acertar_trocas()
      end
    end
    ImGui.EndCombo(ctx)
  end
  local mudou, bpm = ImGui.Checkbox(ctx, 'Mandar o BPM junto (para o delay)', P.dados.bpm)
  if mudou then
    P.dados.bpm = bpm
    P.salvar()
    P.acertar_trocas()
  end
  dica('Ao parar, o REAPER manda BPM 0 para a pedaleira. Teste na GP-200 antes de usar no show.')
  ImGui.EndPopup(ctx)
end

local function topo()
  ImGui.AlignTextToFramePadding(ctx)
  rotulo('MI PEDALEIRA')
  ImGui.SameLine(ctx, 0, 16)
  if ImGui.Button(ctx, (P.aviso and 'Saída: ' .. P.dados.saida or 'Pronta: ' .. P.saida.nome) .. '##saida') then
    ImGui.OpenPopup(ctx, 'ajustes')
  end
  dica('Por onde o REAPER manda as trocas. Clique para mudar a saída ou o canal.')
  ajustes()
  if P.aviso then
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextColored(ctx, C.perigo, P.aviso)
    ImGui.PopTextWrapPos(ctx)
  end
  if P.sem_chase then
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextColored(ctx, C.perigo, 'Tocando do meio de uma música, o patch dali não entra: falta ligar o Chase MIDI do REAPER.')
    ImGui.PopTextWrapPos(ctx)
    if botao('LIGAR AGORA') then P.ligar_chase() end
  end
end

-- presets --------------------------------------------------------------------------------

local function janela_edicao(trocas)
  if edicao and edicao.abrir then ImGui.OpenPopup(ctx, 'Preset##editar'); edicao.abrir = false end
  if ImGui.BeginPopupModal(ctx, 'Preset##editar', nil, ImGui.WindowFlags_AlwaysAutoResize) then
    local e = edicao
    if not e then ImGui.CloseCurrentPopup(ctx); ImGui.EndPopup(ctx); return end
    rotulo('NOME')
    ImGui.SetNextItemWidth(ctx, 280)
    if ImGui.IsWindowAppearing(ctx) then ImGui.SetKeyboardFocusHere(ctx) end
    _, e.nome = ImGui.InputText(ctx, '##nome', e.nome)
    rotulo('PATCH NA GP-200 (01-A A 64-D)')
    ImGui.SetNextItemWidth(ctx, 100)
    _, e.patch = ImGui.InputText(ctx, '##patch', e.patch)
    local vale = P.numero(e.patch) ~= nil and e.nome:match('%S') ~= nil
    if e.preset then
      local n = P.usos(e.preset, trocas)
      if n > 0 then ImGui.TextColored(ctx, C.cinza_c, ('Muda também %d troca%s já marcada%s.'):format(n, n > 1 and 's' or '', n > 1 and 's' or '')) end
    end
    ImGui.Spacing(ctx)
    ImGui.BeginDisabled(ctx, not vale)
    if botao('GUARDAR', 120, true) then
      if e.preset then P.editar(e.preset, e.nome, e.patch) else P.novo(e.nome, e.patch) end
      edicao = nil
      ImGui.CloseCurrentPopup(ctx)
    end
    ImGui.EndDisabled(ctx)
    ImGui.SameLine(ctx)
    if botao('CANCELAR', 120) then edicao = nil; ImGui.CloseCurrentPopup(ctx) end
    ImGui.EndPopup(ctx)
  end
end

local function janela_excluir(trocas)
  if excluir and excluir.abrir then ImGui.OpenPopup(ctx, 'Excluir preset?'); excluir.abrir = false end
  if ImGui.BeginPopupModal(ctx, 'Excluir preset?', nil, ImGui.WindowFlags_AlwaysAutoResize) then
    if not excluir then ImGui.CloseCurrentPopup(ctx); ImGui.EndPopup(ctx); return end
    local n = P.usos(excluir.preset, trocas)
    ImGui.Text(ctx, ('Excluir "%s" da lista?'):format(P.rotulo(excluir.preset)))
    if n > 0 then ImGui.TextColored(ctx, C.cinza_c, ('As %d trocas dele continuam na faixa.'):format(n)) end
    ImGui.Spacing(ctx)
    if botao('EXCLUIR', 120, true) then P.excluir(excluir.preset); excluir = nil; ImGui.CloseCurrentPopup(ctx) end
    ImGui.SameLine(ctx)
    if botao('CANCELAR', 120) then excluir = nil; ImGui.CloseCurrentPopup(ctx) end
    ImGui.EndPopup(ctx)
  end
end

local function lista_presets(cursor, agora)
  local larg = ImGui.GetContentRegionAvail(ctx)
  local testar = 76
  for _, p in ipairs(P.dados.presets) do
    ImGui.PushID(ctx, p.id)
    local vale = agora and agora.id == p.id
    if vale then
      ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.diag)
      ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xF5F1E4FF)
      ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.funeral)
    end
    ImGui.PushStyleVar(ctx, ImGui.StyleVar_ButtonTextAlign, 0, 0.5)
    local clicou = ImGui.Button(ctx, p.patch .. '    ' .. p.nome .. '##por', larg - testar - 8, 0)
    ImGui.PopStyleVar(ctx)
    if vale then ImGui.PopStyleColor(ctx, 3) end
    dica('Põe a troca para este patch no cursor do REAPER. Botão direito: editar ou excluir.')
    if ImGui.BeginPopupContextItem(ctx, 'menu') then
      if ImGui.MenuItem(ctx, 'Editar') then edicao = { preset = p, nome = p.nome, patch = p.patch, abrir = true } end
      if ImGui.MenuItem(ctx, 'Excluir') then excluir = { preset = p, abrir = true } end
      ImGui.EndPopup(ctx)
    end
    ImGui.SameLine(ctx)
    ImGui.BeginDisabled(ctx, P.saida == nil)
    if ImGui.Button(ctx, 'Testar', testar, 0) then P.testar(p) end
    ImGui.EndDisabled(ctx)
    dica('Manda o patch para a pedaleira agora, sem marcar nada no projeto.')
    ImGui.PopID(ctx)
    if clicou then P.por(p, cursor) end
  end
end

-- trocas da música ------------------------------------------------------------------------

local function lista_trocas(trocas, r, agora)
  local daqui = {}
  for _, t in ipairs(trocas) do if P.musica_em(t.pos) == r then daqui[#daqui + 1] = t end end
  if #daqui == 0 then
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextColored(ctx, C.cinza_e, 'Nenhuma troca aqui. Ponha o cursor onde o patch muda e clique num preset.')
    ImGui.PopTextWrapPos(ctx)
    return
  end
  if r and daqui[1].pos > r.ini + 0.05 then
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextColored(ctx, C.cinza_c, 'Sem troca no começo: o REAPER repete a última troca que vier antes na linha do tempo, mesmo de outra música.')
    ImGui.PopTextWrapPos(ctx)
  end
  local tirar
  local larg = ImGui.GetContentRegionAvail(ctx)
  for i, t in ipairs(daqui) do
    ImGui.PushID(ctx, i)
    local nome = t.preset and P.rotulo(t.preset) or 'Preset excluído da lista'
    if t.mudo then nome = nome .. '  (muda)' end
    local x = ImGui.GetCursorPosX(ctx)
    if ImGui.Selectable(ctx, '##ir', agora and agora.item == t.item, 0, larg - 76, 0) then
      reaper.SetEditCurPos2(P.proj, t.pos, true, false)
    end
    dica('Leva o cursor até esta troca.')
    ImGui.SameLine(ctx, x + 6)
    ImGui.TextColored(ctx, C.cinza_c, compasso(t.pos, r))
    ImGui.SameLine(ctx, x + 70)
    ImGui.Text(ctx, nome)
    ImGui.SameLine(ctx, x + larg - 68)
    if ImGui.SmallButton(ctx, 'Tirar') then tirar = t end
    ImGui.PopID(ctx)
  end
  if tirar then P.tirar(tirar) end
end

-- Desenha um quadro. Devolve false quando a janela foi fechada.
function UI.desenhar()
  T.aplicar(ImGui, ctx)
  ImGui.PushFont(ctx, F.corpo)
  ImGui.SetNextWindowSize(ctx, 460, 760, ImGui.Cond_FirstUseEver)
  ImGui.SetNextWindowSizeConstraints(ctx, 360, 420, 10000, 10000)
  local visivel, aberto = ImGui.Begin(ctx, 'MI Pedaleira', true, ImGui.WindowFlags_NoCollapse)
  if visivel then
    local trocas = P.trocas()
    local tocando = reaper.GetPlayStateEx(P.proj) & 1 == 1
    local cursor = reaper.GetCursorPositionEx(P.proj)
    local onde = tocando and reaper.GetPlayPositionEx(P.proj) or cursor
    local r = P.musica_em(onde)
    local agora = P.valendo(trocas, onde)

    topo()
    ImGui.Spacing(ctx)
    ImGui.PushFont(ctx, F.medio)
    ImGui.Text(ctx, r and r.nome or 'Fora de uma música')
    ImGui.PopFont(ctx)
    ImGui.TextColored(ctx, C.cinza_c, (tocando and 'Tocando' or 'Cursor') .. ' no compasso ' .. compasso(onde, r)
      .. (agora and agora.preset and '  ·  ' .. P.rotulo(agora.preset) or ''))
    ImGui.Spacing(ctx)

    local _, alt = ImGui.GetContentRegionAvail(ctx)
    rotulo('TROCAS DESTA MÚSICA')
    if ImGui.BeginChild(ctx, 'trocas', 0, math.max(90, alt * 0.3), ImGui.ChildFlags_Border) then
      lista_trocas(trocas, r, agora)
      ImGui.EndChild(ctx)
    end
    ImGui.AlignTextToFramePadding(ctx)
    rotulo('PRESETS')
    ImGui.SameLine(ctx)
    if ImGui.SmallButton(ctx, '+ Novo') then edicao = { nome = '', patch = '', abrir = true } end
    if tocando then
      ImGui.SameLine(ctx)
      ImGui.TextColored(ctx, C.cinza_e, 'a troca entra no cursor, não onde está tocando')
    end
    if ImGui.BeginChild(ctx, 'presets', 0, 0, ImGui.ChildFlags_Border) then
      if #P.dados.presets == 0 then
        ImGui.TextColored(ctx, C.cinza_e, 'Nenhum preset ainda. Clique em + Novo.')
      end
      lista_presets(cursor, agora)
      ImGui.EndChild(ctx)
    end
    janela_edicao(trocas)
    janela_excluir(trocas)
    ImGui.End(ctx)
  end
  ImGui.PopFont(ctx)
  T.desaplicar(ImGui, ctx)
  return aberto
end

return UI
