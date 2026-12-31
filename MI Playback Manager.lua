-- @description MI Playback Manager: setlists e disparo do VS ao vivo (Memórias Idôneas)
-- @author Filipe Shanom
-- @version 0.9.0
-- @about
--   Cada região do projeto é uma música. Monta setlists com a ordem do show, mostra a
--   duração do set, faz loop de região e garante a transição entre as músicas
--   (para no fim e espera o GO, ou emenda direto na próxima).

local function sem_dependencia(msg)
  reaper.MB(msg, 'MI Playback Manager', 0)
end

if not reaper.ImGui_GetBuiltinPath then
  sem_dependencia('Falta a extensão ReaImGui.\n\nInstale pelo ReaPack: Extensions > ReaPack > Browse packages > "ReaImGui".')
  return
end

local DIR = debug.getinfo(1, 'S').source:match('^@(.*[/\\])')
package.path = DIR .. 'lib/?.lua;' .. reaper.ImGui_GetBuiltinPath() .. '/?.lua;' .. package.path

local ImGui = require 'imgui' '0.9'
local T = require 'tema'
local Rg = require 'regioes'
local D = require 'dados'
local M = require 'motor'
local UI = require 'ui'
local MIDI = require 'midi'
local MiShow = require 'mishow'
local Ped = require 'pedaleira'
local Efeitos = require 'efeitos'
require 'valores'        -- devolve o volume e os knobs do patch ao parar

math.randomseed(math.floor(reaper.time_precise() * 1000) % 2147483647)

-- rodar de novo o script fecha a janela (liga/desliga pelo mesmo atalho)
if reaper.set_action_options then reaper.set_action_options(1 | 4) end

local ctx, fontes
local function criar_contexto()
  ctx = ImGui.CreateContext('MI Playback Manager')
  fontes = T.fontes(ImGui, ctx)
end
criar_contexto()
UI.iniciar(ImGui, ctx, fontes)
pcall(T.instalar_icones)

-- projeto ----------------------------------------------------------------------

local proj_atual, chave_atual = nil, nil

local function chave_do_projeto(proj, arquivo)
  if arquivo and arquivo ~= '' then return arquivo end
  return tostring(proj)
end

local function acompanhar_projeto()
  local proj, arquivo = reaper.EnumProjects(-1)
  local chave = chave_do_projeto(proj, arquivo)
  if proj == proj_atual and chave == chave_atual then return end
  -- grava o que estava pendente no projeto anterior (se ele ainda existe)
  if D.sujo and proj_atual and reaper.ValidatePtr(proj_atual, 'ReaProject*') then D.salvar() end
  proj_atual, chave_atual = proj, chave
  D.carregar(proj)
  M.restaurar(chave)
  UI.rolar_para_atual = true
end

-- comandos vindos das ações (MIDI, pedal, atalhos de teclado do REAPER) e do MI Stage Designer --

local comandos = {
  go = M.go, parar = M.parar, proxima = M.proxima, anterior = M.anterior,
  loop = M.alternar_loop, inicio = M.inicio, pausa = M.pausar_continuar, pausar = M.pausar, comeco = M.do_comeco,
}

local function executar(cmd)
  local f = comandos[cmd]
  if f then return f() end
  local uid = cmd:match('^selecionar%-(%w+)$')
  if uid then return M.selecionar_uid(uid) end
  local onde, item, ms = cmd:match('^(%l+)%-(%w+)%-(%d+)$')
  if onde == 'ir' or onde == 'tocar' then M.ir(item, tonumber(ms) / 1000, onde == 'tocar') end
end

-- comando que sobrou de quando a janela estava fechada não pode disparar o show agora
reaper.DeleteExtState('MI_PLAYBACK', 'cmd', false)

MIDI.carregar()

local function consumir_comandos()
  local fila = reaper.GetExtState('MI_PLAYBACK', 'cmd')
  if fila == '' then return end
  reaper.DeleteExtState('MI_PLAYBACK', 'cmd', false)
  for cmd in fila:gmatch('[^;]+') do executar(cmd) end
end

-- laço principal -----------------------------------------------------------------

local ultimo_batimento, ultima_checagem, ultima_pedaleira = 0, 0, 0
local erros = {}

local function registrar_erro(onde, err)
  local msg = tostring(err)
  if not erros[msg] then
    erros[msg] = true
    reaper.ShowConsoleMsg(('[MI Playback Manager] erro em %s:\n%s\n\n'):format(onde, msg))
  end
end

-- Faixa PEDALBOARD: aponta para a saída certa deste computador (o .RPP guarda só o número).
local function quadro_pedaleira()
  Ped.carregar(proj_atual)
  if not Ped.faixa() then Ped.aviso = nil return end
  Ped.acertar_saida()
  Ped.ver_chase()
end

local function quadro_motor()
  acompanhar_projeto()
  if Rg.atualizar(proj_atual) then
    D.sincronizar_nomes(D.ativo(), Rg.resolver)
  end
  M.definir(D.ativo())
  consumir_comandos()
  MIDI.ler(executar)
  M.tick()
  -- isolado: se o aviso ao Stage Designer falhar, o show continua
  local ok, err = xpcall(MiShow.tick, debug.traceback)
  if not ok then registrar_erro('MI Show', err) end
  D.salvar_se_preciso()

  local agora = reaper.time_precise()
  if agora - ultima_pedaleira > 2 then
    ultima_pedaleira = agora
    local ok2, err2 = xpcall(quadro_pedaleira, debug.traceback)
    if not ok2 then registrar_erro('pedalboard', err2) end
  end
  local ok3, err3 = xpcall(Efeitos.vigiar, debug.traceback)
  if not ok3 then registrar_erro('efeitos', err3) end
  if agora - ultimo_batimento > 0.25 then
    reaper.SetExtState('MI_PLAYBACK', 'vivo', tostring(agora), false)
    ultimo_batimento = agora
  end
  if agora - ultima_checagem > 0.5 then
    local avisos = M.checar()
    for _, a in ipairs(MiShow.checar()) do avisos[#avisos + 1] = a end
    if Ped.aviso then avisos[#avisos + 1] = { texto = 'Pedalboard: ' .. Ped.aviso } end
    UI.checagem = avisos
    ultima_checagem = agora
  end
end

local function sair()
  if D.sujo then pcall(D.salvar) end
  reaper.DeleteExtState('MI_PLAYBACK', 'vivo', false)
  if reaper.set_action_options then reaper.set_action_options(8) end
end

local function laco()
  local ok, err = xpcall(quadro_motor, debug.traceback)
  if not ok then registrar_erro('motor', err) end

  local aberto = true
  local ok2, res = xpcall(UI.desenhar, debug.traceback, D.ativo(), D.erro)
  if ok2 then
    aberto = res
  else
    -- a tela quebrou no meio do quadro: recria o contexto e segue (o motor não para)
    registrar_erro('tela', res)
    criar_contexto()
    UI.trocar_contexto(ctx, fontes)
  end

  if aberto then reaper.defer(laco) end
end

reaper.atexit(sair)
reaper.defer(laco)
