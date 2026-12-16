-- Usado pelas ações avulsas (pasta acoes/): manda um comando para a janela do
-- MI Playback Manager. Assim dá para disparar GO, PARAR etc. por pedal, controlador
-- MIDI ou atalho de teclado do REAPER (Actions > Add shortcut > aprender MIDI).

return function(cmd)
  local vivo = tonumber(reaper.GetExtState('MI_PLAYBACK', 'vivo')) or 0
  local aberto = reaper.time_precise() - vivo < 2
  if not aberto then
    -- sem a janela aberta, só o PARAR funciona (por segurança, ele sempre para)
    if cmd == 'parar' then reaper.OnStopButton() end
    return
  end
  local fila = reaper.GetExtState('MI_PLAYBACK', 'cmd')
  reaper.SetExtState('MI_PLAYBACK', 'cmd', (fila ~= '' and (fila .. ';') or '') .. cmd, false)
  reaper.defer(function() end) -- não cria ponto de undo
end
