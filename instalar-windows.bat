@echo off
rem MI Playback Manager - instalacao e configuracao no Windows.
rem Duplo clique aqui. Opcoes: -Recursos "pasta do REAPER portatil"  -SemConfig  -NaoAbrir
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0instalar-windows.ps1" %*
echo.
pause
