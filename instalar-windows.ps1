# MI Playback Manager — instalação e configuração no Windows.
#
# Dê duplo clique em instalar-windows.bat (ele chama este script).
#   1. copia a extensão para a pasta Scripts do REAPER;
#   2. com o REAPER fechado, ajusta as preferências que o show precisa (com backup do reaper.ini);
#   3. confere ReaImGui / ReaPack / SWS;
#   4. abre o REAPER rodando "Instalar no REAPER.lua" (registra as ações e mostra o resumo).
#
# Opções (pelo .bat ou pelo PowerShell):
#   -Recursos <pasta>   pasta de recursos do REAPER (padrão: %APPDATA%\REAPER; REAPER portátil: a pasta dele)
#   -Reaper <reaper.exe> onde está o REAPER (padrão: procura nos lugares de sempre)
#   -SemConfig          não mexe nas preferências do REAPER
#   -NaoAbrir           não abre o REAPER no fim

param(
  [string]$Recursos = '',
  [string]$Reaper = '',
  [switch]$SemConfig,
  [switch]$NaoAbrir
)

$ErrorActionPreference = 'Stop'
$Nome = 'MI Playback Manager'
$Origem = $PSScriptRoot
$Configurar = -not $SemConfig

function Titulo($t) { Write-Host ''; Write-Host $t -ForegroundColor White }
function Ok($t)     { Write-Host "  [ok] $t" -ForegroundColor Green }
function Aviso($t)  { Write-Host "  [!]  $t" -ForegroundColor Yellow }
function Erro($t)   { Write-Host "  [x]  $t" -ForegroundColor Red }

Write-Host "$Nome - instalação (Windows)" -ForegroundColor White

# --- 1. conferências --------------------------------------------------------------------

Titulo '1. Conferindo'
$principal = Join-Path $Origem 'MI Playback Manager.lua'
if (-not (Test-Path -LiteralPath $principal) -or -not (Test-Path -LiteralPath (Join-Path $Origem 'lib'))) {
  Erro "Este instalador precisa estar dentro da pasta da extensão (com 'MI Playback Manager.lua' e 'lib')."
  exit 1
}
$versao = (Select-String -LiteralPath $principal -Pattern '^-- @version (.+)$' | Select-Object -First 1).Matches.Groups[1].Value
Ok "Extensão versão $versao em: $Origem"

if (-not $Recursos) { $Recursos = Join-Path $env:APPDATA 'REAPER' }
$ini = Join-Path $Recursos 'reaper.ini'
if (-not (Test-Path -LiteralPath $ini)) {
  Erro "Não achei $ini."
  Write-Host '    Abra o REAPER uma vez (para ele criar a pasta de recursos), feche e rode este instalador de novo.'
  Write-Host '    REAPER portátil? Rode: instalar-windows.bat -Recursos "C:\caminho\do\REAPER portátil"'
  exit 1
}
Ok "Pasta de recursos: $Recursos"

# acha o reaper.exe
if (-not $Reaper) {
  $candidatos = @()
  $candidatos += (Join-Path $Recursos 'reaper.exe')               # REAPER portátil
  try {
    $reg = Get-Item -LiteralPath 'HKLM:\SOFTWARE\REAPER' -ErrorAction Stop
    $dirReg = $reg.GetValue('')
    if ($dirReg) { $candidatos += (Join-Path $dirReg 'reaper.exe') }
  } catch { }
  if ($env:ProgramFiles) {
    $candidatos += (Join-Path $env:ProgramFiles 'REAPER (x64)\reaper.exe')
    $candidatos += (Join-Path $env:ProgramFiles 'REAPER\reaper.exe')
  }
  if (${env:ProgramFiles(x86)}) { $candidatos += (Join-Path ${env:ProgramFiles(x86)} 'REAPER\reaper.exe') }
  foreach ($c in $candidatos) { if ($c -and (Test-Path -LiteralPath $c)) { $Reaper = $c; break } }
}
if ($Reaper -and (Test-Path -LiteralPath $Reaper)) {
  Ok "REAPER: $Reaper"
} else {
  Erro 'Não achei o reaper.exe. Instale em https://www.reaper.fm (ou use -Reaper "C:\...\reaper.exe").'
  exit 1
}

function ReaperAberto { [bool](Get-Process -Name 'reaper' -ErrorAction SilentlyContinue) }

if ($Configurar -and (ReaperAberto)) {
  Aviso 'O REAPER está aberto. Para ajustar as preferências ele precisa estar fechado'
  Write-Host '    (o REAPER regrava as preferências ao fechar).'
  while (ReaperAberto) {
    $r = Read-Host '    Salve o projeto, feche o REAPER e aperte Enter (ou digite p para pular as preferências)'
    if ($r -eq 'p' -or $r -eq 'P') { $Configurar = $false; break }
  }
  if (-not $Configurar) {
    Aviso 'Preferências puladas: o REAPER vai oferecer ajustar (precisa do SWS) ou a checagem da janela avisa.'
  }
}

# --- 2. copiar ------------------------------------------------------------------------------

Titulo '2. Copiando a extensão'
$dest = Join-Path $Recursos ("Scripts\" + $Nome)
$origemReal = (Resolve-Path -LiteralPath $Origem).Path.TrimEnd('\')
$destReal = if (Test-Path -LiteralPath $dest) { (Resolve-Path -LiteralPath $dest).Path.TrimEnd('\') } else { '' }
if ($origemReal -ieq $destReal) {
  Ok 'Já está rodando da pasta instalada; nada a copiar.'
} else {
  # /MIR espelha (tira arquivos de versões antigas); códigos < 8 do robocopy são sucesso
  & robocopy $Origem $dest /MIR /XD .git dist /XF .DS_Store resultado.txt /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { Erro "Falhou ao copiar para $dest (robocopy $LASTEXITCODE)"; exit 1 }
  Ok "Copiado para: $dest"
}

# --- 3. preferências ---------------------------------------------------------------------------

Titulo '3. Preferências do REAPER'
if ($Configurar) {
  # Latin-1 lê e grava byte a byte: nada no reaper.ini muda além das três chaves.
  $enc = [System.Text.Encoding]::GetEncoding(28591)
  $linhas = [System.IO.File]::ReadAllLines($ini, $enc)
  $quero = @('stopendofloop', 'smoothseek', 'audiocloseinactive')
  function Ajusta([string]$k, [string]$v) {
    switch ($k) {
      'stopendofloop'      { return '1' }
      'audiocloseinactive' { return '0' }
      'smoothseek'         { $n = 0; [void][int]::TryParse($v, [ref]$n); return [string]($n -bor 3) }
    }
    return $v
  }
  $saida = New-Object System.Collections.Generic.List[string]
  $visto = @{}
  $mudadas = @(); $criadas = @()
  $secao = ''
  function FechaSecao {
    if ($secao -eq 'REAPER') {
      foreach ($k in $quero) {
        if (-not $visto.ContainsKey($k)) { $saida.Add("$k=" + (Ajusta $k '0')); $script:criadas += $k; $visto[$k] = $true }
      }
    }
  }
  foreach ($l in $linhas) {
    if ($l.StartsWith('[')) {
      FechaSecao
      $secao = $l.Substring(1, [Math]::Max(0, $l.IndexOf(']') - 1))
      $saida.Add($l); continue
    }
    $i = $l.IndexOf('=')
    if ($secao -eq 'REAPER' -and $i -gt 0) {
      $k = $l.Substring(0, $i)
      if ($quero -contains $k) {
        $v = $l.Substring($i + 1)
        $n = Ajusta $k $v
        if ($n -ne $v) { $mudadas += "$k($v->$n)" }
        $visto[$k] = $true
        $saida.Add("$k=$n"); continue
      }
    }
    $saida.Add($l)
  }
  FechaSecao
  if ($mudadas.Count -eq 0 -and $criadas.Count -eq 0) {
    Ok 'Já estava tudo certo (stopendofloop, smoothseek, audiocloseinactive).'
  } else {
    $backup = "$ini.antes-mi-playback-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
    $n = 1; while (Test-Path -LiteralPath $backup) { $backup = "$ini.antes-mi-playback-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + "-$n"; $n++ }
    Copy-Item -LiteralPath $ini -Destination $backup
    [System.IO.File]::WriteAllLines($ini, $saida, $enc)
    if ($mudadas.Count) { Ok ('Ajustado: ' + ($mudadas -join ' ')) }
    if ($criadas.Count) { Ok ('Criado: ' + ($criadas -join ' ')) }
    Ok "Backup do reaper.ini anterior: $backup"
  }
} else {
  Aviso 'Pulado.'
}

# --- 4. dependências ------------------------------------------------------------------------------

Titulo '4. Extensões'
$plug = Join-Path $Recursos 'UserPlugins'
function Tem($padrao) { [bool](Get-ChildItem -Path $plug -Filter $padrao -ErrorAction SilentlyContinue) }
if (Tem 'reaper_imgui*.dll') { Ok 'ReaImGui' }
else { Erro 'ReaImGui não instalado (obrigatório). O REAPER vai abrir o ReaPack para você instalar.' }
if (Tem 'reaper_reapack*.dll') { Ok 'ReaPack' }
else { Aviso "ReaPack não instalado: baixe em https://reapack.com e coloque em $plug" }
if (Tem 'reaper_sws*.dll') { Ok 'SWS (opcional)' }
else { Aviso 'SWS não instalado (opcional): https://www.sws-extension.org' }

# --- 5. abrir o REAPER ------------------------------------------------------------------------------

Titulo '5. Registrando no REAPER'
$instalador = Join-Path $dest 'Instalar no REAPER.lua'
if ($NaoAbrir) {
  Aviso "Pulado (-NaoAbrir). No REAPER: Actions > New action > Load ReaScript > `"$instalador`"."
} elseif (ReaperAberto) {
  Start-Process -FilePath $Reaper -ArgumentList @('-nonewinst', "`"$instalador`"")
  Ok 'Mandei o REAPER aberto rodar o instalador. Responda as janelas que ele mostrar.'
} else {
  Start-Process -FilePath $Reaper -ArgumentList @("`"$instalador`"")
  Ok 'Abrindo o REAPER com o instalador. Responda as janelas que ele mostrar.'
}

Titulo 'Pronto.'
Write-Host '  No REAPER, procure "MI Playback" na lista de ações (Actions) para abrir a janela.'
Write-Host '  Passo a passo completo: INSTALAR-WINDOWS.md'
exit 0
