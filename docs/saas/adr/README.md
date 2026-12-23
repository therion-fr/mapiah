<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Décisions d'architecture

Une décision par fichier `NNNN-titre.md`, jamais renumérotée. Format : statut, date, ticket, puis
Contexte, Décision, Conséquences (dont les alternatives écartées). Une décision remplacée garde
son fichier, avec le statut « remplacé par ADR-NNNN ».

Statuts : « proposé » (attend la validation de l'utilisateur), « accepté », « remplacé ».

| ADR | Sujet | Statut |
|---|---|---|
| [0001](0001-architecture-generale.md) | Coque web React, Mapiah web embarqué, serveur Rust | accepté |
| [0002](0002-identite-oidc-ngkarst.md) | ngkarst fournisseur OIDC, rôles par dépôt | accepté |
| [0003](0003-brouillons-branches-gitea.md) | Un brouillon est une branche Gitea, publier est une PR relue | accepté |
| [0004](0004-edition-simultanee.md) | Édition simultanée en temps réel, texte et dessin | accepté, bibliothèque ouverte |
| [0005](0005-compilation-bac-a-sable.md) | Compilation sur le serveur, dans un bac à sable propre | accepté |
| [0006](0006-amont-d-abord.md) | Proposer d'abord à l'amont la cible web et les points d'accroche | accepté, amendé |
| [0007](0007-nom-licence-hebergement.md) | Nom Underock, licence AGPL-3.0-only, hébergement sur vps2 | accepté |
| [0008](0008-images-de-fond-hors-git.md) | Les images de fond lourdes sortent de git, vers Git LFS | accepté |
| [0018](0018-modele-edition-simultanee.md) | Modèle de l'édition simultanée : blocs, identifiants, Yjs | accepté |
| [0019](https://archive.cds74.org/CDS74/underock/src/branch/main/docs/adr/0019-mapiah-web-iframe.md) | Mapiah web dans un `iframe` de même origine, protocole avec la coque | accepté, dans CDS74/underock |
| [0021](https://archive.cds74.org/CDS74/underock/src/branch/main/docs/adr/0021-droit-de-fusion.md) | Droit de fusion de Gitea aligné sur les responsables de ngkarst (T-GIT-15) | accepté, dans CDS74/underock |

## Décisions à prendre

Aucune dans ce dépôt. L'[index d'Underock](https://archive.cds74.org/CDS74/underock/src/branch/main/docs/adr/README.md) porte les autres décisions de
l'éditeur, avec leur statut.
