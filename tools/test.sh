#!/usr/bin/env bash
# Lance tous les tests Lune (dev/tests/*.test.luau) depuis la racine du dépôt.
cd "$(dirname "$0")/.."
status=0
for f in dev/tests/*.test.luau; do
  lune run "$f" || status=1
done
exit $status
