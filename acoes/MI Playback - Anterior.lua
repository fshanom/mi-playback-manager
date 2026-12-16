-- @description MI Playback Manager: Anterior
-- Mapeie no Actions do REAPER (atalho de teclado, pedal ou controlador MIDI).
local dir = debug.getinfo(1, 'S').source:match('^@(.*[/\\])')
dofile(dir .. '../lib/comando.lua')('anterior')
