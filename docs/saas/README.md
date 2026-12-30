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

## Essayer Mapiah web sans Underock

L'essai ouvre la construction web dans le cadre d'une page qui joue la coque, `shell.html`. Un petit
serveur tient un brouillon inventé en mémoire. Ni le serveur d'Underock ni un compte ne sont
nécessaires. Depuis la racine du dépôt :

1. Construire Mapiah web :

   ```sh
   dart scripts/write_build_info.dart build/web_build_info.json
   flutter build web --release --target lib/main_underock.dart --base-href /mapiah/ \
       --csp --no-web-resources-cdn --output build/web_underock \
       --dart-define="mapiahBuildInfo=$(tr -d '\n' < build/web_build_info.json)"
   git rev-parse HEAD > build/web_underock/REVISION
   ```

   L'essai compare le commit de `REVISION` à celui que Mapiah affiche. Après chaque commit,
   refaire cette étape.

2. Installer Playwright et ses navigateurs :

   ```sh
   npm --prefix packaging/web ci
   (cd packaging/web && npx playwright install chromium firefox)
   ```

3. Lancer l'essai :

   ```sh
   node packaging/web/check-shell.mjs build/web_underock
   ```

Pour essayer un seul navigateur, ajouter `chromium` ou `firefox` à la dernière commande. La variable
`CAPTURES` donne un dossier où l'essai écrit une image de la fenêtre avec un texte à 200 %.

Playwright n'envoie pas de vraies touches à Firefox : il les envoie depuis un script. Mapiah reçoit
la touche, mais sa réponse arrive après l'action du navigateur. Les deux agissent donc :

- Tab indente le texte et déplace aussi le focus ;
- Maj+flèche étend la sélection de deux lignes ou de deux caractères, ou la vide.

Il faut essayer ces touches à la main, ou avec `xdotool`.

### Essayer les touches de sélection

`check-keys.mjs` vérifie que Maj+↓ et Maj+↑ étendent la sélection d'une ligne par pression, puis que
Suppr n'enlève que ces lignes. `xdotool` envoie de vraies touches aux navigateurs de Playwright.
Chaque navigateur s'ouvre sur un écran virtuel : l'essai n'utilise ni l'écran ni le clavier de la
personne. Cet essai est manuel : la CI ne le lance pas. Il dure moins d'une minute.

1. Suivre les étapes 1 et 2 ci-dessus.
2. Installer les deux programmes nécessaires, sous Linux :

   ```sh
   sudo apt-get install -y xvfb xdotool
   ```

3. Lancer l'essai :

   ```sh
   node packaging/web/check-keys.mjs build/web_underock chromium firefox
   ```

## Touches partagées avec le navigateur

- **F6** passe d'abord par les zones de Mapiah : l'arbre du projet, l'onglet actif, puis les fenêtres
  d'options du dessin. Après la dernière zone, F6 sort vers la coque. Maj+F6 fait le chemin inverse :
  depuis un texte, il passe par l'arbre, puis il sort. Depuis un dialogue, sous le voile et sur la
  page d'échec, les deux sortent aussitôt.
- **Ctrl++, Ctrl+- et Ctrl+0** changent la taille de la page entière, pas le zoom du dessin (WCAG
  1.4.4). Les touches `+`, `-` et `1` règlent le zoom du dessin.
- **F11** met le navigateur en plein écran.
- Sur macOS, les menus et l'aide nomment les touches avec des mots : « Commande », pas « ⌘ ». Les
  polices de la version web n'ont pas ces symboles.
