#!/bin/bash
# Gera "dist/MI Playback Manager v<versão>.zip": o pacote que instala no Mac e no Windows.
#
#   ./empacotar.sh [arquivo...]
#
# O código sai do último commit. Os arquivos passados vão como estão na pasta, mesmo sem commit.
# Dentro do zip: os dois guias em PDF, um instalador por sistema e a pasta "arquivos" com o resto.
# Os PDFs saem de documentos/gerar.sh. Arquivos de desenvolvimento ficam fora (ver .gitattributes).
set -euo pipefail
cd "$(dirname "$0")"

# O ReaImGui que vai no pacote: baixa do endereço oficial se faltar, e sempre confere.
OFICIAL="https://github.com/cfillion/reaimgui/releases/download/v0.9.3.3"
for f in reaper_imgui-arm64.dylib reaper_imgui-x86_64.dylib reaper_imgui-x64.dll; do
  [ -f "extensoes/$f" ] || curl -fL -o "extensoes/$f" "$OFICIAL/$f"
done
(cd extensoes && shasum -a 256 -c SHA256SUMS)

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
git archive --worktree-attributes HEAD | tar -x -C "$TMP"
for f in "$@"; do mkdir -p "$TMP/$(dirname "$f")"; cp -p "$f" "$TMP/$f"; done
mkdir -p "$TMP/extensoes"
cp extensoes/* "$TMP/extensoes/"
{ git status --porcelain | grep -v '^??' || true; } | cut -c4- | sed 's/^"//; s/"$//' | while read -r f; do
  cmp -s "$f" "$TMP/$f" || case "$(git check-attr export-ignore -- "$f")" in *": set") ;; *) echo "Fora do pacote (sem commit): $f" ;; esac
done

VERSAO="$(sed -n 's/^-- @version //p' "$TMP/MI Playback Manager.lua" | head -1)"
mkdir -p dist
SAIDA="dist/MI Playback Manager v$VERSAO.zip"
python3 - "$TMP" "$SAIDA" "MI Playback Manager v$VERSAO" <<'PY'
import os, sys, unicodedata, zipfile
origem, saida, raiz = sys.argv[1:]
topo = {'instalar-mac.command': 'Instalar no Mac.command', 'instalar-windows.bat': 'Instalar no Windows.bat'}
entradas = [('documentos/Como instalar.pdf', '1 - Como instalar.pdf'), ('documentos/Como usar.pdf', '2 - Como usar.pdf')]
for pasta, dirs, arqs in os.walk(origem):
    dirs.sort()
    for a in sorted(arqs):
        p = os.path.join(pasta, a)
        rel = os.path.relpath(p, origem)
        if a != '.DS_Store':
            entradas.append((p, topo.get(rel, 'arquivos/' + rel)))
with zipfile.ZipFile(saida, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for p, nome in entradas:
        # nomes em UTF-8 composto (NFC) e o .command executável
        info = zipfile.ZipInfo.from_file(p, unicodedata.normalize('NFC', raiz + '/' + nome))
        info.external_attr = (0o100755 if nome.endswith('.command') else 0o100644) << 16
        info.compress_type = zipfile.ZIP_DEFLATED
        with open(p, 'rb') as f: z.writestr(info, f.read())
print(f'Gerado: {saida} ({len(entradas)} arquivos, {os.path.getsize(saida) / 1e6:.1f} MB)')
PY
