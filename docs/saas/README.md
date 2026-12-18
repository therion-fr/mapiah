<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Éditeur Therion en ligne : documents du fork

Ces documents décrivent l'éditeur Therion en ligne du CDS74 (Comité départemental de spéléologie
de Haute-Savoie). Ils restent dans la branche `saas` et n'entrent dans aucune PR vers l'amont.
Ils sont en français, leur prose est coupée à 100 colonnes.

Le produit s'appelle **Underock** (ADR-0007). Les documents disent aussi « l'éditeur ».

| Dossier | Contenu |
|---|---|
| [specs/](specs/README.md) | Le comportement attendu. Chaque exigence porte un identifiant stable. |
| [adr/](adr/README.md) | Les décisions d'architecture (ADR, Architecture Decision Record) et leurs raisons. |
| [plan/](plan/plan-developpement.md) | Le plan de développement : étapes, tickets, état. |
| [etudes/](etudes/) | Les mesures et les prototypes qui appuient une décision. |

## L'éditeur en une page

Un utilisateur de ngkarst clique sur « Éditer » sur une topo publiée par `thkit`. L'éditeur
s'ouvre dans le navigateur, sur le dépôt git de cette topo. L'utilisateur édite les `thconfig`,
les `.th` et les `.th2` avec Mapiah. Il compile le projet sur le serveur et voit les aperçus. Il
travaille dans un brouillon, puis propose la publication. Un responsable valide. Plusieurs
personnes éditent le même fichier en même temps.

```mermaid
flowchart LR
    U["Navigateur"] --> C["Coque web<br/>React, TypeScript"]
    C --> M["Mapiah web<br/>Flutter"]
    C --> S["Serveur<br/>Rust, thkit"]
    M --> S
    S --> X["Exécuteurs Therion<br/>bac à sable"]
    S --> G["Gitea<br/>dépôts, branches, PR"]
    S --> N["ngkarst<br/>OIDC, rôles"]
    G -- "CI thkit, sur main" --> N
```

## Où vit chaque partie

| Partie | Dépôt | Documents |
|---|---|---|
| Mapiah web, points d'accroche | ce fork | ici |
| Serveur et coque web | `CDS74/underock`, à créer | dans ce dépôt neuf ; ici jusqu'à sa création |
| OIDC, rôles par dépôt, bouton Éditer | `CDS74/ngkarst` | ADR et specs de ngkarst |
| Opérations de forge manquantes | `CDS74/thkit` | specs de `thkit` |
