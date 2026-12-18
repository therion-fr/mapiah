<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0005 — Compilation sur le serveur, dans un bac à sable propre

- **Statut** : accepté
- **Date** : 2026-12-18
- **Ticket** : #9

## Contexte

Compiler un projet Therion exécute du code fourni par l'utilisateur : commande `system`, blocs
MetaPost et TeX. Dans les deux dépôts du SCASSE, 14 et 51 `thconfig` contiennent du
`code metapost`. Filtrer ne suffit pas. ngkarst a un bac à sable Therion 6.4.1 (ADR-0033 de
ngkarst) : sans réseau, en lecture seule, borné. Il n'a pas d'API HTTP : il échange des fichiers
sur un volume, et traite une compilation à la fois.

## Décision

- L'éditeur a son propre service de compilation, sur le serveur.
- Les exécuteurs dérivent de l'image du bac à sable de ngkarst et gardent son isolement.
- Une file sert plusieurs exécuteurs.
- La compilation en WebAssembly dans le navigateur fait l'objet d'une étude, après la première
  version.

## Conséquences

- L'éditeur et ngkarst emploient la même version de Therion que `thkit` : un aperçu ressemble à ce
  qui sera publié.
- Une charge de l'éditeur ne ralentit pas les compilations de ngkarst.
- Deux services portent un bac à sable Therion. L'image de base doit rester commune.
- Alternative écartée : partager le bac à sable de ngkarst. Il faudrait lui donner une API et une
  file, et coupler les deux déploiements.
- Alternative reportée : WebAssembly. Therion, MetaPost et pdfTeX devraient tous tourner dans le
  navigateur. La faisabilité est inconnue.
