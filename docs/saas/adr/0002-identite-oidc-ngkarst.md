<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0002 — ngkarst fournisseur OIDC, rôles par dépôt

- **Statut** : accepté
- **Date** : 2026-12-18
- **Ticket** : #9

## Contexte

L'utilisateur arrive depuis ngkarst, où il a déjà une session. ngkarst n'a ni SSO ni OIDC
(OpenID Connect) : ses sessions sont des cookies propres à chaque hôte. Il a des jetons d'API
`ngk_`, réservés aux administrateurs et aux comptes de service. Il n'a aucun droit « éditer les
sources Therion » : les droits sur un document ne couvrent pas le dépôt git d'une topo.

## Décision

- ngkarst devient fournisseur OIDC. L'éditeur est son premier client.
- ngkarst reçoit deux rôles nouveaux, attribués par dépôt de topos : **éditeur** et
  **responsable**.
- L'éditeur demande à ngkarst les rôles d'une personne sur un dépôt. Il ne les copie pas
  durablement.

## Conséquences

- Un seul compte et un seul mot de passe pour l'utilisateur.
- ngkarst doit connaître les dépôts de topos comme des objets. Aujourd'hui il ne connaît qu'une
  référence opaque sur un dossier.
- L'émetteur OIDC a un seul hôte, alors que les sessions de ngkarst sont par hôte d'organisation.
  Un ADR de ngkarst fixe ce point.
- Le travail d'OIDC et des rôles se fait dans `CDS74/ngkarst`, avec ses propres ADR et tickets.
- Alternative écartée : Gitea comme fournisseur. Chaque topographe devrait avoir un compte Gitea.
- Alternative écartée : un fournisseur tiers commun (Keycloak, Authentik). Un service de plus à
  exploiter, et une migration des comptes de ngkarst.
- Alternative écartée : un jeton court signé par ngkarst, sans OIDC. Un protocole maison, à
  maintenir et à auditer.
