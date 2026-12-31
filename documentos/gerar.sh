#!/bin/bash
# Gera os PDFs dos guias a partir dos .html (usa o Chrome e as fontes da banda instaladas neste Mac).
set -euo pipefail
cd "$(dirname "$0")"
for g in "Como instalar" "Como usar"; do
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --disable-gpu --no-pdf-header-footer \
    --allow-file-access-from-files --user-data-dir="$(mktemp -d)" --print-to-pdf="$PWD/$g.pdf" \
    "file://$PWD/$(printf %s "$g" | sed 's/ /%20/g').html" 2>/dev/null
done
ls -l *.pdf
