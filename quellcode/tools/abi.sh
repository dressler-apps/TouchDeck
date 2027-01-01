#!/bin/bash
# Prüft, dass TouchDeckKit nichts verliert, was gebaute Plugins brauchen: Jedes Symbol aus Kit/abi.txt
# muss noch da sein. „tools/abi.sh --neu“ übernimmt den Stand, nur zusammen mit einem höheren „mindestens“.
set -euo pipefail
cd "$(dirname "$0")/.."
LIB="$(swift build -c release --show-bin-path)/libTouchDeckKit.dylib"
JETZT=$(nm -gUj "$LIB" | grep TouchDeckKit | LC_ALL=C sort -u)
if [[ "${1:-}" == "--neu" || ! -f Kit/abi.txt ]]; then
  printf '%s\n' "$JETZT" > Kit/abi.txt
  echo "Kit/abi.txt: $(wc -l < Kit/abi.txt | tr -d ' ') Symbole"
  exit 0
fi
FEHLT=$(LC_ALL=C comm -23 Kit/abi.txt <(printf '%s\n' "$JETZT"))
if [[ -n "$FEHLT" ]]; then
  echo "❌ TouchDeckKit hat Symbole verloren; gebaute Plugins würden nicht mehr laufen:"
  printf '%s\n' "$FEHLT" | xcrun swift-demangle | head -20
  exit 1
fi
