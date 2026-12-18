<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0006 — Proposer d'abord à l'amont la cible web et les points d'accroche

- **Statut** : accepté, amendé le 2026-12-18
- **Date** : 2026-12-18
- **Ticket** : #9

## Contexte

Le fork a deux règles : tout développement doit pouvoir remonter vers l'amont, et le fork se
synchronise souvent. L'amont a eu une cible web, puis l'a retirée. `release-targets.md` la déclare
non supportée. Le portage web touche 43 fichiers de `lib/` qui emploient `dart:io`. L'édition
simultanée touche les commandes et les contrôleurs. L'amont a accepté un grand apport extérieur
en décembre 2026 (ticket #52) : un ticket de proposition d'abord, puis de petites PR.

## Décision

- Un ticket chez l'amont propose le retour de la cible web et les abstractions nécessaires :
  système de fichiers, exécuteur Therion, variante sans isolate.
- Le fork n'écrit ces abstractions dans `saas` qu'après la réponse de l'amont, ou en suivant la
  forme que l'amont demande.
- Le code propre à l'éditeur reste dans des fichiers neufs du fork.
- Toute publication chez l'amont demande l'accord de l'utilisateur.

## Amendement du 18 décembre 2026

La proposition est publiée : rsevero/mapiah#60. L'utilisateur décide de commencer le portage web
dans `saas` sans attendre la réponse de l'amont, pour tenir l'échéance du premier trimestre 2027.
Le deuxième point de la décision devient : le fork écrit les abstractions dans `saas` tout de
suite, petites et dans des fichiers neufs, et les aligne sur la forme que l'amont demande dès
qu'elle est connue.

## Conséquences

- Depuis l'amendement, le calendrier de l'étape 4 ne dépend plus de la réponse de l'amont. En
  échange, le fork accepte de reprendre son code si l'amont demande une autre forme.
- Les étapes 1 à 3 (socle, brouillons, compilation) ne dépendent pas de l'amont : elles avancent
  en parallèle.
- Si l'amont refuse, cet ADR est à reprendre : le fork devrait porter seul le portage.
- Alternative écartée : avancer d'abord dans le fork. Risque de dérive si l'amont demande une
  autre forme.
- Alternative écartée : accepter la divergence. Elle rendrait chaque synchronisation plus chère.
