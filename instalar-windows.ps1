# MI Playback Manager: instalação no Windows. Instala ou atualiza, sem internet e sem perguntas.
#
# Dê duplo clique no .bat (ele chama este script).
#   1. espera o REAPER ser fechado;
#   2. copia a extensão para a pasta Scripts do REAPER;
#   3. instala o ReaImGui que vem no pacote, se ainda não houver um;
#   4. ajusta as três preferências que o show precisa (com backup do reaper.ini);
#   5. abre o REAPER rodando "Instalar no REAPER.lua", que registra as ações e abre a janela.
#
# Opções (pelo .bat ou pelo PowerShell):
#   -Recursos <pasta>    pasta de recursos do REAPER (padrão: %APPDATA%\REAPER; REAPER portátil: a pasta dele)
#   -Reaper <reaper.exe> onde está o REAPER (padrão: procura nos lugares de sempre)
#   -NaoAbrir            não abre o REAPER no fim

param(
  [string]$Recursos = '',
  [string]$Reaper = '',
  [switch]$NaoAbrir
)

$ErrorActionPreference = 'Stop'
$Nome = 'MI Playback Manager'
$Origem = $PSScriptRoot

function Ok($t)    { Write-Host "  [ok] $t" -ForegroundColor Green }
function Aviso($t) { Write-Host "  [!]  $t" -ForegroundColor Yellow }
function Parar($t, $ajuda) {
  Write-Host ''
  Write-Host "  [x] $t" -ForegroundColor Red
  foreach ($l in $ajuda) { Write-Host "      $l" }
  exit 1
}
trap {
  Write-Host ''
  Write-Host "  [x] A instalação parou: $($_.Exception.Message)" -ForegroundColor Red
  Write-Host '      Tire uma foto desta janela e mande para quem enviou o pacote.'
  exit 1
}

$principal = Join-Path $Origem 'MI Playback Manager.lua'
if (-not (Test-Path -LiteralPath $principal) -or -not (Test-Path -LiteralPath (Join-Path $Origem 'lib'))) {
  Parar 'Faltam arquivos do pacote.' 'Extraia o zip de novo e rode o instalador de dentro da pasta que aparecer.'
}
$versao = (Select-String -LiteralPath $principal -Pattern '^-- @version (.+)$' | Select-Object -First 1).Matches.Groups[1].Value
Write-Host ''
Write-Host "$Nome $versao" -ForegroundColor White
Write-Host ''

# --- REAPER -----------------------------------------------------------------------------

$padrao = -not $Recursos
if ($padrao) { $Recursos = Join-Path $env:APPDATA 'REAPER' }
if (-not $Reaper) {
  $candidatos = @()
  if (-not $padrao) { $candidatos += (Join-Path $Recursos 'reaper.exe') }     # REAPER portátil
  try {
    $dirReg = (Get-Item -LiteralPath 'HKLM:\SOFTWARE\REAPER' -ErrorAction Stop).GetValue('')
    if ($dirReg) { $candidatos += (Join-Path $dirReg 'reaper.exe') }
  } catch { }
  if ($env:ProgramFiles) {
    $candidatos += (Join-Path $env:ProgramFiles 'REAPER (x64)\reaper.exe')
    $candidatos += (Join-Path $env:ProgramFiles 'REAPER\reaper.exe')
  }
  if (${env:ProgramFiles(x86)}) { $candidatos += (Join-Path ${env:ProgramFiles(x86)} 'REAPER\reaper.exe') }
  foreach ($c in $candidatos) { if ($c -and (Test-Path -LiteralPath $c)) { $Reaper = $c; break } }
}
if (-not $Reaper -or -not (Test-Path -LiteralPath $Reaper)) {
  Start-Process 'https://www.reaper.fm/download.php'
  Parar 'O REAPER não está instalado.' 'Baixe em reaper.fm/download.php (Windows 64-bit), instale e rode este instalador de novo.'
}
$vReaper = (Get-Item -LiteralPath $Reaper).VersionInfo
if ($vReaper.FileMajorPart -gt 0 -and $vReaper.FileMajorPart -lt 7) {
  Parar "O REAPER deste computador é o $($vReaper.FileMajorPart). Precisa ser o 7 ou mais novo." 'Atualize em reaper.fm/download.php e rode este instalador de novo.'
}

# 0x8664 = programa de 64 bits; o ReaImGui do pacote é de 64 bits
$f = [System.IO.File]::OpenRead($Reaper)
try {
  $leitor = New-Object System.IO.BinaryReader($f)
  $f.Position = 0x3C
  $f.Position = $leitor.ReadInt32() + 4
  $maquina = $leitor.ReadUInt16()
} finally { $f.Dispose() }
if ($maquina -ne 0x8664) {
  Parar 'Este REAPER não é o de 64 bits (x64).' 'Instale o "Windows 64-bit" de reaper.fm/download.php e rode este instalador de novo.'
}

function ReaperAberto { [bool](Get-Process -Name 'reaper' -ErrorAction SilentlyContinue) }
if (ReaperAberto) {
  Aviso 'Salve o projeto e feche o REAPER. A instalação continua sozinha.'
  while (ReaperAberto) { Start-Sleep -Seconds 1 }
  Start-Sleep -Seconds 1        # ele grava as preferências ao sair
}
Ok 'REAPER encontrado'

# --- extensão ------------------------------------------------------------------------------

$scripts = Join-Path $Recursos 'Scripts'
$plug = Join-Path $Recursos 'UserPlugins'
New-Item -ItemType Directory -Force -Path $scripts, $plug | Out-Null
$dest = Join-Path $scripts $Nome
$destReal = if (Test-Path -LiteralPath $dest) { (Resolve-Path -LiteralPath $dest).Path } else { '' }
if ((Resolve-Path -LiteralPath $Origem).Path -ne $destReal) {
  # copia ao lado e só depois troca: se a cópia falhar, a versão instalada continua inteira
  $nova = "$dest.nova"
  if (Test-Path -LiteralPath $nova) { Remove-Item -LiteralPath $nova -Recurse -Force }
  New-Item -ItemType Directory -Path $nova | Out-Null
  Get-ChildItem -LiteralPath $Origem -Force |
    Where-Object { @('.git', '.DS_Store', 'dist', 'extensoes', 'testes') -notcontains $_.Name } |
    ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $nova -Recurse -Force }
  if ($destReal) { Remove-Item -LiteralPath $dest -Recurse -Force }
  Move-Item -LiteralPath $nova -Destination $dest
}
Ok 'Extensão copiada'

# --- ReaImGui --------------------------------------------------------------------------------

$ext = Join-Path $Origem 'extensoes'
$api = Join-Path $scripts 'ReaTeam Extensions\API'      # onde o ReaImGui procura o imgui.lua
if (Get-ChildItem -Path $plug -Filter 'reaper_imgui*.dll' -ErrorAction SilentlyContinue) {
  Ok 'ReaImGui já estava instalado'
} else {
  $dll = 'reaper_imgui-x64.dll'
  $deDll = Join-Path $ext $dll
  $certo = Get-Content -LiteralPath (Join-Path $ext 'SHA256SUMS') | Where-Object { $_.EndsWith(" $dll") } | ForEach-Object { $_.Split(' ')[0] }
  if (-not (Test-Path -LiteralPath $deDll) -or (Get-FileHash -LiteralPath $deDll -Algorithm SHA256).Hash -ne $certo) {
    Parar 'O arquivo do ReaImGui falta ou está danificado.' 'Baixe o pacote de novo.'
  }
  Copy-Item -LiteralPath $deDll -Destination $plug
  Ok 'ReaImGui instalado'
}
if (-not (Test-Path -LiteralPath (Join-Path $api 'imgui.lua'))) {
  New-Item -ItemType Directory -Force -Path $api | Out-Null
  Copy-Item -LiteralPath (Join-Path $ext 'imgui.lua') -Destination $api
}

# --- preferências ------------------------------------------------------------------------------

$ini = Join-Path $Recursos 'reaper.ini'
if (-not (Test-Path -LiteralPath $ini)) {
  # REAPER nunca aberto: ele completa o resto na primeira vez
  [System.IO.File]::WriteAllText($ini, "[REAPER]`r`nstopendofloop=1`r`nsmoothseek=3`r`naudiocloseinactive=0`r`n", [System.Text.Encoding]::ASCII)
  Ok 'Preferências do show ajustadas'
} else {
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
    Ok 'Preferências do show já estavam certas'
  } else {
    # backup só quando muda algo, com nome que nunca sobrescreve um backup anterior
    $base = "$ini.antes-mi-playback-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
    $backup = $base
    $n = 1; while (Test-Path -LiteralPath $backup) { $backup = "$base-$n"; $n++ }
    Copy-Item -LiteralPath $ini -Destination $backup
    [System.IO.File]::WriteAllLines($ini, $saida, $enc)
    Ok "Preferências do show ajustadas (cópia da anterior: $(Split-Path -Leaf $backup))"
  }
}

# --- abrir o REAPER ------------------------------------------------------------------------------

$instalador = Join-Path $dest 'Instalar no REAPER.lua'
Write-Host ''
if ($NaoAbrir) {
  Write-Host "Pronto. No REAPER, rode uma vez: $instalador" -ForegroundColor White
} else {
  Start-Process -FilePath $Reaper -ArgumentList "`"$instalador`""
  Write-Host 'Pronto. O REAPER está abrindo com o MI Playback Manager.' -ForegroundColor White
}
exit 0
