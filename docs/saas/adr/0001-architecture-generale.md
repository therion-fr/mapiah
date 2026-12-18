<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0001 — Coque web React, Mapiah web embarqué, serveur Rust

- **Statut** : accepté
- **Date** : 2026-12-18
- **Ticket** : #9

## Contexte

L'éditeur doit offrir dans le navigateur ce qu'Overleaf offre pour LaTeX : éditer, compiler, voir,
travailler à plusieurs, publier. Mapiah sait déjà éditer les `thconfig`, les `.th` et les `.th2`,
mais seulement sur un bureau. `thkit` sait lire un projet Therion sans perte et parler à Gitea et
à ngkarst. ngkarst est écrit en TypeScript, avec React.

## Décision

L'éditeur a trois parties :

- une **coque web**, application monopage en React et TypeScript, pour tout ce qui entoure
  l'édition d'un fichier : projets, brouillons, historique, propositions, compilation, aperçus ;
- **Mapiah web**, construction Flutter web du fork, que la coque charge pour éditer un fichier ;
- un **serveur** en Rust, dans un dépôt neuf, qui réutilise les crates de `thkit`.

## Conséquences

- La coque partage la famille technique de ngkarst (React, Tailwind) : ses composants et ses
  règles d'accessibilité se réutilisent.
- Le fork de Mapiah ne reçoit que le portage web et des points d'accroche. Le reste de l'éditeur
  vit ailleurs : la dérive avec l'amont reste petite.
- Deux techniques d'interface cohabitent dans une page. Le focus du clavier, la taille du texte et
  le thème doivent rester cohérents entre la coque et Mapiah web : un protocole entre les deux le
  porte (T-MAP-06).
- Le serveur lie `thkit`, sous AGPL-3.0-only. ADR-0007 fixe la licence du serveur : AGPL-3.0-only.
- La coque et Mapiah web sont deux programmes distincts, qui échangent des messages. Aucun code de
  `thkit` n'entre dans Mapiah, qui reste sous GPL-3.0-or-later.
- Alternative écartée : toute l'interface en Flutter web. Elle mettrait dans le fork le code des
  projets, des brouillons et des aperçus, que l'amont ne reprendrait pas.
- Alternative écartée : un client web réécrit en TypeScript. Il referait l'éditeur de dessin et
  les analyseurs de Mapiah.
- Alternative écartée : un serveur en TypeScript, dans ngkarst ou à part. Il appellerait `thkit`
  comme un programme externe, sans accès à son arbre sans perte.
