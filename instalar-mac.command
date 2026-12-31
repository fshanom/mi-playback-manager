#!/bin/bash
# MI Playback Manager: instalação no Mac. Instala ou atualiza, sem internet e sem perguntas.
#
# Duplo clique neste arquivo (ou, no Terminal: bash instalar-mac.command).
#   1. espera o REAPER ser fechado;
#   2. copia a extensão para a pasta Scripts do REAPER;
#   3. instala o ReaImGui que vem no pacote, se ainda não houver um;
#   4. ajusta as três preferências que o show precisa (com backup do reaper.ini);
#   5. abre o REAPER rodando "Instalar no REAPER.lua", que registra as ações e abre a janela.
#
# Opções:
#   --recursos <pasta>  pasta de recursos do REAPER (padrão: ~/Library/Application Support/REAPER)
#   --app <REAPER.app>  onde está o REAPER (padrão: procura em Aplicativos)
#   --nao-abrir         não abre o REAPER no fim

set -u
export LC_ALL=C

NOME="MI Playback Manager"
AQUI="$(cd "$(dirname "$0")" && pwd)"
PADRAO="$HOME/Library/Application Support/REAPER"
RECURSOS="$PADRAO"
APP=""
ABRIR=1

while [ $# -gt 0 ]; do
  case "$1" in
    --recursos) RECURSOS="$2"; shift 2 ;;
    --app) APP="$2"; shift 2 ;;
    --nao-abrir) ABRIR=0; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "Opção desconhecida: $1"; exit 2 ;;
  esac
done

ok()    { printf '  \033[32m✓\033[0m %s\n' "$1"; }
aviso() { printf '  \033[33m!\033[0m %s\n' "$1"; }
fim() {
  echo
  if [ -t 0 ]; then read -r -p "Aperte Enter e feche esta janela. " _; fi
  exit "$1"
}
parar() {
  printf '\n  \033[31m✗ %s\033[0m\n' "$1"; shift
  for l in "$@"; do echo "    $l"; done
  fim 1
}

# No pacote, a extensão fica em "arquivos", ao lado deste instalador.
ORIGEM="$AQUI"
[ -f "$AQUI/arquivos/MI Playback Manager.lua" ] && ORIGEM="$AQUI/arquivos"
[ -f "$ORIGEM/MI Playback Manager.lua" ] && [ -d "$ORIGEM/lib" ] ||
  parar "Faltam arquivos do pacote." "Abra o zip de novo e rode o instalador de dentro da pasta que aparecer."
VERSAO="$(sed -n 's/^-- @version //p' "$ORIGEM/MI Playback Manager.lua" | head -1)"
printf '\n\033[1m%s %s\033[0m\n\n' "$NOME" "$VERSAO"

# --- REAPER ---------------------------------------------------------------------------

if [ -z "$APP" ]; then
  for c in "/Applications/REAPER.app" "$HOME/Applications/REAPER.app"; do
    [ -d "$c" ] && APP="$c" && break
  done
  [ -n "$APP" ] || APP="$(mdfind "kMDItemCFBundleIdentifier == 'com.cockos.reaper'" 2>/dev/null | head -1)"
fi
if [ -z "$APP" ] || [ ! -d "$APP" ]; then
  [ -t 0 ] && open "https://www.reaper.fm/download.php"
  parar "O REAPER não está instalado." "Baixe em reaper.fm/download.php, arraste para Aplicativos e rode este instalador de novo."
fi
V_REAPER="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null)"
case "${V_REAPER%%.*}" in
  ''|*[!0-9]*) ;;
  *) [ "${V_REAPER%%.*}" -ge 7 ] ||
       parar "O REAPER deste Mac é o ${V_REAPER%%_*}. Precisa ser o 7 ou mais novo." "Atualize em reaper.fm/download.php e rode este instalador de novo." ;;
esac

# Quem desenvolve roda a extensão de outra pasta: instalar aqui deixaria as ações em dobro.
DEST="$RECURSOS/Scripts/$NOME"
if grep -F '/MI Playback Manager.lua"' "$RECURSOS/reaper-kb.ini" 2>/dev/null | grep -qvF "$NOME/MI Playback Manager.lua"; then
  parar "Este REAPER já usa o MI Playback Manager de outra pasta. Nada foi mudado." \
    "Para instalar aqui, tire antes as ações MI Playback da lista (Actions)."
fi

reaper_aberto() {
  [ -n "${MI_PM_IGNORAR_ABERTO:-}" ] && return 1
  pgrep -x REAPER >/dev/null 2>&1
}
if reaper_aberto; then
  aviso "Salve o projeto e feche o REAPER (⌘Q). A instalação continua sozinha."
  while reaper_aberto; do sleep 1; done
  sleep 1        # ele grava as preferências ao sair
fi
ok "REAPER ${V_REAPER%%_*}"

# --- extensão ---------------------------------------------------------------------------

mkdir -p "$RECURSOS/Scripts" "$RECURSOS/UserPlugins" || parar "Não consegui escrever em $RECURSOS"
if [ "$ORIGEM" != "$DEST" ]; then
  # copia ao lado e só depois troca: se a cópia falhar, a versão instalada continua inteira
  rm -rf "$DEST.nova"
  rsync -a --exclude '.git' --exclude '.DS_Store' --exclude 'dist' --exclude 'extensoes' --exclude 'testes' \
    "$ORIGEM/" "$DEST.nova/" || { rm -rf "$DEST.nova"; parar "Falhou ao copiar para $DEST"; }
  rm -rf "$DEST" && mv "$DEST.nova" "$DEST" || parar "Falhou ao copiar para $DEST"
fi
ok "Extensão copiada"

# --- ReaImGui -----------------------------------------------------------------------------

PLUG="$RECURSOS/UserPlugins"
API="$RECURSOS/Scripts/ReaTeam Extensions/API"     # onde o ReaImGui procura o imgui.lua
EXT="$ORIGEM/extensoes"
if ls "$PLUG"/reaper_imgui*.dylib >/dev/null 2>&1; then
  ok "ReaImGui já estava instalado"
else
  ARQ=x86_64
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ] && file "$APP/Contents/MacOS/REAPER" | grep -q arm64; then ARQ=arm64; fi
  LIBI="reaper_imgui-$ARQ.dylib"
  [ -f "$EXT/$LIBI" ] || parar "Falta o ReaImGui no pacote ($LIBI)."
  # só o arquivo oficial, conferido, perde a marca de "baixado da internet" (senão o Mac não deixa o REAPER abrir)
  (cd "$EXT" && grep -F " $LIBI" SHA256SUMS | shasum -a 256 -c - >/dev/null 2>&1) ||
    parar "O arquivo do ReaImGui está danificado." "Baixe o pacote de novo."
  cp "$EXT/$LIBI" "$PLUG/$LIBI" || parar "Falhou ao copiar o ReaImGui."
  xattr -d com.apple.quarantine "$PLUG/$LIBI" 2>/dev/null
  ok "ReaImGui instalado"
fi
if [ ! -f "$API/imgui.lua" ] && [ -f "$EXT/imgui.lua" ]; then
  mkdir -p "$API" && cp "$EXT/imgui.lua" "$API/imgui.lua" || parar "Falhou ao copiar o ReaImGui."
fi

# --- preferências ---------------------------------------------------------------------------

INI="$RECURSOS/reaper.ini"
if [ ! -f "$INI" ]; then
  # REAPER nunca aberto: ele completa o resto na primeira vez
  printf '[REAPER]\nstopendofloop=1\nsmoothseek=3\naudiocloseinactive=0\n' > "$INI" || parar "Não consegui criar $INI"
  ok "Preferências do show ajustadas"
else
  TMP="$(mktemp)"
  # Só mexe na seção [REAPER]. smoothseek: liga os dois bits de baixo (ligado + fim da região),
  # sem mexer nos outros. Chave ausente é criada no fim da seção [REAPER].
  awk '
    function ajusta(k, v) {
      if (k == "stopendofloop") return "1"
      if (k == "audiocloseinactive") return "0"
      if (k == "smoothseek") { v = v + 0; return (v - v % 4 + 3) "" }
      return v
    }
    BEGIN { quero["stopendofloop"]; quero["smoothseek"]; quero["audiocloseinactive"] }
    /^\[/ {
      if (tolower(sec) == "reaper") for (k in quero) if (!(k in visto)) { print k "=" ajusta(k, "0"); criadas = criadas " " k }
      sec = substr($0, 2, index($0, "]") - 2)
      print; next
    }
    tolower(sec) == "reaper" && index($0, "=") > 0 {
      k = substr($0, 1, index($0, "=") - 1); k = tolower(k)
      if (k in quero) {
        v = substr($0, index($0, "=") + 1)
        n = ajusta(k, v)
        if (n != v) mudadas = mudadas " " k "(" v "->" n ")"
        visto[k] = 1
        print k "=" n; next
      }
    }
    { print }
    END {
      if (tolower(sec) == "reaper") for (k in quero) if (!(k in visto)) { print k "=" ajusta(k, "0"); criadas = criadas " " k }
      printf "%s|%s\n", mudadas, criadas > "/dev/stderr"
    }
  ' "$INI" > "$TMP" 2> "$TMP.log"
  if [ $? -ne 0 ] || [ ! -s "$TMP" ]; then
    aviso "Não consegui ajustar o reaper.ini (nada foi alterado)."
    rm -f "$TMP" "$TMP.log"
  else
    if [ "$(cat "$TMP.log")" = "|" ]; then
      ok "Preferências do show já estavam certas"
    else
      # backup só quando muda algo, com nome que nunca sobrescreve um backup anterior
      BASE="$INI.antes-mi-playback-$(date +%Y%m%d-%H%M%S)"; BACKUP="$BASE"
      n=1; while [ -e "$BACKUP" ]; do BACKUP="$BASE-$n"; n=$((n + 1)); done
      if cp -p "$INI" "$BACKUP"; then
        cat "$TMP" > "$INI"
        ok "Preferências do show ajustadas (cópia da anterior: $(basename "$BACKUP"))"
      else
        aviso "Não consegui guardar uma cópia do reaper.ini: preferências não mudadas."
      fi
    fi
    rm -f "$TMP" "$TMP.log"
  fi
fi

# --- abrir o REAPER ----------------------------------------------------------------------------

INSTALADOR="$DEST/Instalar no REAPER.lua"
if [ "$ABRIR" = 1 ]; then
  if [ "$RECURSOS" = "$PADRAO" ]; then open -a "$APP" --args "$INSTALADOR"
  else open -n -a "$APP" --args -newinst -cfgfile "$INI" "$INSTALADOR"; fi
  printf '\n\033[1mPronto.\033[0m O REAPER está abrindo com o MI Playback Manager.\n'
else
  printf '\n\033[1mPronto.\033[0m No REAPER, rode uma vez: %s\n' "$INSTALADOR"
fi
fim 0
