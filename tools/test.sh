#!/usr/bin/env bash
# Lance tous les tests Lune (dev/tests/*.test.luau) depuis la racine du dépôt, plusieurs à la fois
# (TESTS=n, 4 par défaut), et affiche le bilan de chacun ; tout le détail de ceux qui échouent.
cd "$(dirname "$0")/.."
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT
export logs
ls dev/tests/*.test.luau | xargs -P "${TESTS:-4}" -I{} sh -c '
  log="$logs/$(basename {}).log"
  if lune run {} >"$log" 2>&1; then
    tail -n1 "$log"
  else
    echo "ÉCHEC : {}"; cat "$log"; exit 1
  fi'
