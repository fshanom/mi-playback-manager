@echo off
rem MI Playback Manager - instalacao no Windows. Duplo clique aqui.
rem Opcoes: -Recursos "pasta do REAPER portatil"  -Reaper "C:\...\reaper.exe"  -NaoAbrir
set "MI=%~dp0arquivos\instalar-windows.ps1"
if not exist "%MI%" set "MI=%~dp0instalar-windows.ps1"
if not exist "%MI%" (
  echo.
  echo   O zip ainda nao foi extraido.
  echo   Feche esta janela, clique no zip com o botao direito e escolha "Extrair tudo".
  echo   Depois rode este arquivo de dentro da pasta que aparecer.
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%MI%" %*
echo.
pause
