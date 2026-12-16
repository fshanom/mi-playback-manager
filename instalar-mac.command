#!/bin/bash
# MI Playback Manager — instalação e configuração no Mac.
#
# Duplo clique neste arquivo (ou, no Terminal: bash instalar-mac.command).
#   1. copia a extensão para a pasta Scripts do REAPER;
#   2. com o REAPER fechado, ajusta as preferências que o show precisa (com backup do reaper.ini);
#   3. confere ReaImGui / ReaPack / SWS;
#   4. abre o REAPER rodando "Instalar no REAPER.lua" (registra as ações e mostra o resumo).
#
# Opções:
#   --recursos <pasta>  pasta de recursos do REAPER (padrão: ~/Library/Application Support/REAPER)
#   --app <REAPER.app>  onde está o REAPER (padrão: procura em /Applications)
#   --sem-config        não mexe nas preferências do REAPER
#   --nao-abrir         não abre o REAPER no fim

set -u
export LC_ALL=C

NOME="MI Playback Manager"
ORIGEM="$(cd "$(dirname "$0")" && pwd)"
RECURSOS="$HOME/Library/Application Support/REAPER"
APP=""
CONFIGURAR=1
ABRIR=1

while [ $# -gt 0 ]; do
  case "$1" in
    --recursos) RECURSOS="$2"; shift 2 ;;
    --app) APP="$2"; shift 2 ;;
    --sem-config) CONFIGURAR=0; shift ;;
    --nao-abrir) ABRIR=0; shift ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "Opção desconhecida: $1"; exit 2 ;;
  esac
done

titulo() { printf '\n\033[1m%s\033[0m\n' "$1"; }
ok()     { printf '  \033[32m✓\033[0m %s\n' "$1"; }
aviso()  { printf '  \033[33m!\033[0m %s\n' "$1"; }
erro()   { printf '  \033[31m✗\033[0m %s\n' "$1"; }
fim() {
  echo
  if [ -t 0 ]; then read -r -p "Aperte Enter para fechar esta janela. " _; fi
  exit "$1"
}

printf '\033[1m%s — instalação (Mac)\033[0m\n' "$NOME"

# --- conferências -------------------------------------------------------------------

titulo "1. Conferindo"
if [ ! -f "$ORIGEM/MI Playback Manager.lua" ] || [ ! -d "$ORIGEM/lib" ]; then
  erro "Este instalador precisa estar dentro da pasta da extensão (com 'MI Playback Manager.lua' e 'lib/')."
  fim 1
fi
VERSAO="$(sed -n 's/^-- @version //p' "$ORIGEM/MI Playback Manager.lua" | head -1)"
ok "Extensão versão ${VERSAO:-?} em: $ORIGEM"

if [ -z "$APP" ]; then
  for c in "/Applications/REAPER.app" "$HOME/Applications/REAPER.app"; do
    [ -d "$c" ] && APP="$c" && break
  done
  if [ -z "$APP" ]; then
    APP="$(mdfind "kMDItemCFBundleIdentifier == 'com.cockos.reaper'" 2>/dev/null | head -1)"
  fi
fi
if [ -n "$APP" ] && [ -d "$APP" ]; then
  ok "REAPER: $APP"
else
  erro "Não achei o REAPER. Instale em https://www.reaper.fm (ou use --app <caminho do REAPER.app>)."
  fim 1
fi

INI="$RECURSOS/reaper.ini"
if [ ! -f "$INI" ]; then
  erro "Não achei $INI."
  echo "    Abra o REAPER uma vez (para ele criar a pasta de recursos), feche e rode este instalador de novo."
  echo "    REAPER portátil? Use --recursos <pasta do REAPER portátil>."
  fim 1
fi
ok "Pasta de recursos: $RECURSOS"

reaper_aberto() {
  [ -n "${MI_PM_IGNORAR_ABERTO:-}" ] && return 1
  pgrep -x REAPER >/dev/null 2>&1
}

if [ "$CONFIGURAR" = 1 ] && reaper_aberto; then
  aviso "O REAPER está aberto. Para ajustar as preferências ele precisa estar fechado"
  echo  "    (o REAPER regrava as preferências ao fechar)."
  while reaper_aberto; do
    if [ -t 0 ]; then
      read -r -p "    Salve o projeto, feche o REAPER e aperte Enter (ou digite p para pular as preferências): " r
      if [ "$r" = "p" ] || [ "$r" = "P" ]; then CONFIGURAR=0; break; fi
    else
      CONFIGURAR=0; break
    fi
  done
  [ "$CONFIGURAR" = 0 ] && aviso "Preferências puladas: o REAPER vai oferecer ajustar (precisa do SWS) ou a checagem da janela avisa."
fi

# --- 2. copiar ----------------------------------------------------------------------

titulo "2. Copiando a extensão"
DEST="$RECURSOS/Scripts/$NOME"
if [ "$(cd "$ORIGEM" && pwd -P)" = "$( [ -d "$DEST" ] && cd "$DEST" && pwd -P)" ]; then
  ok "Já está rodando da pasta instalada; nada a copiar."
else
  mkdir -p "$DEST"
  if ! rsync -a --delete \
      --exclude '.git' --exclude '.DS_Store' --exclude 'dist' --exclude 'testes/resultado.txt' \
      "$ORIGEM/" "$DEST/"; then
    erro "Falhou ao copiar para $DEST"
    fim 1
  fi
  ok "Copiado para: $DEST"
fi
chmod +x "$DEST/instalar-mac.command" 2>/dev/null

# --- 3. preferências ------------------------------------------------------------------

titulo "3. Preferências do REAPER"
if [ "$CONFIGURAR" = 1 ]; then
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
    erro "Não consegui ajustar o reaper.ini (nada foi alterado)."
    rm -f "$TMP" "$TMP.log"
  else
    RESUMO="$(cat "$TMP.log")"
    MUDADAS="${RESUMO%%|*}"; CRIADAS="${RESUMO#*|}"
    if [ -z "$MUDADAS$CRIADAS" ]; then
      ok "Já estava tudo certo (stopendofloop, smoothseek, audiocloseinactive)."
    else
      # backup só quando muda algo, com nome que nunca sobrescreve um backup anterior
      BACKUP="$INI.antes-mi-playback-$(date +%Y%m%d-%H%M%S)"
      n=1; while [ -e "$BACKUP" ]; do BACKUP="$INI.antes-mi-playback-$(date +%Y%m%d-%H%M%S)-$n"; n=$((n + 1)); done
      cp -p "$INI" "$BACKUP" || { erro "Não consegui fazer o backup; reaper.ini não foi alterado."; rm -f "$TMP" "$TMP.log"; fim 1; }
      cat "$TMP" > "$INI"
      [ -n "$MUDADAS" ] && ok "Ajustado:$MUDADAS"
      [ -n "$CRIADAS" ] && ok "Criado:$CRIADAS"
      ok "Backup do reaper.ini anterior: $BACKUP"
    fi
    rm -f "$TMP" "$TMP.log"
  fi
else
  aviso "Pulado."
fi

# --- 4. dependências ------------------------------------------------------------------

titulo "4. Extensões"
PLUG="$RECURSOS/UserPlugins"
tem() { ls "$PLUG"/$1 >/dev/null 2>&1; }
if tem 'reaper_imgui*.dylib'; then ok "ReaImGui"
else erro "ReaImGui não instalado (obrigatório). O REAPER vai abrir o ReaPack para você instalar."; fi
if tem 'reaper_reapack*.dylib'; then ok "ReaPack"
else aviso "ReaPack não instalado: baixe em https://reapack.com e coloque em $PLUG"; fi
if tem 'reaper_sws*.dylib'; then ok "SWS (opcional)"
else aviso "SWS não instalado (opcional): https://www.sws-extension.org"; fi

# --- 5. abrir o REAPER ------------------------------------------------------------------

titulo "5. Registrando no REAPER"
INSTALADOR="$DEST/Instalar no REAPER.lua"
if [ "$ABRIR" = 0 ]; then
  aviso "Pulado (--nao-abrir). No REAPER: Actions > New action > Load ReaScript > \"$INSTALADOR\"."
elif reaper_aberto; then
  "$APP/Contents/MacOS/REAPER" -nonewinst "$INSTALADOR" >/dev/null 2>&1 &
  ok "Mandei o REAPER aberto rodar o instalador. Responda as janelas que ele mostrar."
else
  open -a "$APP" --args "$INSTALADOR"
  ok "Abrindo o REAPER com o instalador. Responda as janelas que ele mostrar."
fi

titulo "Pronto."
echo "  No REAPER, procure \"MI Playback\" na lista de ações (Actions) para abrir a janela."
echo "  Passo a passo completo: INSTALAR-MAC.md"
fim 0
