#!/usr/bin/env bash
# Copyright (C) 2026 Assis Dantas
# SPDX-License-Identifier: LGPL-3.0-or-later WITH LGPL-3.0-linking-exception
#
# Compila tudo e executa os testes. É o que a integração contínua executa.
#
#   tests/run.sh [opções do lazbuild]
#
# LAZBUILD indica o lazbuild, se ele não estiver no PATH. No Windows, use o Git
# Bash. No Linux sem tela, é preciso o xvfb-run.
set -u
cd "$(dirname "$0")/.."

lazbuild=${LAZBUILD:-lazbuild}
results=test-results
mkdir -p "$results"
rm -f "$results"/*.txt "$results"/*.log
failed=0

for project in lazautoupdate.lpk tests/lazupdatetests.lpi tests/installflow.lpi \
  tools/lazupdatetool.lpi demo/demo.lpi demo/demoserver.lpi; do
  log="$results/$(basename "$project").log"
  if "$lazbuild" -B "$@" "$project" > "$log" 2>&1; then
    echo "compilou  $project"
  else
    echo "FALHOU    $project"
    grep -aE '(Error|Fatal):' "$log"
    failed=1
  fi
done
[ "$failed" = 0 ] || exit 1

screen=
if [ "$(uname -s)" = Linux ] && [ -z "${DISPLAY:-}" ]; then
  screen="xvfb-run -a"
fi

# Vale o executável recém-compilado, se houver de mais de uma plataforma
newest() {
  ls -t "$1"-*-win*.exe "$1"-*-linux 2> /dev/null | head -n 1
}

# "Heap dump": o heaptrc só informa os vazamentos no final da saída
output="$results/testes.txt"
$screen "$(newest tests/lazupdatetests)" > "$output" 2>&1 || failed=1
grep -aE 'N:[0-9]|Failed:|Error:|Message:|unfreed' "$output"
grep -aq '^0 unfreed memory blocks' "$output" || { echo 'FALHOU    memória'; failed=1; }

output="$results/installflow.txt"
"$(newest tests/installflow)" > "$output" 2>&1 || failed=1
grep -avE '^ *\$|eap|memory|Should|^True|Call trace|^ *$' "$output"

[ "$failed" = 0 ] && echo 'Tudo certo' || echo 'Há falhas'
exit "$failed"
