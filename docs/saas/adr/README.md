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

## Décisions à prendre

| Sujet | Bloque |
|---|---|
| Bibliothèque de CRDT, identifiants stables des éléments d'un `.th2` | l'étape 5 ; le prototype B l'éclaire |
| Protocole entre la coque et Mapiah web | l'étape 4 |
| Alignement du rôle responsable de ngkarst et du droit de fusion de Gitea (T-GIT-15) | l'étape 2 |
