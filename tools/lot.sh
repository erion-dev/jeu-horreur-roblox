#!/bin/sh
# Fabrique plusieurs meubles à la fois, un cœur chacun (4 en même temps) :
#   tools/lot.sh dossier_des_apercus gen_meubles.py Casier Radiateur ...
# Un meuble raté n'arrête pas les autres : ils sont listés à la fin.
out=$1; script=$2; shift 2
mkdir -p "$out"
export MOUI_FILS=1
printf '%s\n' "$@" | xargs -P 4 -I{} sh -c \
	"python3 tools/$script --only {} --apercu '$out' > '$out/{}.log' 2>&1 && echo 'fini {}' || echo 'RATÉ {}'"
