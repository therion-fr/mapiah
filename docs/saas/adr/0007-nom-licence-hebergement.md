<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0007 — Nom Underock, licence AGPL-3.0-only, hébergement sur vps2

- **Statut** : accepté
- **Date** : 2026-12-18
- **Ticket** : #9

## Contexte

Le serveur et la coque web vivent dans un dépôt neuf (ADR-0001). Ce dépôt a besoin d'un nom et
d'une licence avant sa création. Le serveur lie les crates de `thkit`, sous AGPL-3.0-only. Le
client OIDC et le déploiement ont besoin d'un hôte. La production de ngkarst tourne sur vps2.

## Décision

- Le produit s'appelle **Underock**.
- Le serveur et la coque web vivent dans un seul dépôt, public : `CDS74/underock`, sur
  `archive.cds74.org`.
- Le serveur et la coque web sont sous **AGPL-3.0-only**.
- Underock est hébergé sur **vps2**, à l'adresse **underock.cds74.org**.
- La première version est attendue au **premier trimestre 2027**. Elle couvre l'édition
  simultanée : elle va jusqu'à l'étape 5 du plan de développement.

## Conséquences

- La licence du serveur est celle de `thkit` : aucune question de compatibilité entre les deux.
- L'AGPL demande d'offrir le code source aux utilisateurs du service. Le dépôt est public :
  il y répond.
- Mapiah web reste sous GPL-3.0-or-later. Aucun code d'Underock sous AGPL n'entre dans le fork de
  Mapiah : l'amont ne pourrait pas le reprendre.
- Underock partage vps2 avec la production de ngkarst et avec Gitea. Les exécuteurs de
  compilation ont des limites de processeur et de mémoire, pour ne pas ralentir ces services.
- L'échéance couvre le portage web de Mapiah, qui dépend de l'amont (ADR-0006), et l'édition
  simultanée du dessin, que le prototype B n'a pas encore prouvée. Le plan de développement suit
  ce risque.
