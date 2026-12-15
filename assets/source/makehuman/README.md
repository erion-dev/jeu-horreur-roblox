# Originaux du fantôme de la petite fille (MakeHuman)

Les fichiers d'origine ne sont pas copiés ici (environ 4 Mo) : `tools/gen_fantome.py` les
télécharge, toujours à l'identique, depuis ce commit figé du dépôt
https://github.com/makehumancommunity/makehuman :
`a8bc2d54ff0ac92e78ff71431b1023eda42bf482` (dossier `makehuman/data/`).

| Fichier | Rôle |
| --- | --- |
| `3dobjs/base.obj` | maillage de base (corps, aides `helper-hair`, `helper-l-eye`, `helper-r-eye`) |
| `targets/macrodetails/caucasian-female-child.target`, `…-baby.target` | morphologie de fillette |
| `targets/macrodetails/universal-female-{child,baby}-averagemuscle-{averageweight,minweight}.target` | silhouette mince |
| `rigs/default.mhskel`, `rigs/default_weights.mhw` | squelette et poids (pose) |

Licence : **CC0** (« This asset was explicitly released as CC0 in september 2020 », voir
`LICENSE.ASSETS.md` du dépôt). Auteurs : l'équipe MakeHuman (Data Collection AB et la
communauté MakeHuman).

Modifications : mélange des cibles (fillette d'environ 9 ans, mince), pose (bras le long du
corps, jambes serrées, tête penchée), allègement ; chemise de nuit, cheveux et yeux construits
par `tools/gen_fantome.py`.
