-- Instala e configura o MI Playback Manager dentro do REAPER (Mac e Windows).
--
-- Os instaladores instalar-mac.command / instalar-windows.bat copiam a extensão e abrem
-- este script no REAPER. Também dá para rodar na mão: Actions > Show action list >
-- New action > Load ReaScript... > este arquivo > Run. Pode rodar de novo sem problema.
--
-- 1. registra a janela e as ações avulsas na lista de ações;
-- 2. confere ReaImGui (obrigatório), ReaPack e SWS;
-- 3. oferece as configurações do REAPER que o show precisa;
-- 4. oferece abrir a janela.

local NOME = 'MI Playback Manager'
local DIR = debug.getinfo(1, 'S').source:match('^@(.*[/\\])')
local SEP = DIR:find('\\') and '\\' or '/'

-- 1. ações ------------------------------------------------------------------------

local scripts = { DIR .. 'MI Playback Manager.lua', DIR .. 'MI Pedalboard.lua' }
local i = 0
while true do
  local f = reaper.EnumerateFiles(DIR .. 'acoes' .. SEP, i)
  if not f then break end
  if f:match('%.lua$') then scripts[#scripts + 1] = DIR .. 'acoes' .. SEP .. f end
  i = i + 1
end

local id_janela, registradas, falharam = 0, 0, {}
for k, caminho in ipairs(scripts) do
  local id = reaper.AddRemoveReaScript(true, 0, caminho, k == #scripts)
  if id ~= 0 then
    registradas = registradas + 1
    if k == 1 then id_janela = id end
  else
    falharam[#falharam + 1] = caminho:match('([^/\\]+)%.lua$')
  end
end

-- 2. dependências ---------------------------------------------------------------------

local tem_imgui = reaper.ImGui_GetBuiltinPath ~= nil
local tem_reapack = reaper.ReaPack_BrowsePackages ~= nil
local tem_sws = reaper.CF_GetSWSVersion ~= nil

-- 3. configurações ----------------------------------------------------------------------

local function ler(nome)
  if reaper.SNM_GetIntConfigVar then
    local v = reaper.SNM_GetIntConfigVar(nome, -999)
    if v ~= -999 then return v end
  end
  local ok, s = reaper.get_config_var_string(nome)
  if ok then return tonumber(s) end
  return nil
end

local AJUSTES = {
  {
    nome = 'stopendofloop',
    certo = function(v) return v == 1 end,
    novo = function() return 1 end,
    texto = 'Parar no fim do loop com o repeat desligado (as músicas param sozinhas no fim)',
    onde = 'Preferences > Playback: "Stop playback at end of loop if repeat is disabled"',
  },
  {
    nome = 'smoothseek',
    certo = function(v) return v & 3 == 3 end,
    novo = function(v) return (v or 0) | 3 end,
    texto = 'Smooth seek até o fim da região (as emendas entram sem buraco)',
    onde = 'Preferences > Playback > Seeking: smooth seek ligado, tocando até o fim da região',
  },
  {
    nome = 'audiocloseinactive',
    certo = function(v) return v == 0 end,
    novo = function() return 0 end,
    texto = 'Não fechar o áudio com o REAPER parado em segundo plano (o MIDI continua respondendo)',
    onde = 'Preferences > Audio: desmarcar "Close audio device when stopped and application is inactive"',
  },
}

local pendentes = {}
for _, a in ipairs(AJUSTES) do
  local v = ler(a.nome)
  if v ~= nil and not a.certo(v) then
    a.atual = v
    pendentes[#pendentes + 1] = a
  end
end

local linhas_config = {}
if #pendentes == 0 then
  linhas_config[1] = 'Configurações do REAPER: tudo certo para o show.'
elseif reaper.SNM_SetIntConfigVar then
  local lista = {}
  for _, a in ipairs(pendentes) do lista[#lista + 1] = '• ' .. a.texto end
  local r = reaper.MB('Para as transições do show funcionarem, o REAPER precisa destas configurações:\n\n'
    .. table.concat(lista, '\n') .. '\n\nAplicar agora?', NOME, 4)
  if r == 6 then
    for _, a in ipairs(pendentes) do reaper.SNM_SetIntConfigVar(a.nome, a.novo(a.atual)) end
    linhas_config[1] = 'Configurações do REAPER aplicadas (' .. #pendentes .. ').'
  else
    linhas_config[1] = 'Configurações NÃO aplicadas. A checagem da janela vai avisar.'
  end
else
  linhas_config[1] = 'Ajuste estas configurações (sem o SWS não dá para mudar por aqui):'
  for _, a in ipairs(pendentes) do linhas_config[#linhas_config + 1] = '• ' .. a.onde end
end

-- 4. resumo -------------------------------------------------------------------------------

local msg = {}
msg[#msg + 1] = ('%d ações registradas na lista de ações (procure por "MI Playback" e "MI Pedalboard").'):format(registradas)
if #falharam > 0 then msg[#msg + 1] = 'Não registrou: ' .. table.concat(falharam, ', ') end
msg[#msg + 1] = ''
msg[#msg + 1] = table.concat(linhas_config, '\n')
msg[#msg + 1] = ''
msg[#msg + 1] = 'ReaImGui (obrigatório): ' .. (tem_imgui and 'ok' or 'FALTA')
msg[#msg + 1] = 'ReaPack: ' .. (tem_reapack and 'ok' or 'falta')
msg[#msg + 1] = 'SWS (opcional): ' .. (tem_sws and 'ok' or 'falta')

if tem_imgui then
  local r = reaper.MB(table.concat(msg, '\n') .. '\n\nAbrir o MI Playback Manager agora?', NOME, 4)
  if r == 6 and id_janela ~= 0 then reaper.Main_OnCommand(id_janela, 0) end
elseif tem_reapack then
  reaper.MB(table.concat(msg, '\n') .. '\n\nFalta o ReaImGui. Vou abrir o ReaPack já buscando por ele:\n'
    .. 'clique com o botão direito em "ReaImGui: ReaScript binding for Dear ImGui" > Install,\n'
    .. 'depois Apply, e reinicie o REAPER.', NOME, 0)
  reaper.ReaPack_BrowsePackages('ReaImGui')
else
  reaper.MB(table.concat(msg, '\n') .. '\n\nFalta o ReaPack (e com ele o ReaImGui).\n'
    .. '1. Baixe o ReaPack em https://reapack.com e coloque o arquivo na pasta UserPlugins\n'
    .. '   (Options > Show REAPER resource path in explorer/finder).\n'
    .. '2. Reinicie o REAPER, abra Extensions > ReaPack > Browse packages, instale o "ReaImGui".\n'
    .. '3. Rode este instalador de novo.', NOME, 0)
end
