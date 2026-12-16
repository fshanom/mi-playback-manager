-- Registra o MI Playback Manager e as ações avulsas na lista de ações do REAPER.
-- Rode uma vez: Actions > Show action list > New action > Load ReaScript... > este arquivo,
-- e depois Run. Pode rodar de novo sem problema (não duplica).

local DIR = debug.getinfo(1, 'S').source:match('^@(.*[/\\])')

local scripts = { DIR .. 'MI Playback Manager.lua' }
local i = 0
while true do
  local f = reaper.EnumerateFiles(DIR .. 'acoes/', i)
  if not f then break end
  if f:match('%.lua$') then scripts[#scripts + 1] = DIR .. 'acoes/' .. f end
  i = i + 1
end

local linhas = {}
for k, caminho in ipairs(scripts) do
  local id = reaper.AddRemoveReaScript(true, 0, caminho, k == #scripts)
  local nome = caminho:match('([^/\\]+)%.lua$')
  linhas[#linhas + 1] = (id ~= 0 and '✓ ' or '✗ ') .. nome
end

local faltando = {}
if not reaper.ImGui_GetBuiltinPath then faltando[#faltando + 1] = 'ReaImGui (ReaPack)' end
if not reaper.CF_GetSWSVersion then faltando[#faltando + 1] = 'SWS (opcional: botões LIGAR da checagem)' end

local msg = 'Registrado na lista de ações (Main):\n\n' .. table.concat(linhas, '\n')
  .. '\n\nProcure por "MI Playback" no Actions para abrir ou dar atalho/MIDI.'
if #faltando > 0 then msg = msg .. '\n\nFalta instalar: ' .. table.concat(faltando, ', ') end
reaper.MB(msg, 'MI Playback Manager', 0)
