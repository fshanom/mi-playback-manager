-- Identidade visual da família mi-* (guia em ~/memorias-idoneas-identidade):
-- fundo Funeral, texto Diagnóstico, cinzas de apoio, destaque por inversão creme/preto,
-- ITC Avant Garde (Medium nos textos, Demi nos rótulos em caixa alta, Bold nos títulos).

local T = {}

T.cor = {
  funeral   = 0x111314FF,
  diag      = 0xE8E3D1FF,
  cinza_e   = 0x6F6C64FF,
  cinza_c   = 0xA9A69DFF,
  perigo    = 0xD8A59AFF,
  painel    = 0x17191AFF,
  painel2   = 0x1E2021FF,
  painel3   = 0x27292AFF,
  borda     = 0xFFFFFF1A,
  borda_f   = 0xFFFFFF26,
  diag_10   = 0xE8E3D11A,
  diag_20   = 0xE8E3D133,
  diag_40   = 0xE8E3D166,
  transp    = 0x00000000,
}

T.windows = reaper.GetOS():find('Win') ~= nil
T.atalho_salvar = T.windows and 'Ctrl+S' or '⌘S'

-- Pastas de fontes do usuário e do sistema, no Mac e no Windows.
local PASTAS = {}
do
  local function add(base, sub) if base and base ~= '' then PASTAS[#PASTAS + 1] = base .. sub end end
  add(os.getenv('HOME'), '/Library/Fonts/')
  add('/Library', '/Fonts/')
  add(os.getenv('LOCALAPPDATA'), '\\Microsoft\\Windows\\Fonts\\')
  add(os.getenv('WINDIR'), '\\Fonts\\')
end

local function arquivo(nome)
  for _, pasta in ipairs(PASTAS) do
    local p = pasta .. nome
    if reaper.file_exists(p) then return p end
  end
  return nil
end

T.arquivo_fonte = arquivo   -- caminho da fonte instalada, ou nil

local RAIZ = debug.getinfo(1, 'S').source:match('^@(.*[/\\])lib[/\\]') or ''

-- O selo da banda, anexado ao contexto (nil se o arquivo faltar: a tela fica só com o texto).
function T.selo(ImGui, ctx)
  local ok, img = pcall(ImGui.CreateImage, RAIZ .. 'icones/selo-mi.png')
  if not ok or not img then return nil end
  ImGui.Attach(ctx, img)
  return img
end

-- Deixa o selo na lista de ícones das barras do REAPER (30, 45 e 60 px, conforme a tela).
function T.instalar_icones()
  local base = reaper.GetResourcePath() .. '/Data/toolbar_icons/'
  for sub, arq in pairs({ [''] = 'mi_playback', ['150/'] = 'mi_playback_150', ['200/'] = 'mi_playback_200' }) do
    local destino = base .. sub .. 'mi_playback.png'
    local de = not reaper.file_exists(destino) and io.open(RAIZ .. 'icones/' .. arq .. '.png', 'rb')
    if de then
      reaper.RecursiveCreateDirectory(base .. sub, 0)
      local para = io.open(destino, 'wb')
      if para then para:write(de:read('a')); para:close() end
      de:close()
    end
  end
end

-- Cria e anexa as fontes ao contexto. Sem a Avant Garde instalada, cai na fonte do sistema.
function T.fontes(ImGui, ctx)
  local md   = arquivo('ITCAvantGardeStd-Md.ttf')
  local demi = arquivo('ITCAvantGardeStd-Demi.ttf')
  local bold = arquivo('ITCAvantGardeStd-Bold.ttf')
  local f = {
    corpo  = ImGui.CreateFont(md or 'sans-serif', 15),
    rotulo = ImGui.CreateFont(demi or 'sans-serif', 11),
    botao  = ImGui.CreateFont(demi or 'sans-serif', 14),
    medio  = ImGui.CreateFont(md or 'sans-serif', 20),
    numero = ImGui.CreateFont(demi or 'sans-serif', 30),
    titulo = ImGui.CreateFont(bold or 'sans-serif', 44),
  }
  for _, fonte in pairs(f) do ImGui.Attach(ctx, fonte) end
  f.avant = md ~= nil
  return f
end

local cores_estilo = {
  { 'Col_WindowBg', 'funeral' },
  { 'Col_ChildBg', 'transp' },
  { 'Col_PopupBg', 'painel2' },
  { 'Col_Text', 'diag' },
  { 'Col_TextDisabled', 'cinza_e' },
  { 'Col_Border', 'borda' },
  { 'Col_FrameBg', 'painel2' },
  { 'Col_FrameBgHovered', 'painel3' },
  { 'Col_FrameBgActive', 'painel3' },
  { 'Col_Button', 'painel2' },
  { 'Col_ButtonHovered', 'painel3' },
  { 'Col_ButtonActive', 'diag_40' },
  { 'Col_Header', 'diag_10' },
  { 'Col_HeaderHovered', 'diag_20' },
  { 'Col_HeaderActive', 'diag_40' },
  { 'Col_CheckMark', 'diag' },
  { 'Col_SliderGrab', 'cinza_c' },
  { 'Col_SliderGrabActive', 'diag' },
  { 'Col_Separator', 'borda' },
  { 'Col_TitleBg', 'funeral' },
  { 'Col_TitleBgActive', 'painel' },
  { 'Col_TitleBgCollapsed', 'funeral' },
  { 'Col_TableHeaderBg', 'painel' },
  { 'Col_TableBorderLight', 'borda' },
  { 'Col_TableBorderStrong', 'borda_f' },
  { 'Col_TableRowBg', 'transp' },
  { 'Col_TableRowBgAlt', 'painel' },
  { 'Col_ScrollbarBg', 'transp' },
  { 'Col_ScrollbarGrab', 'painel3' },
  { 'Col_ScrollbarGrabHovered', 'cinza_e' },
  { 'Col_ScrollbarGrabActive', 'cinza_c' },
  { 'Col_PlotHistogram', 'diag' },
  { 'Col_DragDropTarget', 'diag' },
  { 'Col_ResizeGrip', 'transp' },
  { 'Col_TextSelectedBg', 'diag_20' },
  { 'Col_NavHighlight', 'diag_40' },
}

local vars_estilo = {
  { 'StyleVar_WindowPadding', 16, 14 },
  { 'StyleVar_FramePadding', 10, 6 },
  { 'StyleVar_ItemSpacing', 8, 8 },
  { 'StyleVar_CellPadding', 8, 6 },
  { 'StyleVar_FrameRounding', 6 },
  { 'StyleVar_ChildRounding', 12 },
  { 'StyleVar_PopupRounding', 8 },
  { 'StyleVar_GrabRounding', 6 },
  { 'StyleVar_WindowRounding', 0 },
  { 'StyleVar_ScrollbarSize', 10 },
  { 'StyleVar_ScrollbarRounding', 6 },
  { 'StyleVar_FrameBorderSize', 0 },
  { 'StyleVar_ChildBorderSize', 1 },
}

function T.aplicar(ImGui, ctx)
  for _, c in ipairs(cores_estilo) do ImGui.PushStyleColor(ctx, ImGui[c[1]], T.cor[c[2]]) end
  for _, v in ipairs(vars_estilo) do ImGui.PushStyleVar(ctx, ImGui[v[1]], v[2], v[3]) end
end

function T.desaplicar(ImGui, ctx)
  ImGui.PopStyleVar(ctx, #vars_estilo)
  ImGui.PopStyleColor(ctx, #cores_estilo)
end

return T
