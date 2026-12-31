-- Janela Pedalboard (ReaImGui): escolhe o patch pelo nome e põe a troca no cursor.

local T = require 'tema'
local P = require 'pedaleira'
local Rg = require 'regioes'
local G = require 'gp200'
local CMD = require 'comandos_gp200'
local E = require 'efeitos'
local Valores = require 'valores'

local UI = {}
local ImGui, ctx, F
local icones             -- nome do bloco -> desenho (icones_blocos.lua)
local C = T.cor

local edicao = nil        -- { preset = nil|preset, nome, patch, abrir }
local excluir = nil       -- preset esperando a confirmação
local escolha = nil       -- escolher um patch na lista toda: { feito(preset), busca, abrir }
local escanear = nil      -- { abrir, de, ate, nomes }

function UI.iniciar(imgui, contexto, fontes)
  ImGui, ctx, F = imgui, contexto, fontes
  icones = require 'icones_blocos' (ImGui)
end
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

local reconexao, reconexao_ate = nil, 0

local function botao_reconectar()
  ImGui.BeginDisabled(ctx, reaper.GetPlayStateEx(P.proj) ~= 0)
  if botao('RECONECTAR MIDI') then
    local ok = G.reabrir_midi()
    P.acertar_saida()
    reconexao = not ok and 'Não deu: pare a música em todas as abas de projeto.'
      or P.saida and 'MIDI reaberto. Saída: ' .. P.saida.nome
      or ('MIDI reaberto, mas "%s" não apareceu.'):format(P.dados.saida)
    reconexao_ate = reaper.time_precise() + 6
  end
  ImGui.EndDisabled(ctx)
  dica('Ligou o dongle ou o pedalboard com o REAPER já aberto? Reabre os aparelhos MIDI, com a música parada.')
  if reaper.time_precise() < reconexao_ate then
    ImGui.PushTextWrapPos(ctx, ImGui.GetCursorPosX(ctx) + 280)
    ImGui.TextColored(ctx, C.cinza_c, reconexao)
    ImGui.PopTextWrapPos(ctx)
  end
end

local adianto            -- ms, enquanto arrasta

local function ajustes()
  if not ImGui.BeginPopup(ctx, 'ajustes') then return end
  rotulo('SAÍDA DO PEDALBOARD')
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
  botao_reconectar()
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
  rotulo('ADIANTAR A TROCA DE PATCH')
  ImGui.SetNextItemWidth(ctx, 280)
  local mexeu, ms = ImGui.SliderInt(ctx, '##adianto', adianto or P.dados.adianto, 0, P.MAX_ADIANTO, '%d ms', ImGui.SliderFlags_AlwaysClamp)
  if mexeu then adianto = ms end
  if ImGui.IsItemDeactivated(ctx) and adianto then
    if adianto ~= P.dados.adianto then
      P.dados.adianto = adianto
      P.salvar()
      P.acertar_trocas()
    end
    adianto = nil
  end
  dica('O patch sai este tanto antes do ponto marcado, para o som novo chegar na hora. A GP-200 leva uns 40 ms. Blocos, volume e knobs não mudam.')
  local mudou, bpm = ImGui.Checkbox(ctx, 'Mandar o BPM junto (para o delay)', P.dados.bpm)
  if mudou then
    P.dados.bpm = bpm
    P.salvar()
    P.acertar_trocas()
  end
  dica('Ao parar, o REAPER manda BPM 0 para o pedalboard. Teste na GP-200 antes de usar no show.')
  ImGui.EndPopup(ctx)
end

local aba = 'programar'

local function topo()
  if botao('PROGRAMAR', 0, aba == 'programar') then aba = 'programar' end
  ImGui.SameLine(ctx, 0, 6)
  if botao('PATCHES', 0, aba == 'patches') then aba = 'patches' end
  dica('A lista de patches da pedaleira: escanear, renomear e testar.')
  ImGui.SameLine(ctx, 0, 6)
  if botao('COMANDOS', 0, aba == 'comandos') then aba = 'comandos' end
  dica('Testa CTL, módulos, volume, knobs e expressão na pedaleira.')
  ImGui.PushFont(ctx, F.botao)
  local w = ImGui.CalcTextSize(ctx, 'AJUSTES') + 28
  ImGui.PopFont(ctx)
  ImGui.SameLine(ctx)
  ImGui.SetCursorPosX(ctx, ImGui.GetCursorPosX(ctx) + ImGui.GetContentRegionAvail(ctx) - w)
  if botao('AJUSTES', w) then ImGui.OpenPopup(ctx, 'ajustes') end
  dica('Saída: ' .. (P.saida and P.saida.nome or P.dados.saida))
  ajustes()
  if P.aviso then
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextColored(ctx, C.perigo, P.aviso)
    ImGui.PopTextWrapPos(ctx)
    if not P.saida then ImGui.PushID(ctx, 'aviso'); botao_reconectar(); ImGui.PopID(ctx) end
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

local function escolher_banco(id, valor)
  ImGui.SetNextItemWidth(ctx, 70)
  if ImGui.BeginCombo(ctx, id, ('%02d'):format(valor)) then
    for b = 1, 64 do
      if ImGui.Selectable(ctx, ('%02d'):format(b), b == valor) then valor = b end
    end
    ImGui.EndCombo(ctx)
  end
  return valor
end

local function resultado()
  local e = escanear
  if #G.lidos == 0 then
    ImGui.Text(ctx, 'O pedalboard respondeu, mas nenhum patch tem nome.')
    if botao('FECHAR', 120) then return true end
    return
  end
  if not e.ate then e.de, e.ate = 1, G.lidos[#G.lidos].n // 4 + 1 end
  rotulo('IMPORTAR DO BANCO')
  e.de = escolher_banco('##de', e.de)
  ImGui.SameLine(ctx); ImGui.AlignTextToFramePadding(ctx); ImGui.Text(ctx, 'ao'); ImGui.SameLine(ctx)
  e.ate = escolher_banco('##ate', e.ate)
  local novos, outros = P.comparar(G.lidos, e.de, e.ate)
  ImGui.Text(ctx, ('%d novo%s.'):format(#novos, #novos == 1 and '' or 's'))
  ImGui.TextColored(ctx, C.cinza_c, (e.modulos or 0) > 0 and ('Já guardei os efeitos ligados de %d patches da lista.'):format(e.modulos)
    or 'Não consegui ler os efeitos ligados dos patches.')
  if #outros > 0 then
    _, e.nomes = ImGui.Checkbox(ctx, ('Trocar também o nome de %d que já est%s na lista'):format(#outros, #outros == 1 and 'á' or 'ão'), e.nomes)
    dica('As trocas já marcadas continuam. Desligado, fica o nome que você deu aqui.')
  end
  if ImGui.BeginChild(ctx, 'lidos', 400, 280, ImGui.ChildFlags_Border) then
    for _, l in ipairs(novos) do ImGui.Text(ctx, P.nome_patch(l.n) .. '    ' .. l.nome) end
    for _, o in ipairs(outros) do
      ImGui.TextColored(ctx, e.nomes and C.diag or C.cinza_e, P.nome_patch(o.n) .. '    ' .. o.preset.nome
        .. (e.nomes and '  >  ' .. o.nome or '  (no pedalboard: ' .. o.nome .. ')'))
    end
    if #novos + #outros == 0 then ImGui.TextColored(ctx, C.cinza_e, 'A lista já está igual ao pedalboard.') end
    ImGui.EndChild(ctx)
  end
  ImGui.BeginDisabled(ctx, #novos == 0 and not (e.nomes and #outros > 0))
  local fechar = botao('IMPORTAR', 120, true)
  if fechar then P.importar(novos, e.nomes and outros) end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  return botao('CANCELAR', 120) or fechar
end

local function abrir_escanear()
  escanear = { abrir = true, nomes = false }
  G.iniciar(P.saida_ligada)
end

local function janela_escanear()
  if not escanear then return end
  if escanear.abrir then ImGui.OpenPopup(ctx, 'Escanear pedalboard'); escanear.abrir = false end
  G.quadro()
  if G.estado == 'pronto' and not escanear.modulos then escanear.modulos = P.guardar_modulos(G.lidos) end
  if ImGui.BeginPopupModal(ctx, 'Escanear pedalboard', nil, ImGui.WindowFlags_AlwaysAutoResize) then
    local fechar
    if G.estado == 'lendo' then
      ImGui.Text(ctx, 'Lendo os nomes dos patches da GP-200...')
      ImGui.ProgressBar(ctx, G.atual / 256, 400, 0, ('%d de 256'):format(G.atual))
      ImGui.TextColored(ctx, C.cinza_e, 'Só leitura: nada muda no pedalboard.')
      fechar = botao('CANCELAR', 120)
    elseif G.estado == 'pronto' then
      ImGui.PushStyleColor(ctx, ImGui.Col_FrameBg, 0x45484AFF)   -- a do tema some no fundo do modal
      fechar = resultado()
      ImGui.PopStyleColor(ctx)
    else
      ImGui.PushTextWrapPos(ctx, 400)
      ImGui.Text(ctx, G.erro or '')
      ImGui.PopTextWrapPos(ctx)
      local rodando = reaper.GetPlayState() ~= 0
      if escanear.parando and not rodando then
        escanear.parando = nil
        G.iniciar(P.saida_ligada)
      elseif botao(rodando and 'PARAR E ESCANEAR' or 'TENTAR DE NOVO', 190, true) then
        if rodando then escanear.parando = true; reaper.OnStopButton() else G.iniciar(P.saida_ligada) end
      end
      ImGui.SameLine(ctx)
      fechar = botao('FECHAR', 120)
    end
    if fechar then G.cancelar(); escanear = nil; ImGui.CloseCurrentPopup(ctx) end
    ImGui.EndPopup(ctx)
  else
    escanear.abrir = true   -- fechou sem ser pelos botões (perdeu o foco): não perde a leitura
  end
end

-- programar --------------------------------------------------------------------------------

local recado, recado_ate = nil, 0
local function avisar(txt) recado, recado_ate = txt, reaper.time_precise() + 6 end

local function escolher(feito) escolha = { feito = feito, busca = '', abrir = true } end

local function tocar_parar(tocando)
  if tocando then reaper.OnStopButtonEx(P.proj) else reaper.OnPlayButtonEx(P.proj) end
end

local function ir_para(pos, tocando) reaper.SetEditCurPos2(P.proj, pos, true, tocando) end

local function musica(r, tocando)
  ImGui.PushFont(ctx, F.medio)
  ImGui.SetNextItemWidth(ctx, -1)
  if ImGui.BeginCombo(ctx, '##musica', r and r.nome or 'Escolha a música', ImGui.ComboFlags_HeightLarge) then
    for i, m in ipairs(Rg.lista) do
      if ImGui.Selectable(ctx, m.nome .. '##' .. i, m == r) then
        if tocando then reaper.OnStopButtonEx(P.proj) end
        ir_para(m.ini, false)
      end
      if m == r and ImGui.IsWindowAppearing(ctx) then ImGui.SetScrollHereY(ctx) end
    end
    ImGui.EndCombo(ctx)
  end
  ImGui.PopFont(ctx)
end

-- Tocando, o patch clicado vira uma troca naquele ponto exato. Parado, só testa.
local function apertar(p, r, lista, tocando)
  P.testar(p)
  if tocando and r then
    local pos = reaper.GetPlayPositionEx(P.proj)
    P.fixar_pads(r, lista)
    P.por(p, pos)
    avisar(('Gravado: %s no compasso %s.'):format(p.nome, compasso(pos, r)))
  else
    avisar('Testando ' .. P.rotulo(p) .. '.')
  end
end

local function transporte(r, tocando)
  local w = (ImGui.GetContentRegionAvail(ctx) - 8) / 2
  ImGui.BeginDisabled(ctx, r == nil)
  if botao('DO COMEÇO', w) then
    if tocando then reaper.OnStopButtonEx(P.proj) end
    ir_para(r.ini, false)
    reaper.OnPlayButtonEx(P.proj)
  end
  ImGui.EndDisabled(ctx)
  dica('Toca a música desde o início.')
  ImGui.SameLine(ctx, 0, 8)
  if botao((tocando and 'PARAR' or 'PLAY') .. '##play', w, tocando) then tocar_parar(tocando) end
  dica('Barra de espaço.')
  -- sempre uma linha: os patches não podem sair do lugar
  local txt = recado and reaper.time_precise() < recado_ate and recado
    or tocando and 'Clique num patch para gravar aqui.'
    or 'Parado: grava no cursor, patch só testa.'
  ImGui.AlignTextToFramePadding(ctx)
  ImGui.TextColored(ctx, tocando and C.diag or C.cinza_c, txt)
  if P.pode_desfazer() then
    ImGui.SameLine(ctx)
    ImGui.SetCursorPosX(ctx, ImGui.GetCursorPosX(ctx) + math.max(0, ImGui.GetContentRegionAvail(ctx) - 82))
    if ImGui.Button(ctx, 'Desfazer', 82, 0) then P.desfazer(); avisar('Desfeito.') end
    dica('Desfaz a última troca posta ou mudada aqui.')
  end
end

local function desenhar_pads(lista, r, agora, tocando)
  local larg = ImGui.GetContentRegionAvail(ctx)
  local cols = larg >= 640 and 4 or 2
  local w = (larg - 8 * (cols - 1)) / cols
  for i = 1, math.min(#lista + 1, P.MAX_PADS) do
    local p = lista[i]
    if (i - 1) % cols > 0 then ImGui.SameLine(ctx, 0, 8) end
    ImGui.PushID(ctx, 'pad' .. i)
    local vale = p and agora and p.id == agora.id
    if vale then
      ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.diag)
      ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xF5F1E4FF)
      ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.funeral)
    end
    ImGui.PushStyleVar(ctx, ImGui.StyleVar_ButtonTextAlign, p and 0 or 0.5, 0.5)
    local clicou = ImGui.Button(ctx, p and ('%d   %s'):format(i, p.nome) or '+ Patch', w, 46)
    ImGui.PopStyleVar(ctx)
    if vale then ImGui.PopStyleColor(ctx, 3) end
    if p then
      -- no apertar, não no soltar: a troca é no tempo da música
      if ImGui.IsItemClicked(ctx, ImGui.MouseButton_Left) then apertar(p, r, lista, tocando) end
      dica(P.rotulo(p) .. '. Tecla ' .. i .. '. Botão direito: mudar ou tirar daqui.')
      if ImGui.BeginPopupContextItem(ctx, 'menu') then
        if ImGui.MenuItem(ctx, 'Mudar o patch') then
          escolher(function(novo) lista[i] = novo; P.guardar_pads(r, lista) end)
        end
        if ImGui.MenuItem(ctx, 'Tirar daqui') then table.remove(lista, i); P.guardar_pads(r, lista) end
        ImGui.EndPopup(ctx)
      end
    elseif clicou then
      escolher(function(novo) P.por_no_pad(r, lista, novo) end)
    end
    ImGui.PopID(ctx)
  end
end

-- efeitos: módulos ------------------------------------------------------------------------

-- Todos os blocos que a GP-200 liga e desliga por MIDI, na ordem do sinal. O volume não tem esse comando.
local BLOCOS = {
  { 'PRE', 'Comp/boost', 'Q' }, { 'WAH', 'Pedal wah', 'W' }, { 'DST', 'Distorção', 'E' },
  { 'AMP', 'Amplificador', 'R' }, { 'NR', 'Corta ruído', 'T' }, { 'CAB', 'Caixa', 'Y' },
  { 'EQ', 'Equalizador', 'U' }, { 'MOD', 'Modulação', 'I' }, { 'DLY', 'Delay', 'O' }, { 'RVB', 'Reverb', 'P' },
}
for _, b in ipairs(BLOCOS) do
  for _, c in ipairs(CMD.modulos) do if c[1] == b[1] then b.chave = c[2] .. ':1' end end
end

-- Onde a música está: tocando, o que se ouve; parada, o cursor. Pausada, o ponto da pausa, até o cursor
-- ser levado para outro lugar.
local cursor_da_pausa
local function posicao()
  local estado, cursor = reaper.GetPlayStateEx(P.proj), reaper.GetCursorPositionEx(P.proj)
  if estado & 2 == 0 then
    cursor_da_pausa = nil
    return estado & 1 == 1 and reaper.GetPlayPositionEx(P.proj) or cursor
  end
  cursor_da_pausa = cursor_da_pausa or cursor
  return cursor == cursor_da_pausa and reaper.GetPlayPositionEx(P.proj) or cursor
end

-- O 1º clique põe a entrada do efeito, o 2º a saída: na hora, tocando, ou no cursor, com a música parada.
local function apertar_efeito(chave, r, pads)
  local pos = posicao()
  P.fixar_pads(r, pads)
  local trocas = P.trocas()
  local estava = E.ligado(trocas, E.trechos(), chave, pos)
  local comecou, sumiu = E.apertar(chave, r, pos)
  if sumiu then return avisar(E.nome(chave) .. ': tirado daqui.') end
  local vale = P.valendo(trocas, pos)
  if comecou and not vale then return avisar(E.nome(chave) .. ' liga aqui. Falta o patch desta parte.') end
  if comecou and vale.preset and not vale.preset.mod then return avisar(E.nome(chave) .. ' liga aqui. Escaneie: não sei se o patch já traz.') end
  avisar(('%s %s em %s.'):format(E.nome(chave), estava and 'desliga' or 'liga', compasso(pos, r)))
end

local function desenhar_efeitos(trechos, r, pads, onde, trocas)
  rotulo('EFEITOS')
  local falta = false      -- patch da música que ninguém leu: não se sabe o que ele traz ligado
  for _, p in ipairs(pads) do falta = falta or not p.mod or not p.vol or not p.knobs end
  if falta then
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextColored(ctx, C.diag, 'Falta ler os patches do pedalboard: o que cada um traz ligado, o volume e os knobs.')
    ImGui.PopTextWrapPos(ctx)
    if botao('ESCANEAR AGORA (CABO USB)', -1, true) then abrir_escanear() end
    ImGui.Spacing(ctx)
  end
  local larg = ImGui.GetContentRegionAvail(ctx)
  local cols = larg >= 900 and 10 or 5
  local w, h = (larg - 8 * (cols - 1)) / cols, 80
  local dl = ImGui.GetWindowDrawList(ctx)
  local function texto(fonte, cor, txt, x, y, centro)
    ImGui.PushFont(ctx, fonte)
    local tw = ImGui.CalcTextSize(ctx, txt)
    if not centro then ImGui.DrawList_AddText(dl, x, y, cor, txt)
    elseif tw <= w - 6 then ImGui.DrawList_AddText(dl, x + (w - tw) / 2, y, cor, txt) end
    ImGui.PopFont(ctx)
  end
  for i, b in ipairs(BLOCOS) do
    if (i - 1) % cols > 0 then ImGui.SameLine(ctx, 0, 8) end
    local aceso = E.ligado(trocas, trechos, b.chave, onde)
    local x, y = ImGui.GetCursorScreenPos(ctx)
    if aceso then
      ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.diag)
      ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xF5F1E4FF)
    end
    ImGui.Button(ctx, '##bloco' .. b[1], w, h)
    if aceso then ImGui.PopStyleColor(ctx, 2) end
    -- no apertar, não no soltar, como os patches
    if ImGui.IsItemClicked(ctx, ImGui.MouseButton_Left) then apertar_efeito(b.chave, r, pads) end
    dica(b[2] .. '. Claro = ligado. Cada clique troca: tocando, na hora; parado, onde está o cursor. Tecla ' .. b[3] .. '.')
    texto(F.rotulo, aceso and C.funeral or C.cinza_c, b[3], x + 6, y + 4)
    icones[b[1]](dl, aceso and C.funeral or C.diag, x + w / 2 - 14, y + 6)
    texto(F.medio, aceso and C.funeral or C.diag, b[1], x, y + 37, true)
    texto(F.rotulo, aceso and C.funeral or C.cinza_c, b[2], x, y + 61, true)
  end
end

-- volume e knobs -----------------------------------------------------------------------------------

local SUBIDAS = { { 'na hora', 0 }, { 'em 1 comp.', 1 }, { 'em 2 comp.', 2 }, { 'em 4 comp.', 4 } }
local subida = {}        -- id do controle -> posição em SUBIDAS
local arraste            -- arrastando: { id, v, pos, pontos (só tocando), mandado, quando }
local NOME_BLOCO = { [0] = 'PRE', 'WAH', 'DST', 'AMP', 'NR', 'CAB', 'EQ', 'MOD', 'DLY', 'RVB', 'VOL' }

local function compassos_em_s(pos, n)
  local b, m = reaper.TimeMap2_timeToBeats(P.proj, pos + 0.001)
  return reaper.TimeMap2_beatsToTime(P.proj, b, m + n) - pos - 0.001
end

-- Uma barra. Tocando, grava o movimento como foi feito. Parado, a mudança entra no cursor ao soltar.
-- formato(v): como mostrar o valor do knob.
local function barra(V, r, trocas, onde, tocando, formato)
  ImGui.PushID(ctx, V.id)
  local niveis = V.niveis()
  local no_patch = V.do_patch(trocas, onde)
  local nivel = V.valendo(niveis, onde)
  local meu = arraste and arraste.id == V.id and arraste or nil
  local valor = meu and meu.v or V.em(trocas, niveis, onde)
  local larg = ImGui.GetContentRegionAvail(ctx)
  ImGui.SetNextItemWidth(ctx, larg - 126 - 84 - 16)
  local mudou, v = ImGui.SliderInt(ctx, '##' .. V.id, valor, 0, 100, formato and formato(valor) or '%d', ImGui.SliderFlags_AlwaysClamp)
  local soltou = ImGui.IsItemDeactivated(ctx)
  dica(('Salvo no patch: %s. Tocando, o movimento fica gravado; parado, a mudança entra no cursor.')
    :format(formato and formato(no_patch) or no_patch))
  local agora = reaper.time_precise()
  if mudou then
    if not meu then
      meu = { id = V.id, pos = onde, quando = 0, pontos = tocando and {} or nil }
      arraste = meu
      if tocando then      -- o que já estava gravado aqui não pode brigar com a mão
        V.abrir_espaco(onde, onde)
        P.acertar_trocas()
      end
    end
    meu.v = v
    if meu.pontos and onde >= meu.pos then table.insert(meu.pontos, { onde - meu.pos, v }) end
  end
  if meu and meu.mandado ~= meu.v and (soltou or agora - meu.quando > 0.03) then
    V.mandar(meu.v)
    meu.mandado, meu.quando = meu.v, agora
  end
  local passo = subida[V.id] or 1
  if meu and soltou then
    arraste = nil
    local pontos = meu.pontos
    if pontos then pontos[1][1] = 0
    else
      local n = SUBIDAS[passo][2]
      pontos = V.rampa(V.em(trocas, niveis, meu.pos), meu.v, n > 0 and compassos_em_s(meu.pos, n) or 0)
    end
    V.gravar(r, meu.pos, pontos)
    avisar(('%s %s em %s.'):format(V.nome, formato and formato(meu.v) or meu.v, compasso(meu.pos, r)))
  end
  ImGui.SameLine(ctx, 0, 8)
  ImGui.SetNextItemWidth(ctx, 126)
  if ImGui.BeginCombo(ctx, '##subida', SUBIDAS[passo][1]) then
    for i, s in ipairs(SUBIDAS) do if ImGui.Selectable(ctx, s[1], i == passo) then subida[V.id] = i end end
    ImGui.EndCombo(ctx)
  end
  dica('Com a música parada: o valor muda na hora, ou desliza até o novo em 1, 2 ou 4 compassos.')
  ImGui.SameLine(ctx, 0, 8)
  ImGui.BeginDisabled(ctx, nivel == nil)
  if botao('DO PATCH', 84) then
    V.voltar(nivel, onde)
    V.mandar(no_patch)
    avisar(('%s do patch em %s.'):format(V.nome, compasso(onde, r)))
  end
  ImGui.EndDisabled(ctx)
  dica('Daqui em diante, volta ao valor salvo no patch.')
  ImGui.PopID(ctx)
end

local function recado(txt)
  ImGui.PushTextWrapPos(ctx, 0)
  ImGui.TextColored(ctx, C.cinza_e, txt)
  ImGui.PopTextWrapPos(ctx)
end

local medindo            -- o knob que está sendo medido

local function desenhar_knob(i, k, preset, r, trocas, onde, tocando)
  local V = Valores['knob' .. i]
  rotulo(('KNOB %d: %s'):format(i, NOME_BLOCO[k.bloco]))
  local f = Valores.faixa(k)
  if not f then
    if medindo then
      recado('Medindo...')
    else
      ImGui.BeginDisabled(ctx, tocando)
      if botao(('MEDIR O KNOB %d (DONGLE + CABO USB)'):format(i), -1) then
        G.medir(P.saida_ligada, function() P.testar(preset) end, P.mandar_cc, V.cc, k)
        medindo = k
      end
      ImGui.EndDisabled(ctx)
      dica('Descobre a escala deste parâmetro. O pedalboard vai para este patch e fica mudo por um segundo. Nada é gravado nele.')
    end
    return
  end
  if f[1] == f[2] then return recado('Este parâmetro não se mexe pelo knob.') end
  local decimal = math.abs(f[2] - f[1]) < 50
  barra(V, r, trocas, onde, tocando, function(v)
    return (decimal and '%.1f' or '%.0f'):format(f[1] + (f[2] - f[1]) * v / 100)
  end)
end

local function desenhar_valores(r, trocas, onde, tocando)
  G.quadro_medicao()
  local m = G.medicao
  if medindo and m and m.estado ~= 'medindo' then
    if m.estado == 'pronto' then P.guardar_faixa(medindo, m.faixa); avisar('Knob medido. Já pode usar.')
    else avisar(m.erro) end
    medindo, G.medicao = nil, nil
  end
  local troca = P.valendo(trocas, onde)
  local p = troca and troca.preset
  rotulo('VOLUME')
  if not p or not p.vol then
    arraste = nil
    return recado('Ponha um patch nesta parte, já lido do pedalboard, para mexer no volume e nos knobs.')
  end
  if p.vol < 0 then recado('O knob 3 deste patch não está no volume, então não dá para mexer nele daqui.')
  else barra(Valores.volume, r, trocas, onde, tocando) end
  for i = 1, 2 do if p['k' .. i] then desenhar_knob(i, p['k' .. i], p, r, trocas, onde, tocando) end end
  if p.knobs and not p.k1 and not p.k2 then recado('Knobs 1 e 2: vazios neste patch.') end
end

-- O patch de uma linha: os da música primeiro, e a lista toda em "Outro patch...".
local function combo_patch(linha, r, lista, herda)
  local t = linha.troca
  local txt = t and (t.preset and t.preset.nome or 'Patch excluído da lista') .. (t.mudo and '  (muda)' or '')
    or herda and herda.nome or 'escolha'
  local function por(p)
    P.por_no_pad(r, lista, p)
    P.por(p, t and t.pos or linha.pos)
  end
  if not t then ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.cinza_e) end
  local aberto = ImGui.BeginCombo(ctx, '##patch', txt)
  if not t then ImGui.PopStyleColor(ctx) end
  if not aberto then
    if not t and herda then dica('Continua o patch anterior. Clique para trocar aqui.') end
    return
  end
  for i, p in ipairs(lista) do
    if ImGui.Selectable(ctx, p.nome .. '##' .. i, t and t.id == p.id) then por(p) end
  end
  ImGui.Separator(ctx)
  if ImGui.Selectable(ctx, 'Outro patch...') then escolher(por) end
  ImGui.EndCombo(ctx)
end

-- A música inteira em ordem: cada marker com o seu patch e, entre eles, as trocas gravadas no play.
local function lista_partes(trocas, r, lista, onde, tocando, trechos)
  local partes, soltas = P.partes(r, trocas)
  local linhas = {}
  for _, p in ipairs(partes) do linhas[#linhas + 1] = p end
  for _, t in ipairs(trechos) do
    if P.musica_em(t.pos) == r then linhas[#linhas + 1] = { pos = t.pos, trecho = t } end
  end
  for _, V in ipairs(Valores.todos) do
    for _, n in ipairs(V.niveis()) do
      if P.musica_em(n.pos) == r then linhas[#linhas + 1] = { pos = n.pos, nivel = n, V = V } end
    end
  end
  for _, t in ipairs(soltas) do linhas[#linhas + 1] = { pos = t.pos, troca = t } end
  local function ordem(l) return l.nome and l.pos - 0.02 or l.pos end   -- a parte antes do que começa nela
  table.sort(linhas, function(a, b) return ordem(a) < ordem(b) end)
  local larg = ImGui.GetContentRegionAvail(ctx)
  local col = math.floor(larg * 0.42)
  local atual, herda, tirar
  for i, l in ipairs(linhas) do if l.pos <= onde + 0.02 then atual = i end end
  for i, l in ipairs(linhas) do
    ImGui.PushID(ctx, ('%.4f%s'):format(l.pos, l.trecho and l.trecho.chave or l.nivel and l.V.id or ''))
    local x = ImGui.GetCursorPosX(ctx)
    if ImGui.Selectable(ctx, '##ir', i == atual, 0, col - 8, ImGui.GetFrameHeight(ctx)) then ir_para(l.pos, tocando) end
    dica(l.nome and 'Compasso ' .. compasso(l.pos, r) .. '. Clique para ir até aqui.' or 'Clique para ir até aqui.')
    ImGui.SameLine(ctx, x + (l.nome and 6 or 20))
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.TextColored(ctx, l.nome and C.diag or C.cinza_c, l.nome or compasso(l.pos, r))
    ImGui.SameLine(ctx, x + col)
    if l.nivel then
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.Text(ctx, ('%s até %s'):format(l.V.rotulo(l.nivel), l.nivel.fim > r.fim - 0.02 and 'o fim' or compasso(l.nivel.fim, r)))
      ImGui.SameLine(ctx, x + larg - 28)
      if ImGui.Button(ctx, '×', 28, 0) then l.V.tirar(l.nivel) end
      dica('Tira esta mudança.')
    elseif l.trecho then
      ImGui.AlignTextToFramePadding(ctx)
      local t = l.trecho
      ImGui.Text(ctx, not E.serve(t.chave) and E.nome(t.chave)
        or ('%s até %s'):format(E.rotulo(trocas, t), t.fim > r.fim - 0.02 and 'o fim' or compasso(t.fim, r)))
      ImGui.SameLine(ctx, x + larg - 28)
      if ImGui.Button(ctx, '×', 28, 0) then E.tirar(l.trecho) end
      dica('Tira este efeito daqui.')
    else
      ImGui.SetNextItemWidth(ctx, larg - col - 34)
      combo_patch(l, r, lista, herda)
    end
    if l.troca then
      ImGui.SameLine(ctx, x + larg - 28)
      if ImGui.Button(ctx, '×', 28, 0) then tirar = l.troca end
      dica('Tira esta troca.')
      if l.troca.preset and not l.troca.mudo then herda = l.troca.preset end
    end
    ImGui.PopID(ctx)
  end
  if tirar then P.fixar_pads(r, lista); P.tirar(tirar) end
end

local function janela_escolha()
  if escolha and escolha.abrir then ImGui.OpenPopup(ctx, 'Escolher patch'); escolha.abrir = false end
  if ImGui.BeginPopupModal(ctx, 'Escolher patch', nil, ImGui.WindowFlags_AlwaysAutoResize) then
    local e = escolha
    if not e then ImGui.CloseCurrentPopup(ctx); ImGui.EndPopup(ctx); return end
    local pronto
    ImGui.PushStyleColor(ctx, ImGui.Col_FrameBg, 0x45484AFF)
    ImGui.SetNextItemWidth(ctx, 340)
    if ImGui.IsWindowAppearing(ctx) then ImGui.SetKeyboardFocusHere(ctx) end
    _, e.busca = ImGui.InputTextWithHint(ctx, '##busca', 'Buscar pelo nome ou número', e.busca)
    ImGui.PopStyleColor(ctx)
    local busca = P.simples(e.busca)
    if ImGui.BeginChild(ctx, 'escolher', 340, 300, ImGui.ChildFlags_Border) then
      for _, p in ipairs(P.dados.presets) do
        if P.simples(p.patch .. ' ' .. p.nome):find(busca, 1, true) then
          if ImGui.Selectable(ctx, p.patch .. '    ' .. p.nome .. '##' .. p.id) then
            e.feito(p)
            pronto = true
          end
        end
      end
      ImGui.EndChild(ctx)
    end
    if botao('CANCELAR', 120) then pronto = true end
    if pronto then escolha = nil; ImGui.CloseCurrentPopup(ctx) end
    ImGui.EndPopup(ctx)
  end
end

local function teclas(lista, r, tocando)
  if not ImGui.IsWindowFocused(ctx, ImGui.FocusedFlags_RootAndChildWindows) then return end
  if ImGui.IsAnyItemActive(ctx) or ImGui.IsPopupOpen(ctx, '', ImGui.PopupFlags_AnyPopup) then return end
  for i, p in ipairs(lista) do
    if ImGui.IsKeyPressed(ctx, ImGui['Key_' .. i], false) or ImGui.IsKeyPressed(ctx, ImGui['Key_Keypad' .. i], false) then
      apertar(p, r, lista, tocando)
    end
  end
  for _, b in ipairs(BLOCOS) do
    if ImGui.IsKeyPressed(ctx, ImGui['Key_' .. b[3]], false) and ImGui.GetKeyMods(ctx) == 0 then
      apertar_efeito(b.chave, r, lista)
    end
  end
  if ImGui.IsKeyPressed(ctx, ImGui.Key_Space, false) then tocar_parar(tocando) end
end

local function lista_presets()
  local larg = ImGui.GetContentRegionAvail(ctx)
  for _, p in ipairs(P.dados.presets) do
    ImGui.PushID(ctx, p.id)
    local x = ImGui.GetCursorPosX(ctx)
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.TextColored(ctx, C.cinza_c, p.patch)
    ImGui.SameLine(ctx, x + 60)
    ImGui.Text(ctx, p.nome)
    ImGui.SameLine(ctx, x + larg - 184)
    ImGui.BeginDisabled(ctx, P.saida == nil)
    if ImGui.Button(ctx, 'Testar', 74, 0) then P.testar(p) end
    ImGui.EndDisabled(ctx)
    dica('Manda o patch agora para a pedaleira. Não precisa do cabo USB.')
    ImGui.SameLine(ctx, 0, 6)
    if ImGui.Button(ctx, 'Editar', 70, 0) then edicao = { preset = p, nome = p.nome, patch = p.patch, abrir = true } end
    ImGui.SameLine(ctx, 0, 6)
    if ImGui.Button(ctx, '×', 28, 0) then excluir = { preset = p, abrir = true } end
    dica('Excluir da lista. Pede confirmação.')
    ImGui.PopID(ctx)
  end
end

-- comandos ---------------------------------------------------------------------------------

local mandado = {}       -- cc -> último valor mandado daqui (a pedaleira não conta o estado dela)
local pendente, ultimo_envio = {}, 0

local function mandar(cc, valor)
  P.mandar_cc(cc, valor)
  mandado[cc] = valor
end

local function liga_desliga(lista)
  local larg = ImGui.GetContentRegionAvail(ctx)
  local x0 = ImGui.GetCursorPosX(ctx)
  local cols = larg >= 700 and 3 or 2
  local w = (larg - 16 * (cols - 1)) / cols
  local wb = (w - 52 - 6) / 2
  for i, c in ipairs(lista) do
    local nome, cc = c[1], c[2]
    local x = x0 + (i - 1) % cols * (w + 16)
    if (i - 1) % cols > 0 then ImGui.SameLine(ctx, x) end
    ImGui.PushID(ctx, cc)
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.Text(ctx, nome)
    ImGui.SameLine(ctx, x + 52)
    if botao('LIGA', wb, mandado[cc] == 127) then mandar(cc, 127) end
    dica(('CC %d, valor 127'):format(cc))
    ImGui.SameLine(ctx, x + 52 + wb + 6)
    if botao('DESL.', wb, mandado[cc] == 0) then mandar(cc, 0) end
    dica(('CC %d, valor 0'):format(cc))
    ImGui.PopID(ctx)
  end
end

local function aba_comandos()
  ImGui.PushTextWrapPos(ctx, 0)
  ImGui.TextColored(ctx, C.cinza_c, 'Só para testar: vai direto para a pedaleira e nada é gravado. O claro é o último que saiu daqui.')
  ImGui.PopTextWrapPos(ctx)
  ImGui.BeginDisabled(ctx, P.saida == nil)
  ImGui.Spacing(ctx)
  rotulo('CTL (CADA CLIQUE INVERTE)')
  local w = (ImGui.GetContentRegionAvail(ctx) - 24) / 4
  for i, c in ipairs(CMD.ctl) do
    if (i - 1) % 4 > 0 then ImGui.SameLine(ctx, 0, 8) end
    if botao(c[1], w) then P.mandar_cc(c[2], 127) end
    dica('A GP-200 inverte o CTL a cada mensagem. Na música, use os módulos que ele aciona.')
  end
  ImGui.Spacing(ctx)
  rotulo('MÓDULOS')
  liga_desliga(CMD.modulos)
  ImGui.Spacing(ctx)
  rotulo('VALORES (0 A 100)')
  for _, c in ipairs(CMD.valores) do
    local nome, cc = c[1], c[2]
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.Text(ctx, nome)
    ImGui.SameLine(ctx, 100)
    ImGui.SetNextItemWidth(ctx, -1)
    local v = pendente[cc] or mandado[cc]
    local mudou, novo = ImGui.SliderInt(ctx, '##' .. cc, v or 0, 0, 100, v and '%d' or 'arraste')
    if mudou then pendente[cc] = math.max(0, math.min(100, novo)) end
    dica(('CC %d. Só manda quando você arrasta.'):format(cc))
  end
  ImGui.EndDisabled(ctx)
  -- arrastando, no máximo 20 por segundo: o sem fio não precisa de mais que isso
  local agora = reaper.time_precise()
  if next(pendente) and agora - ultimo_envio > 0.05 then
    for cc, v in pairs(pendente) do mandar(cc, v) end
    pendente, ultimo_envio = {}, agora
  end
end

-- Desenha um quadro. Devolve false quando a janela foi fechada.
function UI.desenhar()
  T.aplicar(ImGui, ctx)
  ImGui.PushFont(ctx, F.corpo)
  ImGui.SetNextWindowSize(ctx, 460, 860, ImGui.Cond_FirstUseEver)
  ImGui.SetNextWindowSizeConstraints(ctx, 360, 420, 10000, 10000)
  local visivel, aberto = ImGui.Begin(ctx, 'MI Pedalboard', true, ImGui.WindowFlags_NoCollapse)
  if visivel then
    local trocas = P.trocas()
    local tocando = reaper.GetPlayStateEx(P.proj) & 1 == 1
    local onde = posicao()
    local r = P.musica_em(onde)
    local agora = P.valendo(trocas, onde)

    topo()
    ImGui.Spacing(ctx)
    if aba == 'programar' then
      musica(r, tocando)
      if r then
        local pads = P.pads(r, trocas)
        transporte(r, tocando)
        desenhar_pads(pads, r, agora, tocando)
        local trechos = E.trechos()
        desenhar_efeitos(trechos, r, pads, onde, trocas)
        desenhar_valores(r, trocas, onde, tocando)
        ImGui.Spacing(ctx)
        rotulo('O QUE ACONTECE NA MÚSICA')
        local _, resto = ImGui.GetContentRegionAvail(ctx)
        if ImGui.BeginChild(ctx, 'partes', 0, math.max(120, resto), ImGui.ChildFlags_Border) then
          lista_partes(trocas, r, pads, onde, tocando, trechos)
          ImGui.EndChild(ctx)
        end
        teclas(pads, r, tocando)
      else
        ImGui.TextColored(ctx, C.cinza_c, 'Escolha a música acima para ver as partes dela.')
      end
    elseif aba == 'comandos' then
      aba_comandos()
    else
      if botao('ESCANEAR PEDALBOARD') then
        abrir_escanear()
      end
      dica('Traz os nomes dos patches da GP-200 ligada no cabo USB. Só leitura.')
      ImGui.SameLine(ctx)
      if botao('+ NOVO') then edicao = { nome = '', patch = '', abrir = true } end
      if ImGui.BeginChild(ctx, 'presets', 0, 0, ImGui.ChildFlags_Border) then
        if #P.dados.presets == 0 then ImGui.TextColored(ctx, C.cinza_e, 'Nenhum patch ainda. Escaneie ou clique em + NOVO.') end
        lista_presets()
        ImGui.EndChild(ctx)
      end
    end
    janela_escolha()
    janela_edicao(trocas)
    janela_excluir(trocas)
    janela_escanear()
    ImGui.End(ctx)
  end
  ImGui.PopFont(ctx)
  T.desaplicar(ImGui, ctx)
  return aberto
end

return UI
