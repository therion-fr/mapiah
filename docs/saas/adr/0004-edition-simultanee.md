<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0004 — Édition simultanée en temps réel, texte et dessin

- **Statut** : accepté pour le principe ; la bibliothèque et le modèle du dessin restent ouverts
- **Date** : 2026-12-18
- **Ticket** : #9

## Contexte

L'éditeur doit permettre à plusieurs personnes d'éditer le même fichier en même temps. Un projet
Therion a deux natures de fichiers. Les `thconfig` et les `.th` sont du texte. Un `.th2` est un
dessin : des scraps, des points, des lignes, des aires, chacun avec ses options. Dans Mapiah,
chaque modification du dessin est une `MPCommand`, et chaque élément a un MPID qui ne vit qu'en
mémoire. Le fichier `.th2` ne donne un identifiant qu'aux éléments qui ont un `-id`.

## Décision

- L'édition est simultanée et en temps réel, pour le texte et pour le dessin.
- Le transport est un WebSocket. Le serveur est la référence de chaque document partagé.
- Le texte emploie un CRDT (Conflict-free Replicated Data Type) de texte.
- Le dessin emploie des opérations par élément, alignées sur les `MPCommand`.

## Conséquences

- ngkarst a écarté WebSocket pour ses notifications (ADR-0035 de ngkarst). L'éditeur est un
  service à part : ce choix ne le lie pas.
- Les éléments d'un `.th2` ont besoin d'un identifiant stable que le format n'a pas. Le
  prototype B doit montrer une solution avant l'étape 5.
- L'annulation de Mapiah porte sur un fichier. Elle doit devenir propre à chaque personne.
- Ces changements touchent le cœur de Mapiah (commandes, contrôleurs). Ils passent par des points
  d'accroche proposés à l'amont (ADR-0006).
- La première version livrée peut précéder le temps réel : l'étape 4 livre l'édition par une
  personne par fichier.
- Alternative écartée : un verrou par fichier. Plus simple, mais ce n'est pas le besoin exprimé.
- Alternative écartée : une branche par personne, avec rencontre à la fusion. Les conflits d'un
  `.th2` sont difficiles à résoudre pour un non-initié.
