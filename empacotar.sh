#!/bin/bash
# Gera dist/mi-playback-manager-v<versão>.zip para instalar em outra máquina (Mac ou Windows).
# Sai do último commit (git archive): nomes com acento em UTF-8 e o .command executável.
# Arquivos de desenvolvimento (testes, CLAUDE.md) ficam fora (ver .gitattributes).
set -euo pipefail
cd "$(dirname "$0")"

VERSAO="$(sed -n 's/^-- @version //p' "MI Playback Manager.lua" | head -1)"
if [ -n "$(git status --porcelain)" ]; then
  echo "Atenção: há mudanças sem commit. O zip sai do último commit, sem elas."
fi
mkdir -p dist
SAIDA="dist/mi-playback-manager-v$VERSAO.zip"
rm -f "$SAIDA"
git archive --format=zip --prefix="mi-playback-manager/" -o "$SAIDA" HEAD
echo "Gerado: $SAIDA ($(unzip -l "$SAIDA" | tail -1 | awk '{print $2}') arquivos)"
