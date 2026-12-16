-- @description MI Playback Manager: toca a música atual de novo, do começo
-- Mapeie no Actions do REAPER (atalho de teclado, pedal ou controlador MIDI).
local dir = debug.getinfo(1, 'S').source:match('^@(.*[/\\])')
dofile(dir .. '../lib/comando.lua')('comeco')
