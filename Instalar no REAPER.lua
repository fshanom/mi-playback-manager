-- Termina a instalação do MI Playback Manager dentro do REAPER (Mac e Windows).
--
-- Os instaladores instalar-mac.command / instalar-windows.bat copiam tudo e abrem este script no
-- REAPER. Também dá para rodar na mão: Actions > Show action list > New action >
-- Load ReaScript... > este arquivo > Run. Pode rodar de novo sem problema.
--
-- 1. registra as janelas e as ações avulsas na lista de ações;
-- 2. confere o ReaImGui e as preferências que o show precisa;
-- 3. abre a janela. Só pergunta ou avisa se faltar alguma coisa.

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

local id_janela, falharam = 0, {}
for k, caminho in ipairs(scripts) do
  local id = reaper.AddRemoveReaScript(true, 0, caminho, k == #scripts)
  if id ~= 0 then
    if k == 1 then id_janela = id end
  else
    falharam[#falharam + 1] = caminho:match('([^/\\]+)%.lua$')
  end
end

-- 2. preferências ----------------------------------------------------------------------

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
if #pendentes > 0 and reaper.SNM_SetIntConfigVar then
  local lista = {}
  for _, a in ipairs(pendentes) do lista[#lista + 1] = '• ' .. a.texto end
  local r = reaper.MB('Para as transições do show funcionarem, o REAPER precisa destas configurações:\n\n'
    .. table.concat(lista, '\n') .. '\n\nAplicar agora?', NOME, 4)
  if r == 6 then
    for _, a in ipairs(pendentes) do reaper.SNM_SetIntConfigVar(a.nome, a.novo(a.atual)) end
    pendentes = {}
  else
    linhas_config[1] = 'Configurações NÃO aplicadas. A checagem da janela vai avisar.'
  end
elseif #pendentes > 0 then
  linhas_config[1] = 'Ajuste estas configurações (sem o SWS não dá para mudar por aqui):'
  for _, a in ipairs(pendentes) do linhas_config[#linhas_config + 1] = '• ' .. a.onde end
end

-- 3. abre a janela, ou diz o que falta ------------------------------------------------------

local problemas = {}
if #falharam > 0 then problemas[#problemas + 1] = 'Não entrou na lista de ações: ' .. table.concat(falharam, ', ') end
if #pendentes > 0 then problemas[#problemas + 1] = table.concat(linhas_config, '\n') end

if not reaper.ImGui_GetBuiltinPath then
  problemas[#problemas + 1] = reaper.ImGui_GetVersion
    and 'O ReaImGui deste REAPER é antigo. Atualize em Extensions > ReaPack > Synchronize packages e reinicie o REAPER.'
    or 'O ReaImGui não carregou. Feche o REAPER e rode o instalador do pacote de novo.'
  reaper.MB(table.concat(problemas, '\n\n'), NOME, 0)
  return
end
if #problemas > 0 then reaper.MB(table.concat(problemas, '\n\n'), NOME, 0) end

-- rodar a ação com a janela aberta a fecharia
local vivo = tonumber(reaper.GetExtState('MI_PLAYBACK', 'vivo'))
local aberta = vivo and math.abs(reaper.time_precise() - vivo) < 2
if id_janela ~= 0 and not aberta then reaper.Main_OnCommand(id_janela, 0) end
