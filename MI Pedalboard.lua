-- @description MI Pedalboard: programa as trocas de patch da GP-200 na linha do tempo (Memórias Idôneas)
-- @author Filipe Shanom
-- @about
--   Escolhe o patch de cada parte da música, ou grava a troca ao clicar com a música tocando.
--   Cada troca é um item MIDI na faixa PEDALBOARD.
--   No show quem manda as trocas é o REAPER: esta janela pode ficar fechada, com o Playback Manager aberto.

if not reaper.ImGui_GetBuiltinPath then
  reaper.MB('Falta a extensão ReaImGui.\n\nInstale pelo ReaPack: Extensions > ReaPack > Browse packages > "ReaImGui".', 'MI Pedalboard', 0)
  return
end

local DIR = debug.getinfo(1, 'S').source:match('^@(.*[/\\])')
package.path = DIR .. 'lib/?.lua;' .. reaper.ImGui_GetBuiltinPath() .. '/?.lua;' .. package.path

local ImGui = require 'imgui' '0.9'
local T = require 'tema'
local Rg = require 'regioes'
local P = require 'pedaleira'
local UI = require 'ui_pedaleira'
local E = require 'efeitos'

math.randomseed(math.floor(reaper.time_precise() * 1000) % 2147483647)
if reaper.set_action_options then reaper.set_action_options(1 | 4) end

local ctx, fontes
local function criar_contexto()
  ctx = ImGui.CreateContext('MI Pedalboard')
  fontes = T.fontes(ImGui, ctx)
end
criar_contexto()
UI.iniciar(ImGui, ctx, fontes)

local arquivo_atual, visto, ultima_saida = nil, nil, -10
local erros = {}

local function registrar_erro(err)
  local msg = tostring(err)
  if erros[msg] then return end
  erros[msg] = true
  reaper.ShowConsoleMsg('[MI Pedalboard] erro:\n' .. msg .. '\n\n')
end

local function quadro()
  local proj, arquivo = reaper.EnumProjects(-1)
  if proj ~= P.proj or arquivo ~= arquivo_atual then
    P.carregar(proj)
    arquivo_atual, visto, ultima_saida = arquivo, nil, -10
  end
  Rg.atualizar(proj)
  E.vigiar()
  local agora = reaper.time_precise()
  if agora - ultima_saida > 2 then
    P.acertar_saida()
    P.ver_chase()
    ultima_saida = agora
  end
  -- com o mouse apertado a pessoa ainda está arrastando: espera soltar
  local n = reaper.GetProjectStateChangeCount(proj)
  if n ~= visto and (not reaper.JS_Mouse_GetState or reaper.JS_Mouse_GetState(1) == 0) then
    P.acertar_trocas()
    visto = reaper.GetProjectStateChangeCount(proj)
  end
end

local function laco()
  local ok, err = xpcall(quadro, debug.traceback)
  if not ok then registrar_erro(err) end
  local aberto = true
  local ok2, res = xpcall(UI.desenhar, debug.traceback)
  if ok2 then
    aberto = res
  else
    registrar_erro(res)
    criar_contexto()
    UI.trocar_contexto(ctx, fontes)
  end
  if aberto then reaper.defer(laco) end
end

reaper.atexit(function() if reaper.set_action_options then reaper.set_action_options(8) end end)
reaper.defer(laco)
