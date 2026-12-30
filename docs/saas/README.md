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

### Essayer les vraies touches

`check-keys.mjs` envoie de vraies touches, avec `xdotool`, à des navigateurs ouverts sur un écran
virtuel. Il a deux essais :

- **Les touches de sélection.** Maj+↓ et Maj+↑ étendent la sélection d'une ligne par pression, puis
  Suppr n'enlève que ces lignes. Cet essai dure moins d'une minute.
- **Les touches du navigateur**, avec `--browser_keys`. L'essai dit, pour chaque touche de Mapiah, si
  la page la reçoit et si le navigateur agit quand même. Il échoue si le navigateur garde une touche
  que Mapiah emploie sur le web. Il dure environ cinq minutes.

**Lancer cet essai seulement dans son conteneur.** Un écran virtuel ne suffit pas : par D-Bus, un
navigateur ouvre ses dialogues d'impression et de fichier sur l'écran de la personne. Le script
refuse donc de démarrer hors d'un conteneur. Ne donner au conteneur ni `/run/user`, ni
`/tmp/.X11-unix`, ni `DISPLAY`. La CI ne lance pas cet essai.

1. Suivre l'étape 1 ci-dessus, puis lancer `npm --prefix packaging/web ci`.
2. Construire l'image des navigateurs :

   ```sh
   docker build -t mapiah-web-keys - < packaging/web/keys.Dockerfile
   ```

3. Lancer les essais :

   ```sh
   docker run --rm --init --network none --shm-size 2g -v "$PWD:/mapiah:ro" -w /mapiah \
       mapiah-web-keys node packaging/web/check-keys.mjs build/web_underock chromium firefox
   docker run --rm --init --network none --shm-size 2g -v "$PWD:/mapiah:ro" -w /mapiah \
       mapiah-web-keys node packaging/web/check-keys.mjs --browser_keys chromium chrome firefox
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
- **Huit commandes n'ont pas de touche sur le web**, car au moins un navigateur garde la leur. Les
  menus, les infobulles et l'aide n'en montrent pas. Les accès par clic qui existent restent.

  | Commande | Touche du bureau | Qui la garde, sous Linux |
  |---|---|---|
  | Fermer l'onglet | Ctrl+W, et Ctrl+F4 sous Windows | Chromium, Chrome et Firefox |
  | Nouveau projet | Ctrl+N | Chromium, Chrome et Firefox |
  | Ouvrir un projet et lancer Therion | Ctrl+T | Chromium, Chrome et Firefox |
  | Onglet suivant ou précédent | Ctrl+Tab, Ctrl+Maj+Tab | Chromium, Chrome et Firefox |
  | Quitter | Ctrl+Q | Firefox |
  | Renommer un fichier | Ctrl+Maj+N | Chromium et Chrome |
  | Renommer un scrap | Ctrl+Maj+P | Firefox |

  Mesuré le 30 décembre 2026 avec `check-keys.mjs --browser_keys`. Windows, macOS, Edge et Safari
  ne sont pas mesurés.
- **Dans le dessin, une touche de Mapiah avec Ctrl (ou Commande) n'arrive jamais au navigateur**, même
  si sa commande n'a rien à faire. Sans ligne choisie, Ctrl+J n'ouvre donc pas les téléchargements.
  La règle est dans `MPBrowserKeys`. Elle ne vaut ni dans un texte, ni dans un dialogue.
- **Pour retirer une touche du web** : donner un `webKeys` à sa commande dans `MPShortcut`, puis la
  marquer dans l'aide avec `<!-- web: — -->` ou `<!-- not-web -->`. `t4304` vérifie les deux.
