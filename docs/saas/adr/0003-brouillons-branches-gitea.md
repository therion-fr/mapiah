<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0003 — Un brouillon est une branche Gitea, publier est une PR relue

- **Statut** : accepté
- **Date** : 2026-12-18
- **Ticket** : #9

## Contexte

Les topos vivent dans des dépôts Gitea. Un push sur la branche principale de `sous-dine` lance
`thkit`, qui compile et publie vers ngkarst. Une PR lance `thkit check-pr`. Des topographes
poussent déjà dans ces dépôts avec git. Tous les utilisateurs de ngkarst n'ont pas de compte
Gitea.

## Décision

- Un brouillon de l'éditeur est une branche du dépôt Gitea.
- « Enregistrer une version » crée un commit et le pousse.
- « Proposer la publication » ouvre une PR vers la branche principale. Un responsable la valide
  dans l'éditeur ou dans Gitea. La validation fusionne la PR.
- L'éditeur écrit avec le compte Gitea de la personne quand elle en a lié un. Sinon il écrit avec
  un compte de service, et le commit porte le nom de la personne.
- L'éditeur ne publie rien vers ngkarst : la CI `thkit` du dépôt garde ce rôle.

## Conséquences

- Git reste la référence. Un topographe qui travaille avec git et un autre qui travaille dans
  l'éditeur partagent les mêmes branches.
- La chaîne de publication existante ne change pas.
- `thkit-forge` doit apprendre les branches et les PR.
- L'éditeur doit détecter une fusion faite dans Gitea. Le rôle responsable de ngkarst et le droit
  de fusionner dans Gitea doivent désigner les mêmes personnes.
- `bertrand_2008_2023` doit recevoir les workflows `thkit` et l'issue de suivi avant d'être
  publié par cette voie.
- L'état d'un brouillon entre deux versions vit sur le serveur seulement : il doit être sauvegardé.
- Alternative écartée : une fusion directe sans relecture. Une erreur partirait aussitôt vers
  ngkarst.
- Alternative écartée : des brouillons internes à l'éditeur. Les utilisateurs de git ne les
  verraient pas.
