-- Interface (ReaImGui): telas SHOW e MONTAR.

local U = require 'util'
local T = require 'tema'
local M = require 'motor'
local D = require 'dados'
local Rg = require 'regioes'
local MIDI = require 'midi'
local Folha = require 'folha'

local UI = {}
UI.mapear_midi = false

local ImGui, ctx, F
local C = T.cor

UI.modo = 'show'
UI.checagem = {}
UI.rolar_para_atual = true
local ultimo_atual = nil
local renomeando = nil   -- buffer do nome ao renomear/criar setlist
local anotando = nil     -- uid da música aberta nas anotações (tela MONTAR)
local anotando_pausa = false   -- em vez da música, a pausa depois dela
local focar_nota = false
local pdf_msg = nil      -- { texto, caminho, erro, ate }: resultado da última exportação

function UI.iniciar(imgui, contexto, fontes)
  ImGui, ctx, F = imgui, contexto, fontes
  local m = reaper.GetExtState('MI_PLAYBACK', 'modo')
  if m == 'montar' or m == 'show' then UI.modo = m end
end

function UI.trocar_contexto(contexto, fontes)
  ctx, F = contexto, fontes
end

local function definir_modo(m)
  UI.modo = m
  reaper.SetExtState('MI_PLAYBACK', 'modo', m, true)
end

-- peças pequenas -------------------------------------------------------------

local function rotulo(txt, cor)
  ImGui.PushFont(ctx, F.rotulo)
  ImGui.TextColored(ctx, cor or C.cinza_c, txt)
  ImGui.PopFont(ctx)
end

local function texto(txt, fonte, cor)
  if fonte then ImGui.PushFont(ctx, fonte) end
  if cor then ImGui.TextColored(ctx, cor, txt) else ImGui.Text(ctx, txt) end
  if fonte then ImGui.PopFont(ctx) end
end

-- Escreve alinhado à direita da área disponível, na mesma linha.
local function texto_direita(txt, fonte, cor, margem)
  if fonte then ImGui.PushFont(ctx, fonte) end
  local w = ImGui.CalcTextSize(ctx, txt)
  local disp = ImGui.GetContentRegionAvail(ctx)
  ImGui.SameLine(ctx, ImGui.GetCursorPosX(ctx) + disp - w - (margem or 0))
  if cor then ImGui.TextColored(ctx, cor, txt) else ImGui.Text(ctx, txt) end
  if fonte then ImGui.PopFont(ctx) end
end

local function chip(txt, invertido, cor)
  ImGui.PushFont(ctx, F.rotulo)
  local w, h = ImGui.CalcTextSize(ctx, txt)
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)
  local px, py = 7, 4
  if invertido then
    ImGui.DrawList_AddRectFilled(dl, x, y, x + w + 2 * px, y + h + 2 * py, cor or C.diag, 4)
    ImGui.DrawList_AddText(dl, x + px, y + py, C.funeral, txt)
  else
    ImGui.DrawList_AddRect(dl, x, y, x + w + 2 * px, y + h + 2 * py, cor or C.cinza_e, 4)
    ImGui.DrawList_AddText(dl, x + px, y + py, cor or C.cinza_c, txt)
  end
  ImGui.Dummy(ctx, w + 2 * px, h + 2 * py)
  ImGui.PopFont(ctx)
end

-- Botão; `inv` = destaque por inversão (creme com texto preto).
local function botao(label, w, h, inv, fonte)
  ImGui.PushFont(ctx, fonte or F.botao)
  if inv then
    ImGui.PushStyleColor(ctx, ImGui.Col_Button, C.diag)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonHovered, 0xF5F1E4FF)
    ImGui.PushStyleColor(ctx, ImGui.Col_ButtonActive, 0xCFC9B5FF)
    ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.funeral)
  end
  local ok = ImGui.Button(ctx, label, w or 0, h or 0)
  if inv then ImGui.PopStyleColor(ctx, 4) end
  ImGui.PopFont(ctx)
  return ok
end

local function dica(txt)
  if ImGui.IsItemHovered(ctx, ImGui.HoveredFlags_DelayNormal | ImGui.HoveredFlags_AllowWhenDisabled) then
    ImGui.SetTooltip(ctx, txt)
  end
end

local function barra_progresso(frac, altura)
  local x, y = ImGui.GetCursorScreenPos(ctx)
  local w = ImGui.GetContentRegionAvail(ctx)
  local dl = ImGui.GetWindowDrawList(ctx)
  ImGui.DrawList_AddRectFilled(dl, x, y, x + w, y + altura, C.painel3, altura / 2)
  frac = U.clamp(frac or 0, 0, 1)
  if frac > 0 then
    ImGui.DrawList_AddRectFilled(dl, x, y, x + math.max(altura, w * frac), y + altura, C.diag, altura / 2)
  end
  ImGui.Dummy(ctx, w, altura)
end

-- dados derivados -----------------------------------------------------------

-- Afinação, drop e anotações numa linha só, para as listas.
local function resumo_item(it)
  local som, nota = D.som(it), U.uma_linha(it.nota)
  return som .. (som ~= '' and nota ~= '' and '  ·  ' or '') .. nota
end

local function ordem_tocavel(i)
  local n, pos = 0, nil
  for j = 1, #M.lista do
    if M.tocavel(j) then
      n = n + 1
      if j == i then pos = n end
    end
  end
  return pos, n
end

local function descricao_saida(modo, pausa)
  if modo == 'segue' then return 'EMENDA' end
  if modo == 'loop' then return 'LOOP' end
  if modo == 'fim' then return 'ÚLTIMA' end
  return 'PARA NO FIM'
end

function UI.texto_setlist(sl)
  local cr = M.cronograma()
  local linhas = { sl.nome }
  if D.onde_e_quando(sl) ~= '' then linhas[2] = D.onde_e_quando(sl) end
  linhas[#linhas + 1] = ''
  local n = 0
  for i, e in ipairs(M.lista) do
    if M.tocavel(i) then
      n = n + 1
      local extra = {}
      if e.it.transicao == 'segue' and M.passo(i, 1) then extra[#extra + 1] = 'emenda' end
      if e.it.loop then extra[#extra + 1] = 'loop' end
      if D.som(e.it) ~= '' then extra[#extra + 1] = D.som(e.it) end
      if e.it.nota ~= '' then extra[#extra + 1] = U.uma_linha(e.it.nota) end
      linhas[#linhas + 1] = ('%d. %s  %s%s'):format(n, e.it.nome, U.tempo(e.r.dur),
        #extra > 0 and ('  (' .. table.concat(extra, ', ') .. ')') or '')
      if M.tem_pausa(i) and e.it.nota_pausa ~= '' then
        linhas[#linhas + 1] = ('   Pausa %s: %s'):format(U.tempo(M.pausa_de(e.it)), U.uma_linha(e.it.nota_pausa))
      end
    end
  end
  linhas[#linhas + 1] = ''
  linhas[#linhas + 1] = ('Total: %s (música %s + pausas %s)'):format(
    U.tempo(cr.total), U.tempo(cr.musica), U.tempo(cr.pausas))
  return table.concat(linhas, '\n')
end

local function exportar_pdf(sl, versao)
  local ok, destino, err = pcall(Folha.exportar, sl, versao)
  local certo = ok and destino
  pdf_msg = {
    texto = certo and 'PDF salvo na pasta do projeto: ' .. destino:match('[^/\\]+$') or 'Não deu para salvar o PDF: ' .. tostring(ok and err or destino),
    caminho = certo and destino, erro = not certo, ate = reaper.time_precise() + 15,
  }
end

local function itens_exportar(sl)
  if ImGui.MenuItem(ctx, 'PDF de palco (compacto)') then exportar_pdf(sl, 'palco') return true end
  if ImGui.MenuItem(ctx, 'PDF de produção (completo)') then exportar_pdf(sl, 'producao') return true end
end

-- barra do topo ----------------------------------------------------------------

local function menu_setlist(sl)
  if ImGui.BeginPopup(ctx, 'menu_setlist') then
    if ImGui.MenuItem(ctx, 'Novo setlist') then
      local novo = D.novo('Setlist ' .. (#D.dados.setlists + 1))
      renomeando = novo.nome
      definir_modo('montar')
    end
    if ImGui.MenuItem(ctx, 'Duplicar este setlist') then D.duplicar(sl) end
    if itens_exportar(sl) then definir_modo('montar') end   -- é lá que aparece onde o arquivo ficou
    if ImGui.MenuItem(ctx, 'Copiar como texto') then
      ImGui.SetClipboardText(ctx, UI.texto_setlist(sl))
    end
    ImGui.Separator(ctx)
    if ImGui.MenuItem(ctx, 'Excluir este setlist', nil, false, #D.dados.setlists > 1) then
      UI.pedir_exclusao = true
    end
    ImGui.EndPopup(ctx)
  end
  if UI.pedir_exclusao then
    ImGui.OpenPopup(ctx, 'Excluir setlist?')
    UI.pedir_exclusao = false
  end
  if ImGui.BeginPopupModal(ctx, 'Excluir setlist?', nil, ImGui.WindowFlags_AlwaysAutoResize) then
    ImGui.Text(ctx, ('Excluir "%s"? As regiões do projeto não são mexidas.'):format(sl.nome))
    ImGui.Spacing(ctx)
    if botao('EXCLUIR', 120, 0, true) then D.excluir(sl); ImGui.CloseCurrentPopup(ctx) end
    ImGui.SameLine(ctx)
    if botao('CANCELAR', 120, 0) then ImGui.CloseCurrentPopup(ctx) end
    ImGui.EndPopup(ctx)
  end
end

-- Registra a janela na lista de ações (na primeira vez) e abre.
local function abrir_pedaleira()
  local raiz = debug.getinfo(1, 'S').source:match('^@(.*[/\\])lib[/\\]')
  local id = raiz and reaper.AddRemoveReaScript(true, 0, raiz .. 'MI Pedalboard.lua', true) or 0
  if raiz then reaper.AddRemoveReaScript(false, 0, raiz .. 'MI Pedaleira.lua', true) end   -- nome antigo
  if id ~= 0 then reaper.Main_OnCommand(id, 0) end
end

local selo, selo_ctx
local function marca()
  if selo_ctx ~= ctx then selo, selo_ctx = T.selo(ImGui, ctx), ctx end   -- a tela pode ter sido recriada
  if selo then
    local h = ImGui.GetFrameHeight(ctx)
    ImGui.Image(ctx, selo, h * 1.6, h)   -- o selo é 192 × 120
    ImGui.SameLine(ctx, 0, 8)
  end
  ImGui.AlignTextToFramePadding(ctx)
  rotulo(selo and 'PLAYBACK' or 'MI PLAYBACK')
end

local function barra_topo(sl)
  marca()
  ImGui.SameLine(ctx, 0, 16)

  local travado = M.tocando and not M.fora_do_set
  ImGui.BeginDisabled(ctx, travado)
  ImGui.SetNextItemWidth(ctx, 240)
  if ImGui.BeginCombo(ctx, '##setlist', sl.nome) then
    for _, s in ipairs(D.dados.setlists) do
      if ImGui.Selectable(ctx, s.nome .. '##' .. s.id, s.id == sl.id) then D.ativar(s.id) end
    end
    ImGui.EndCombo(ctx)
  end
  ImGui.EndDisabled(ctx)
  if travado then dica('Não dá para trocar de setlist com o show tocando.') end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, '···##menu') then ImGui.OpenPopup(ctx, 'menu_setlist') end
  menu_setlist(sl)

  -- alternância de tela, à direita
  ImGui.PushFont(ctx, F.botao)
  local wp = ImGui.CalcTextSize(ctx, 'PEDALBOARD') + 28
  local w0 = ImGui.CalcTextSize(ctx, 'MIDI') + 28
  local w1 = ImGui.CalcTextSize(ctx, 'MONTAR') + 28
  local w2 = ImGui.CalcTextSize(ctx, 'SHOW') + 28
  ImGui.PopFont(ctx)
  local disp = ImGui.GetContentRegionAvail(ctx)
  ImGui.SameLine(ctx, ImGui.GetCursorPosX(ctx) + disp - wp - w0 - w1 - w2 - 36)
  if botao('PEDALBOARD', wp, 0) then abrir_pedaleira() end
  dica('Abre ou fecha a janela que marca as trocas de patch na linha do tempo.')
  ImGui.SameLine(ctx)
  if botao('MIDI', w0, 0, UI.mapear_midi) then
    UI.mapear_midi = not UI.mapear_midi
    MIDI.cancelar()
    if UI.mapear_midi then definir_modo('show') end
  end
  dica('Mapear o controlador MIDI nos botões do show (MIDI learn).')
  ImGui.SameLine(ctx, 0, 20)
  if botao('MONTAR', w1, 0, UI.modo == 'montar') then definir_modo('montar'); UI.mapear_midi = false; MIDI.cancelar() end
  ImGui.SameLine(ctx)
  if botao('SHOW', w2, 0, UI.modo == 'show') then definir_modo('show') end
end

-- tela SHOW ------------------------------------------------------------------------

local function painel_agora()
  local i = M.idx_atual()
  -- o painel cresce com a anotação enquanto a janela tiver altura; depois disso, rola por dentro
  local nota = i and M.lista[i].it.nota:gsub('%s+$', '') or ''
  local altura = 214
  -- esperando o play, vale também o que foi anotado na pausa de antes (falas, afinação)
  local antes = i and not M.tocando and not M.pausado and not M.fim_do_set and not M.vai_continuar() and M.passo(i, -1)
  if antes and M.tem_pausa(antes) and M.lista[antes].it.nota_pausa ~= '' then
    nota = 'PAUSA: ' .. M.lista[antes].it.nota_pausa:gsub('%s+$', '') .. (nota ~= '' and '\n\n' .. nota or '')
  end
  if nota ~= '' then
    local larg, disp = ImGui.GetContentRegionAvail(ctx)
    local _, h = ImGui.CalcTextSize(ctx, nota, nil, nil, false, larg - 34)
    altura = altura + U.clamp(h - 12, 0, U.clamp(disp - 600, 26, 160))
  end
  if not ImGui.BeginChild(ctx, 'agora', 0, altura, ImGui.ChildFlags_Border) then return end
  if not i then
    ImGui.Spacing(ctx)
    texto('Nenhuma música no setlist.', F.medio)
    ImGui.TextColored(ctx, C.cinza_c, 'Vá em MONTAR e adicione as regiões do projeto.')
    ImGui.EndChild(ctx)
    return
  end

  local e = M.lista[i]
  local r = e.r
  local tocando = M.tocando and not M.fora_do_set
  local status
  if M.fim_do_set then status = 'FIM DO SET'
  elseif M.tocando and M.fora_do_set then status = 'TOCANDO FORA DO SETLIST'
  elseif tocando then status = 'TOCANDO'
  elseif M.pausado then status = 'PAUSADO'
  elseif M.vai_continuar() then status = 'PARADA NO MEIO'
  else status = 'PRONTA PARA O PLAY' end
  local ordem, total = ordem_tocavel(i)

  rotulo(('%s  ·  %s DE %d'):format(status, ordem or '-', total), (tocando or M.pausado) and C.diag or C.cinza_c)
  ImGui.SameLine(ctx, 0, 14)
  local modo = M.modo_saida()
  if M.loop then chip('LOOP', true) else chip(descricao_saida(modo), modo == 'segue') end

  texto(e.it.nome, F.titulo)

  -- tempo dentro da música
  local pos = (tocando or M.pausado) and M.pos or reaper.GetCursorPosition()
  local decorrido = 0
  if pos >= r.ini and pos <= r.fim then decorrido = pos - r.ini end
  if M.fim_do_set then decorrido = r.dur end
  local resta = r.dur - decorrido
  barra_progresso(decorrido / math.max(r.dur, 0.001), 8)
  ImGui.Dummy(ctx, 0, 2)
  texto(U.tempo(decorrido), F.numero)
  texto_direita('-' .. U.tempo(resta), F.numero, resta <= 15 and tocando and C.diag or C.cinza_c)

  local num, den, bpm = reaper.TimeMap_GetTimeSigAtTime(0, math.max(pos, r.ini))
  ImGui.TextColored(ctx, C.cinza_c, ('%d BPM  ·  %d/%d  ·  duração %s'):format(
    math.floor(bpm + 0.5), num, den, U.tempo(r.dur)))
  local som = D.som(e.it)
  if som ~= '' then
    ImGui.SameLine(ctx, 0, 14)
    ImGui.TextColored(ctx, C.diag, som)
  end
  if nota ~= '' then
    ImGui.PushTextWrapPos(ctx, 0)
    ImGui.TextColored(ctx, C.diag, nota)
    ImGui.PopTextWrapPos(ctx)
  end
  ImGui.EndChild(ctx)
end

local function painel_seguir()
  local nx = M.idx_proxima()
  local i = M.idx_atual()
  if not ImGui.BeginChild(ctx, 'seguir', 0, 74, ImGui.ChildFlags_Border) then return end
  rotulo(M.proxima_uid and 'A SEGUIR  ·  ESCOLHIDA NA MÃO' or 'A SEGUIR')
  if nx then
    local e = M.lista[nx]
    texto(e.it.nome, F.medio)
    ImGui.SameLine(ctx, 0, 12)
    local modo = M.modo_saida()
    local desc
    if modo == 'segue' then
      desc = M.armado_uid == e.it.uid and 'entra emendada  ·  emenda armada' or 'entra emendada, sem parar'
    elseif modo == 'loop' then
      desc = 'depois que você soltar o loop'
    else
      desc = ('depois de parar  ·  pausa prevista %s'):format(U.tempo(M.pausa_de(M.lista[i].it)))
    end
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.TextColored(ctx, C.cinza_c, desc)
    local som = D.som(e.it)
    if som ~= '' then
      ImGui.SameLine(ctx, 0, 14)
      ImGui.TextColored(ctx, C.diag, som)
    end
    texto_direita(U.tempo(e.r.dur), F.medio, C.cinza_c)
  else
    texto(M.fim_do_set and 'Acabou. Bom show!' or '—  é a última', F.medio, C.cinza_c)
  end
  ImGui.EndChild(ctx)
end

-- Um botão do transporte com MIDI learn: no modo MAPEAR MIDI, clicar arma o aprender;
-- botão direito (em qualquer modo) mostra/aprende/esquece o MIDI; embaixo, o que está mapeado.
local function botao_transporte(id, rotulo_txt, w, h, opts)
  local mapeando = UI.mapear_midi
  local aprendendo = MIDI.aprendendo == id
  ImGui.BeginGroup(ctx)
  ImGui.BeginDisabled(ctx, (not mapeando) and opts.desabilitado or false)
  local label = aprendendo and 'APERTE NO CONTROLE…' or rotulo_txt
  local fonte = aprendendo and F.botao or opts.fonte
  local clicou = botao(label .. '###' .. id, w, h, (not mapeando) and opts.inv, fonte)
  ImGui.EndDisabled(ctx)
  local x1, y1 = ImGui.GetItemRectMin(ctx)
  local x2, y2 = ImGui.GetItemRectMax(ctx)
  if mapeando then
    local dl = ImGui.GetWindowDrawList(ctx)
    ImGui.DrawList_AddRect(dl, x1, y1, x2, y2, aprendendo and C.diag or C.cinza_e, 6, 0, aprendendo and 3 or 1)
  end
  if clicou then
    if mapeando then
      if aprendendo then MIDI.cancelar() else MIDI.aprender(id) end
    else
      opts.acao()
    end
  end
  if mapeando then
    dica(aprendendo and 'Aperte o botão/pad/pedal no controlador. Clique de novo para cancelar.'
      or 'Clique e depois aperte o controle no controlador.')
  else
    dica(opts.dica)
  end
  if ImGui.BeginPopupContextItem(ctx, 'midi_' .. id) then
    rotulo('MIDI  ·  ' .. opts.nome)
    local m = MIDI.mapa[id]
    ImGui.TextColored(ctx, m and C.diag or C.cinza_e, m and MIDI.descrever(m, true) or 'nada mapeado')
    ImGui.Separator(ctx)
    if ImGui.MenuItem(ctx, 'Aprender MIDI') then MIDI.aprender(id) end
    if ImGui.MenuItem(ctx, 'Esquecer MIDI', nil, false, m ~= nil) then MIDI.esquecer(id) end
    ImGui.EndPopup(ctx)
  end
  -- o mapeamento, pequeno, embaixo do botão
  local curto = MIDI.curto(id)
  ImGui.PushFont(ctx, F.rotulo)
  local txt = curto and ('MIDI  ' .. curto) or (mapeando and 'SEM MIDI' or '')
  local tw = ImGui.CalcTextSize(ctx, txt)
  ImGui.SetCursorPosX(ctx, ImGui.GetCursorPosX(ctx) + math.max(0, (w - tw) / 2))
  ImGui.TextColored(ctx, C.cinza_e, txt)
  ImGui.PopFont(ctx)
  ImGui.EndGroup(ctx)
end

local function transporte()
  local disp = ImGui.GetContentRegionAvail(ctx)
  local esp = 8
  local u = (disp - esp * 5) / 7       -- PLAY/PAUSE ocupa duas partes
  local h = 54
  local tocando = M.tocando and not M.fora_do_set
  local tem_atual = M.idx_atual() ~= nil

  botao_transporte('anterior', '<  ANTERIOR', u, h, {
    nome = 'ANTERIOR', acao = M.anterior,
    dica = tocando and 'Muda a próxima música para a anterior (o show não para).  [seta para a esquerda]'
      or 'Volta uma música e deixa no começo dela.  [seta para a esquerda]',
  })
  ImGui.SameLine(ctx, 0, esp)

  botao_transporte('comeco', 'DO COMEÇO', u, h, {
    nome = 'DO COMEÇO', acao = M.do_comeco, desabilitado = not tem_atual,
    dica = 'Toca a música atual de novo, do começo.  [Home]',
  })
  ImGui.SameLine(ctx, 0, esp)

  -- PLAY / PAUSE: parado = toca (de onde parou ou do início); tocando = pausa; pausado = continua
  local rot, dica_pp
  if M.tocando then
    rot, dica_pp = 'PAUSAR', 'Pausa. Aperte de novo para continuar de onde parou.  [espaço]'
  elseif M.pausado then
    rot, dica_pp = 'CONTINUAR', 'Continua de onde pausou.  [espaço]'
  elseif M.vai_continuar() then
    rot, dica_pp = 'CONTINUAR', 'Continua de onde a música parou. Para recomeçar, DO COMEÇO.  [espaço]'
  else
    rot, dica_pp = 'PLAY', 'Toca a música atual.  [espaço]'
  end
  local pronto = not M.tocando and not M.fim_do_set and tem_atual
  botao_transporte('pausa', rot, 2 * u + esp, h, {
    nome = 'PLAY / PAUSE', acao = M.pausar_continuar, inv = pronto or M.pausado, fonte = F.numero,
    desabilitado = not M.tocando and not M.pausado and (M.fim_do_set or not tem_atual),
    dica = dica_pp,
  })
  ImGui.SameLine(ctx, 0, esp)

  botao_transporte('parar', 'PARAR', u, h, {
    nome = 'PARAR', acao = M.parar, desabilitado = not M.tocando and not M.pausado,
    dica = 'Para na hora. O PLAY continua dali.  [esc]',
  })
  ImGui.SameLine(ctx, 0, esp)

  botao_transporte('loop', 'LOOP', u, h, {
    nome = 'LOOP', acao = M.alternar_loop, inv = M.loop,
    dica = 'Repete a música atual até você soltar.  [L]',
  })
  ImGui.SameLine(ctx, 0, esp)

  botao_transporte('proxima', 'PRÓXIMA  >', u, h, {
    nome = 'PRÓXIMA', acao = M.proxima,
    dica = tocando and 'Muda qual música vem depois (o show não para).  [seta para a direita]'
      or 'Avança uma música e deixa no começo dela.  [seta para a direita]',
  })
end

local function painel_mapear_midi()
  if not UI.mapear_midi then return end
  if not ImGui.BeginChild(ctx, 'mapear', 0, 0, ImGui.ChildFlags_Border | ImGui.ChildFlags_AutoResizeY) then return end
  rotulo('MAPEAR MIDI', C.diag)
  ImGui.SameLine(ctx)
  ImGui.TextColored(ctx, C.cinza_c, 'Clique num botão e aperte o controle no controlador. Botão direito esquece.')
  if not MIDI.disponivel then
    ImGui.TextColored(ctx, C.perigo, 'Este REAPER não tem MIDI_GetRecentInputEvent: atualize o REAPER.')
  end
  ImGui.TextColored(ctx, C.cinza_e, 'Último recebido: ' .. (MIDI.ultimo or 'nada ainda'))
  ImGui.TextColored(ctx, C.cinza_e,
    'Não chegou nada? Ligue a entrada do controlador em Preferences > MIDI Devices (Enable input).')
  ImGui.SameLine(ctx)
  local w = 100
  ImGui.SetCursorPosX(ctx, ImGui.GetCursorPosX(ctx) + math.max(0, ImGui.GetContentRegionAvail(ctx) - w))
  if botao('PRONTO', w, 0, true) then UI.mapear_midi = false; MIDI.cancelar() end
  ImGui.EndChild(ctx)
end

local function lista_show(altura)
  local i_atual = M.idx_atual()
  local nx = M.idx_proxima()
  if not ImGui.BeginChild(ctx, 'lista_show', 0, altura, ImGui.ChildFlags_None) then return end
  local flags = ImGui.TableFlags_RowBg | ImGui.TableFlags_BordersInnerH | ImGui.TableFlags_SizingFixedFit
  if ImGui.BeginTable(ctx, 'tab_show', 4, flags) then
    ImGui.TableSetupColumn(ctx, '#', ImGui.TableColumnFlags_WidthFixed, 30)
    ImGui.TableSetupColumn(ctx, 'Música', ImGui.TableColumnFlags_WidthStretch)
    ImGui.TableSetupColumn(ctx, 'Saída', ImGui.TableColumnFlags_WidthFixed, 110)
    ImGui.TableSetupColumn(ctx, 'Dur', ImGui.TableColumnFlags_WidthFixed, 54)
    local n = 0
    for i, e in ipairs(M.lista) do
      local tocavel = M.tocavel(i)
      if tocavel then n = n + 1 end
      local atual = i == i_atual
      local tocada = M.tocadas[e.it.uid] and not atual
      ImGui.TableNextRow(ctx, ImGui.TableRowFlags_None, 32)
      local cor = C.diag
      if atual then
        ImGui.TableSetBgColor(ctx, ImGui.TableBgTarget_RowBg0, C.diag)
        cor = C.funeral
      elseif not tocavel then
        cor = C.cinza_e
      elseif tocada then
        cor = C.cinza_e
      end
      ImGui.PushStyleColor(ctx, ImGui.Col_Text, cor)

      ImGui.TableNextColumn(ctx)
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.Text(ctx, tocavel and tostring(n) or '–')

      ImGui.TableNextColumn(ctx)
      ImGui.AlignTextToFramePadding(ctx)
      local nome = e.it.nome or '?'
      if not e.r then nome = nome .. '  (região não encontrada)' end
      if e.it.pular then nome = nome .. '  (pula)' end
      if ImGui.Selectable(ctx, nome .. '##s' .. e.it.uid, false,
          ImGui.SelectableFlags_SpanAllColumns | ImGui.SelectableFlags_AllowOverlap, 0, 24) then
        M.selecionar(i)
      end
      if atual and (UI.rolar_para_atual or ultimo_atual ~= e.it.uid) then
        ImGui.SetScrollHereY(ctx, 0.3)
        UI.rolar_para_atual = false
        ultimo_atual = e.it.uid
      end
      local resumo = resumo_item(e.it)
      if resumo ~= '' then
        ImGui.SameLine(ctx)
        ImGui.TextColored(ctx, atual and C.funeral or C.cinza_e, '· ' .. resumo)
      end

      ImGui.TableNextColumn(ctx)
      ImGui.AlignTextToFramePadding(ctx)
      if i == nx and not atual then
        ImGui.PushFont(ctx, F.rotulo)
        ImGui.Text(ctx, M.proxima_uid and 'A SEGUIR (MÃO)' or 'A SEGUIR')
        ImGui.PopFont(ctx)
      elseif tocavel and M.passo(i, 1) then
        ImGui.PushFont(ctx, F.rotulo)
        local txt = e.it.transicao == 'segue' and 'EMENDA' or ''
        if e.it.loop then txt = (txt ~= '' and txt .. ' · ' or '') .. 'LOOP' end
        ImGui.Text(ctx, txt)
        ImGui.PopFont(ctx)
      end

      ImGui.TableNextColumn(ctx)
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.Text(ctx, e.r and U.tempo(e.r.dur) or '--:--')
      ImGui.PopStyleColor(ctx)

      if M.tem_pausa(i) and e.it.nota_pausa ~= '' then   -- pausa sem anotação não ocupa linha no show
        ImGui.TableNextRow(ctx)
        ImGui.TableNextColumn(ctx)
        ImGui.TableNextColumn(ctx)
        ImGui.TextColored(ctx, C.cinza_c, 'Pausa  · ' .. U.uma_linha(e.it.nota_pausa))
        dica(e.it.nota_pausa)
        ImGui.TableNextColumn(ctx)
        ImGui.TableNextColumn(ctx)
        ImGui.TextColored(ctx, C.cinza_c, U.tempo(M.pausa_de(e.it)))
      end
    end
    ImGui.EndTable(ctx)
  end
  ImGui.EndChild(ctx)
end

local function bloco_numero(rot, valor, cor)
  ImGui.BeginGroup(ctx)
  rotulo(rot)
  texto(valor, F.medio, cor)
  ImGui.EndGroup(ctx)
end

local function rodape_show()
  local cr = M.cronograma()
  local resta = M.restante()
  bloco_numero('SET', U.tempo(cr.total))
  ImGui.SameLine(ctx, 0, 28)
  bloco_numero('RESTA', U.tempo(resta))
  ImGui.SameLine(ctx, 0, 28)
  bloco_numero('TERMINA ÀS', U.relogio(resta))
  if M.inicio_show then
    ImGui.SameLine(ctx, 0, 28)
    bloco_numero('NO PALCO', U.tempo(os.time() - M.inicio_show))
  end
  local alvo = (M.sl.alvo_min or 0) * 60
  if alvo > 0 then
    local previsto = M.inicio_show and (os.time() - M.inicio_show + resta) or cr.total
    local dif = previsto - alvo
    ImGui.SameLine(ctx, 0, 28)
    bloco_numero('ALVO ' .. U.tempo(alvo), (dif >= 0 and 'passa ' or 'sobra ') .. U.tempo(math.abs(dif)),
      dif > 60 and C.perigo or nil)
  end

  -- recomeçar, à direita
  ImGui.SameLine(ctx)
  local w = 130
  local disp = ImGui.GetContentRegionAvail(ctx)
  ImGui.SameLine(ctx, ImGui.GetCursorPosX(ctx) + disp - w)
  ImGui.BeginGroup(ctx)
  ImGui.Dummy(ctx, 0, 4)
  ImGui.BeginDisabled(ctx, M.tocando)
  if botao('RECOMEÇAR SET', w, 0) then ImGui.OpenPopup(ctx, 'Recomeçar o set?') end
  ImGui.EndDisabled(ctx)
  ImGui.EndGroup(ctx)
  if ImGui.BeginPopupModal(ctx, 'Recomeçar o set?', nil, ImGui.WindowFlags_AlwaysAutoResize) then
    ImGui.Text(ctx, 'Volta para a primeira música e zera o tempo de palco.')
    ImGui.Spacing(ctx)
    if botao('RECOMEÇAR', 130, 0, true) then M.recomecar_show(); UI.rolar_para_atual = true; ImGui.CloseCurrentPopup(ctx) end
    ImGui.SameLine(ctx)
    if botao('CANCELAR', 130, 0) then ImGui.CloseCurrentPopup(ctx) end
    ImGui.EndPopup(ctx)
  end
end

local function avisos(lista_checagem, compacto)
  for k, a in ipairs(M.avisos) do
    ImGui.TextColored(ctx, C.perigo, a.hora .. '  ' .. a.texto)
    ImGui.SameLine(ctx)
    if ImGui.SmallButton(ctx, 'ok##av' .. k) then table.remove(M.avisos, k) break end
  end
  for k, a in ipairs(lista_checagem) do
    if compacto and k > 2 then
      ImGui.TextColored(ctx, C.perigo, ('+ %d avisos na checagem (veja em MONTAR)'):format(#lista_checagem - 2))
      break
    end
    ImGui.PushTextWrapPos(ctx, ImGui.GetContentRegionAvail(ctx) - 80 + ImGui.GetCursorPosX(ctx))
    ImGui.TextColored(ctx, C.perigo, a.texto)
    ImGui.PopTextWrapPos(ctx)
    if a.acao then
      ImGui.SameLine(ctx)
      if ImGui.SmallButton(ctx, a.rotulo .. '##ck' .. k) then a.acao() end
    end
  end
end

local function tela_show()
  painel_agora()
  painel_seguir()
  painel_mapear_midi()
  transporte()
  ImGui.Spacing(ctx)

  local n_av = #M.avisos + math.min(#UI.checagem, 3)
  local rodape = 70 + n_av * 24 + 22
  local _, disp_h = ImGui.GetContentRegionAvail(ctx)
  lista_show(math.max(80, disp_h - rodape))
  ImGui.Separator(ctx)
  avisos(UI.checagem, true)
  rodape_show()
  ImGui.PushFont(ctx, F.rotulo)
  ImGui.TextColored(ctx, C.cinza_e, 'ESPAÇO play / pause  ·  HOME do começo  ·  ESC parar  ·  SETAS anterior / próxima  ·  L loop  ·  botão direito num botão: MIDI  ·  clique numa música: tocando, vira a próxima; parado, vira a atual')
  ImGui.PopFont(ctx)
end

-- tela MONTAR ----------------------------------------------------------------------

local function mover(sl, de, para)
  if de == para or not sl.itens[de] then return end
  local it = table.remove(sl.itens, de)
  if para > #sl.itens + 1 then para = #sl.itens + 1 end
  table.insert(sl.itens, para, it)
  D.marcar()
end

local function inserir_regiao(sl, r, pos)
  local it = D.item_da_regiao(r)
  table.insert(sl.itens, pos or (#sl.itens + 1), it)
  D.marcar()
end

local function regiao_por_payload(p)
  for _, r in ipairs(Rg.lista) do
    if (r.guid or tostring(r.idx)) == p then return r end
  end
end

local function alvo_soltar(sl, pos)
  if ImGui.BeginDragDropTarget(ctx) then
    local ok, p = ImGui.AcceptDragDropPayload(ctx, 'MIPM_ITEM')
    if ok then
      local de = tonumber(p)
      local para = pos
      if de and para and de < para then para = para - 1 end
      if de then mover(sl, de, para or (#sl.itens + 1)) end
    end
    local ok2, p2 = ImGui.AcceptDragDropPayload(ctx, 'MIPM_REG')
    if ok2 then
      local r = regiao_por_payload(p2)
      if r then inserir_regiao(sl, r, pos) end
    end
    ImGui.EndDragDropTarget(ctx)
  end
end

local function coluna_regioes(sl, altura)
  if not ImGui.BeginChild(ctx, 'regioes', 290, altura, ImGui.ChildFlags_Border) then return end
  rotulo(('REGIÕES DO PROJETO  ·  %d'):format(#Rg.lista))
  local no_set = {}
  for _, e in ipairs(M.lista) do if e.r then no_set[e.r] = true end end
  if botao('ADICIONAR AS QUE FALTAM', -1, 0) then
    for _, r in ipairs(Rg.lista) do
      if not no_set[r] then inserir_regiao(sl, r) end
    end
  end
  dica('Adiciona no fim do setlist, na ordem da timeline, as regiões que ainda não estão nele.')
  ImGui.Spacing(ctx)
  if ImGui.BeginChild(ctx, 'regioes_lista', 0, 0) then
    for _, r in ipairs(Rg.lista) do
      local cor = no_set[r] and C.cinza_e or C.diag
      ImGui.PushStyleColor(ctx, ImGui.Col_Text, cor)
      if ImGui.Selectable(ctx, r.nome .. '##r' .. (r.guid or r.idx), false, ImGui.SelectableFlags_AllowDoubleClick) then
        if ImGui.IsMouseDoubleClicked(ctx, 0) then inserir_regiao(sl, r) end
      end
      ImGui.PopStyleColor(ctx)
      if ImGui.BeginDragDropSource(ctx) then
        ImGui.SetDragDropPayload(ctx, 'MIPM_REG', r.guid or tostring(r.idx))
        ImGui.Text(ctx, r.nome)
        ImGui.EndDragDropSource(ctx)
      end
      dica('Duplo clique adiciona no fim. Ou arraste para a posição no setlist.')
      texto_direita(U.tempo(r.dur), nil, C.cinza_e, 4)
    end
    ImGui.EndChild(ctx)
  end
  ImGui.EndChild(ctx)
end

local function config_setlist(sl)
  ImGui.AlignTextToFramePadding(ctx)
  rotulo('NOME')
  ImGui.SameLine(ctx)
  ImGui.SetNextItemWidth(ctx, 240)
  local mudou, nome = ImGui.InputText(ctx, '##nome_sl', renomeando or sl.nome)
  if mudou then renomeando = nome end
  if ImGui.IsItemDeactivatedAfterEdit(ctx) or (renomeando and not ImGui.IsItemActive(ctx)) then
    if renomeando and renomeando ~= '' and renomeando ~= sl.nome then sl.nome = renomeando; D.marcar() end
    renomeando = nil
  end

  ImGui.SameLine(ctx, 0, 20)
  rotulo('ALVO')
  ImGui.SameLine(ctx)
  ImGui.SetNextItemWidth(ctx, 90)
  local m1, alvo = ImGui.DragInt(ctx, '##alvo', sl.alvo_min, 0.2, 0, 300, sl.alvo_min > 0 and '%d min' or 'sem alvo')
  if m1 then sl.alvo_min = alvo; D.marcar() end
  dica('Duração que o set precisa ter. Arraste ou dê duplo clique para digitar.')

  ImGui.SameLine(ctx, 0, 20)
  rotulo('PAUSA PADRÃO')
  ImGui.SameLine(ctx)
  ImGui.SetNextItemWidth(ctx, 80)
  local m2, pausa = ImGui.DragInt(ctx, '##pausa', sl.pausa_padrao, 0.2, 0, 600, '%d s')
  if m2 then sl.pausa_padrao = pausa; D.marcar() end
  dica('Tempo estimado entre músicas que param (fala, afinação). Entra na conta da duração do set.')

  ImGui.AlignTextToFramePadding(ctx)
  rotulo('LOCAL')
  ImGui.SameLine(ctx)
  ImGui.SetNextItemWidth(ctx, math.min(420, ImGui.GetContentRegionAvail(ctx) - 180))
  local ml, onde = ImGui.InputTextWithHint(ctx, '##onde' .. sl.id, 'onde é o show', sl.onde)
  if ml then sl.onde = onde; D.marcar() end
  dica('Local do show. Aparece no topo dos PDFs.')
  ImGui.SameLine(ctx, 0, 20)
  rotulo('DATA')
  ImGui.SameLine(ctx)
  ImGui.SetNextItemWidth(ctx, 110)
  local md, data = ImGui.InputTextWithHint(ctx, '##data' .. sl.id, 'dd/mm/aaaa', sl.data)
  if md then sl.data = data; D.marcar() end
  dica('Data do show. Aparece no topo dos PDFs.')
end

-- A pausa depois da música i, numa linha própria: clicar abre as anotações dela.
local function linha_pausa(sl, i, inicio)
  local e = M.lista[i]
  local it = e.it
  ImGui.TableNextRow(ctx, ImGui.TableRowFlags_None, 26)
  ImGui.TableNextColumn(ctx)
  ImGui.TableNextColumn(ctx)
  if it.nota_pausa ~= '' then
    local x, y = ImGui.GetCursorScreenPos(ctx)
    ImGui.DrawList_AddRectFilled(ImGui.GetWindowDrawList(ctx), x - 6, y, x - 3, y + 18, C.cinza_c)
  end
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.cinza_c)
  if ImGui.Selectable(ctx, 'Pausa##pausa_sel', it.uid == anotando and anotando_pausa, ImGui.SelectableFlags_AllowOverlap) then
    anotando, anotando_pausa = it.uid, true
  end
  dica(it.nota_pausa ~= '' and it.nota_pausa or 'Clique para anotar o que acontece nesta pausa (falas, afinação).')
  alvo_soltar(sl, i + 1)
  if it.nota_pausa ~= '' then
    ImGui.SameLine(ctx)
    ImGui.TextColored(ctx, C.cinza_e, '· ' .. U.uma_linha(it.nota_pausa))
  end
  ImGui.TableNextColumn(ctx)
  ImGui.Text(ctx, U.tempo(M.pausa_de(it)))
  ImGui.TableNextColumn(ctx)
  ImGui.TextColored(ctx, C.cinza_e, inicio and U.tempo(inicio + e.r.dur) or '')
  ImGui.PopStyleColor(ctx)
end

local function tabela_setlist(sl, altura)
  local cr = M.cronograma()
  local flags = ImGui.TableFlags_RowBg | ImGui.TableFlags_BordersInnerH | ImGui.TableFlags_ScrollY
    | ImGui.TableFlags_SizingFixedFit
  if not ImGui.BeginTable(ctx, 'tab_setlist', 9, flags, 0, altura) then return end
  ImGui.TableSetupScrollFreeze(ctx, 0, 1)
  ImGui.TableSetupColumn(ctx, '#', ImGui.TableColumnFlags_WidthFixed, 26)
  ImGui.TableSetupColumn(ctx, 'MÚSICA', ImGui.TableColumnFlags_WidthStretch)
  ImGui.TableSetupColumn(ctx, 'DURAÇÃO', ImGui.TableColumnFlags_WidthFixed, 62)
  ImGui.TableSetupColumn(ctx, 'ENTRA EM', ImGui.TableColumnFlags_WidthFixed, 66)
  ImGui.TableSetupColumn(ctx, 'NO FIM', ImGui.TableColumnFlags_WidthFixed, 104)
  ImGui.TableSetupColumn(ctx, 'PAUSA', ImGui.TableColumnFlags_WidthFixed, 66)
  ImGui.TableSetupColumn(ctx, 'LOOP', ImGui.TableColumnFlags_WidthFixed, 40)
  ImGui.TableSetupColumn(ctx, 'PULAR', ImGui.TableColumnFlags_WidthFixed, 44)
  ImGui.TableSetupColumn(ctx, '', ImGui.TableColumnFlags_WidthFixed, 24)
  ImGui.PushFont(ctx, F.rotulo)
  ImGui.TableHeadersRow(ctx)
  ImGui.PopFont(ctx)

  local remover, n = nil, 0
  local travada = M.emenda_travada()
  local DICA_TRAVA = 'A emenda já foi pedida ao REAPER e só sai parando o transporte.'
  for i, e in ipairs(M.lista) do
    local it = e.it
    local tocavel = M.tocavel(i)
    local trava = travada and (it.uid == M.atual_uid or it.uid == M.armado_uid)
    if tocavel then n = n + 1 end
    ImGui.PushID(ctx, it.uid)
    ImGui.TableNextRow(ctx, ImGui.TableRowFlags_None, 30)
    if it.uid == M.atual_uid then
      ImGui.TableSetBgColor(ctx, ImGui.TableBgTarget_RowBg0, C.diag_10)
    end

    ImGui.TableNextColumn(ctx)
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.TextColored(ctx, C.cinza_c, tocavel and tostring(n) or '–')

    ImGui.TableNextColumn(ctx)
    ImGui.AlignTextToFramePadding(ctx)
    local cor = (not e.r) and C.perigo or (it.pular and C.cinza_e or C.diag)
    ImGui.PushStyleColor(ctx, ImGui.Col_Text, cor)
    local nome = it.nome or '?'
    if not e.r then nome = nome .. '  (região não encontrada)' end
    local resumo = resumo_item(it)
    if resumo ~= '' then      -- barrinha: tem anotação, afinação ou drop (na janela estreita o texto não aparece)
      local x, y = ImGui.GetCursorScreenPos(ctx)
      ImGui.DrawList_AddRectFilled(ImGui.GetWindowDrawList(ctx), x - 6, y, x - 3, y + 18, C.diag)
    end
    if ImGui.Selectable(ctx, nome .. '##sel', it.uid == anotando and not anotando_pausa,
        ImGui.SelectableFlags_AllowOverlap, 0, 22) then
      anotando, anotando_pausa = it.uid, false
    end
    ImGui.PopStyleColor(ctx)
    dica(nome .. (D.som(it) ~= '' and '\n' .. D.som(it) or '') .. (it.nota ~= '' and '\n\n' .. it.nota or ''))
    if ImGui.BeginDragDropSource(ctx) then
      ImGui.SetDragDropPayload(ctx, 'MIPM_ITEM', tostring(i))
      ImGui.Text(ctx, it.nome or '?')
      ImGui.EndDragDropSource(ctx)
    end
    alvo_soltar(sl, i)
    if ImGui.BeginPopupContextItem(ctx, 'ctx_item') then
      if ImGui.MenuItem(ctx, 'Ir para a região', nil, false, e.r ~= nil and not M.tocando) then
        reaper.SetEditCurPos(e.r.ini, true, false)
      end
      if ImGui.MenuItem(ctx, 'Tornar a música atual', nil, false, tocavel and not M.tocando) then
        M.selecionar(i)
      end
      ImGui.Separator(ctx)
      if ImGui.MenuItem(ctx, 'Subir', nil, false, i > 1) then mover(sl, i, i - 1) end
      if ImGui.MenuItem(ctx, 'Descer', nil, false, i < #sl.itens) then mover(sl, i, i + 1) end
      if ImGui.MenuItem(ctx, 'Repetir no setlist') then
        if e.r then inserir_regiao(sl, e.r, i + 1) end
      end
      ImGui.Separator(ctx)
      if ImGui.MenuItem(ctx, 'Anotações') then anotando, anotando_pausa, focar_nota = it.uid, false, true end
      ImGui.Separator(ctx)
      if ImGui.MenuItem(ctx, 'Remover do setlist', nil, false, not trava) then remover = i end
      ImGui.EndPopup(ctx)
    end
    if resumo ~= '' then
      ImGui.SameLine(ctx)
      ImGui.TextColored(ctx, C.cinza_e, '· ' .. resumo)
    end

    ImGui.TableNextColumn(ctx)
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.Text(ctx, e.r and U.tempo(e.r.dur) or '--:--')

    ImGui.TableNextColumn(ctx)
    ImGui.AlignTextToFramePadding(ctx)
    ImGui.TextColored(ctx, C.cinza_c, cr.inicio[i] and U.tempo(cr.inicio[i]) or '')

    ImGui.TableNextColumn(ctx)
    local ultima = tocavel and not M.passo(i, 1)
    if ultima then
      ImGui.AlignTextToFramePadding(ctx)
      ImGui.TextColored(ctx, C.cinza_e, 'fim do set')
    else
      ImGui.SetNextItemWidth(ctx, -1)
      local atual = it.transicao == 'segue' and 1 or 0
      ImGui.BeginDisabled(ctx, trava and it.uid == M.atual_uid)
      local mt, novo = ImGui.Combo(ctx, '##tr', atual, 'Para\0Emenda\0')
      ImGui.EndDisabled(ctx)
      if mt then it.transicao = novo == 1 and 'segue' or 'para'; D.marcar() end
      if trava and it.uid == M.atual_uid then
        if ImGui.IsItemHovered(ctx, ImGui.HoveredFlags_AllowWhenDisabled) then ImGui.SetTooltip(ctx, DICA_TRAVA) end
      else
        dica('Para: o REAPER para no fim e espera o GO.\nEmenda: entra direto no começo da próxima, sem silêncio.')
      end
    end

    ImGui.TableNextColumn(ctx)
    if it.transicao == 'para' and not ultima then
      ImGui.SetNextItemWidth(ctx, -1)
      local valor = it.pausa or sl.pausa_padrao
      if not it.pausa then ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.cinza_e) end
      local mp, p = ImGui.DragInt(ctx, '##pausa', valor, 0.2, 0, 600, '%d s')
      if not it.pausa then ImGui.PopStyleColor(ctx) end
      if mp then it.pausa = p; D.marcar() end
      dica('Pausa prevista depois desta música (cinza = pausa padrão). Clique com o direito para voltar ao padrão.')
      if ImGui.IsItemClicked(ctx, 1) then it.pausa = nil; D.marcar() end
    end

    ImGui.TableNextColumn(ctx)
    local ml, lv = ImGui.Checkbox(ctx, '##loop', it.loop)
    if ml then
      it.loop = lv; D.marcar()
      if it.uid == M.atual_uid then M.loop = lv; M.garantir_transporte() end
    end
    dica('Começa em loop: repete a região até você soltar (botão LOOP ou tecla L).')

    ImGui.TableNextColumn(ctx)
    ImGui.BeginDisabled(ctx, trava)
    local mpu, pv = ImGui.Checkbox(ctx, '##pular', it.pular)
    ImGui.EndDisabled(ctx)
    if mpu then it.pular = pv; D.marcar() end
    dica(trava and DICA_TRAVA or 'Fica no setlist mas não toca e não conta na duração.')

    ImGui.TableNextColumn(ctx)
    ImGui.BeginDisabled(ctx, trava)
    if ImGui.SmallButton(ctx, 'x') then remover = i end
    ImGui.EndDisabled(ctx)
    dica(trava and DICA_TRAVA or 'Remover do setlist')
    if M.tem_pausa(i) then linha_pausa(sl, i, cr.inicio[i]) end

    ImGui.PopID(ctx)
  end

  -- linha final para soltar no fim
  ImGui.TableNextRow(ctx, ImGui.TableRowFlags_None, 34)
  ImGui.TableNextColumn(ctx)
  ImGui.TableNextColumn(ctx)
  ImGui.AlignTextToFramePadding(ctx)
  ImGui.PushStyleColor(ctx, ImGui.Col_Text, C.cinza_e)
  ImGui.Selectable(ctx, #sl.itens == 0 and 'Arraste regiões para cá (ou dê duplo clique nelas)##fim'
    or 'soltar aqui para pôr no fim##fim', false, ImGui.SelectableFlags_Disabled, 0, 22)
  ImGui.PopStyleColor(ctx)
  alvo_soltar(sl, nil)

  ImGui.EndTable(ctx)

  if remover then
    table.remove(sl.itens, remover)
    D.marcar()
  end
end

-- Anotações da música ou da pausa clicada no setlist (sem clique, a música atual).
local function campos_som(it)
  ImGui.BeginGroup(ctx)
  local x = 68      -- dentro do grupo, o SameLine conta a partir da borda dele
  ImGui.AlignTextToFramePadding(ctx)
  rotulo('AFINAÇÃO')
  ImGui.SameLine(ctx, x)
  ImGui.SetNextItemWidth(ctx, -1)
  local ma, afinacao = ImGui.InputText(ctx, '##afinacao' .. it.uid, it.afinacao)
  if ma then it.afinacao = afinacao; D.marcar() end
  dica('Afinação dos instrumentos nesta música (ex.: Mi padrão, Ré, Drop D).')
  ImGui.AlignTextToFramePadding(ctx)
  rotulo('DROP')
  ImGui.SameLine(ctx, x)
  ImGui.SetNextItemWidth(ctx, -1)
  local md, drop = ImGui.InputInt(ctx, '##drop' .. it.uid, it.drop, 1, 1)
  if md then it.drop = U.clamp(drop, 0, D.DROP_MAX); D.marcar() end
  dica('Quantos semitons o pedal de drop desce nesta música. 0 = sem drop.')
  ImGui.EndGroup(ctx)
end

local function painel_anotacoes(altura)
  local i = M.pos_uid[anotando] or M.idx_atual() or (#M.lista > 0 and 1 or nil)
  if not i then return end
  local it = M.lista[i].it
  if it.uid ~= anotando or not M.tem_pausa(i) then anotando_pausa = false end   -- a pausa pode ter sumido
  anotando = it.uid
  local campo = anotando_pausa and 'nota_pausa' or 'nota'
  rotulo('ANOTAÇÕES')
  ImGui.SameLine(ctx)
  ImGui.TextColored(ctx, C.cinza_c, (anotando_pausa and 'Pausa depois de ' or '') .. (it.nome or '?'))
  if focar_nota then ImGui.SetKeyboardFocusHere(ctx); focar_nota = false end
  -- o id leva o uid: trocar de música com o campo aberto não leva o texto de uma para a outra
  local mudou, nota = ImGui.InputTextMultiline(ctx, '##' .. campo .. it.uid, it[campo], anotando_pausa and -1 or -240, altura)
  if mudou then it[campo] = nota; D.marcar() end
  dica('Clique numa música ou numa pausa para anotar. Aparece na tela SHOW e no PDF.')
  if not anotando_pausa then
    ImGui.SameLine(ctx, 0, 12)
    campos_som(it)
  end
end

local function resumo_montar(sl)
  local cr = M.cronograma()
  bloco_numero('SET', U.tempo(cr.total))
  ImGui.SameLine(ctx, 0, 28)
  bloco_numero('MÚSICA', U.tempo(cr.musica))
  ImGui.SameLine(ctx, 0, 28)
  bloco_numero('PAUSAS', U.tempo(cr.pausas))
  local _, n = ordem_tocavel(-1)
  ImGui.SameLine(ctx, 0, 28)
  bloco_numero('MÚSICAS', tostring(n))
  local alvo = (sl.alvo_min or 0) * 60
  if alvo > 0 then
    local dif = cr.total - alvo
    ImGui.SameLine(ctx, 0, 28)
    bloco_numero('ALVO ' .. U.tempo(alvo), (dif >= 0 and 'passa ' or 'sobra ') .. U.tempo(math.abs(dif)),
      dif > 60 and C.perigo or nil)
  end
  ImGui.SameLine(ctx)
  local w, wp = 170, 130
  local disp = ImGui.GetContentRegionAvail(ctx)
  local cabe = disp >= w + wp + 8       -- janela estreita: só o PDF (o texto continua no menu ···)
  ImGui.SameLine(ctx, ImGui.GetCursorPosX(ctx) + disp - wp - (cabe and w + 8 or 0))
  ImGui.BeginGroup(ctx)
  ImGui.Dummy(ctx, 0, 4)
  if botao('EXPORTAR PDF', wp, 0, true) then ImGui.OpenPopup(ctx, 'exportar_pdf') end
  dica('Palco: letra grande, só músicas, afinação, drop, comentários e pausas.\nProdução: tudo, com tempos e BPM.\nSalva na pasta do projeto e abre.')
  if ImGui.BeginPopup(ctx, 'exportar_pdf') then
    itens_exportar(sl)
    ImGui.EndPopup(ctx)
  end
  if not cabe then ImGui.EndGroup(ctx) return end
  ImGui.SameLine(ctx)
  if botao('COPIAR COMO TEXTO', w, 0) then ImGui.SetClipboardText(ctx, UI.texto_setlist(sl)) end
  dica('Copia o setlist com as durações (para mandar no grupo ou imprimir).')
  ImGui.EndGroup(ctx)
end

local function tela_montar(sl)
  local _, disp_h = ImGui.GetContentRegionAvail(ctx)
  coluna_regioes(sl, disp_h)
  ImGui.SameLine(ctx)
  if not ImGui.BeginChild(ctx, 'direita', 0, disp_h) then return end
  config_setlist(sl)
  ImGui.Spacing(ctx)

  local n_av = #M.avisos + #UI.checagem
  if pdf_msg and reaper.time_precise() > pdf_msg.ate then pdf_msg = nil end
  local _, h = ImGui.GetContentRegionAvail(ctx)
  local h_nota = U.clamp(h * 0.16, 62, 110)   -- 62: cabem AFINAÇÃO e DROP
  local rodape = 96 + math.max(n_av, 1) * 26 + h_nota + 34      -- sem aviso, a linha 'Checagem ok'
  tabela_setlist(sl, math.max(90, h - rodape))
  painel_anotacoes(h_nota)
  ImGui.Spacing(ctx)
  if n_av == 0 then
    ImGui.TextColored(ctx, C.cinza_c, 'Checagem ok: transições e preferências do REAPER prontas para o show.')
  else
    avisos(UI.checagem, false)
  end
  local dirty = reaper.IsProjectDirty(0) ~= 0
  if pdf_msg then
    ImGui.TextColored(ctx, pdf_msg.erro and C.perigo or C.diag, pdf_msg.texto)
    dica(pdf_msg.caminho or pdf_msg.texto)
  else
    ImGui.TextColored(ctx, dirty and C.diag or C.cinza_e,
      dirty and ('Projeto com alterações não salvas: salve (' .. T.atalho_salvar .. ') para guardar os setlists no .RPP.')
      or 'Os setlists ficam guardados dentro do projeto (.RPP).')
  end
  ImGui.Separator(ctx)
  resumo_montar(sl)
  ImGui.EndChild(ctx)
end

-- teclado e janela -------------------------------------------------------------------

local function teclado()
  if UI.modo ~= 'show' then return end
  if not ImGui.IsWindowFocused(ctx, ImGui.FocusedFlags_RootAndChildWindows) then return end
  if ImGui.IsAnyItemActive(ctx) then return end
  if ImGui.IsPopupOpen(ctx, '', ImGui.PopupFlags_AnyPopup) then return end
  ImGui.SetNextFrameWantCaptureKeyboard(ctx, true)
  if UI.mapear_midi then
    -- mapeando MIDI os atalhos ficam desligados; Esc cancela o aprender ou sai do modo
    if ImGui.IsKeyPressed(ctx, ImGui.Key_Escape, false) then
      if MIDI.aprendendo then MIDI.cancelar() else UI.mapear_midi = false end
    end
    return
  end
  if ImGui.IsKeyPressed(ctx, ImGui.Key_Space, false) then M.pausar_continuar() end
  if ImGui.IsKeyPressed(ctx, ImGui.Key_Escape, false) then M.parar() end
  if ImGui.IsKeyPressed(ctx, ImGui.Key_RightArrow, false) then M.proxima() end
  if ImGui.IsKeyPressed(ctx, ImGui.Key_LeftArrow, false) then M.anterior() end
  if ImGui.IsKeyPressed(ctx, ImGui.Key_L, false) then M.alternar_loop() end
  if ImGui.IsKeyPressed(ctx, ImGui.Key_Home, false) then M.do_comeco() end
end

-- Desenha um quadro. Devolve false quando a janela foi fechada.
function UI.desenhar(sl, aviso_dados)
  T.aplicar(ImGui, ctx)
  ImGui.PushFont(ctx, F.corpo)
  ImGui.SetNextWindowSize(ctx, 980, 760, ImGui.Cond_FirstUseEver)
  ImGui.SetNextWindowSizeConstraints(ctx, 760, 480, 10000, 10000)
  local visivel, aberto = ImGui.Begin(ctx, 'MI Playback Manager', true, ImGui.WindowFlags_NoCollapse)
  if visivel then
    teclado()
    barra_topo(sl)
    if aviso_dados then ImGui.TextColored(ctx, C.perigo, aviso_dados) end
    ImGui.Spacing(ctx)
    if UI.modo == 'show' then tela_show() else tela_montar(sl) end
    ImGui.End(ctx)
  end
  ImGui.PopFont(ctx)
  T.desaplicar(ImGui, ctx)
  return aberto
end

return UI
