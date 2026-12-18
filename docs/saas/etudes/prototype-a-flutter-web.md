<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Prototype A — Mapiah en Flutter web : premières mesures

Ticket #9. Mesures du 18 décembre 2026, sur `saas` au commit `16e22bce`, avec Flutter 3.50.3. Le
code d'essai vit dans la branche locale `tristan/enh/proto-web`. Il ne sera pas fusionné.

## Question

Combien coûte le retour de Mapiah dans un navigateur ? L'amont a retiré la cible web (commit
`ed4ba903`).

## Ce qui a été fait

1. Recréer le dossier `web/` : `flutter create --platforms=web .`.
2. Lancer `flutter build web`.
3. Corriger ce qui empêche la compilation, et rien d'autre.
4. Servir `build/web` en local et charger la page dans Chrome sans interface (`--headless`).

## Résultats

### Compilation

- La compilation échoue sur **une seule cause** : `mpMinimumInt` et `mpMaximumInt`, dans
  `lib/src/constants/mp_constants.dart` (lignes 276 et 277). Ces deux constantes valent les bornes
  d'un entier de 64 bits. JavaScript ne représente pas ces valeurs.
- Avec ces deux constantes ramenées à ±(2^53 − 1), **la compilation réussit**. Aucune dépendance
  de `pubspec.yaml` ne bloque la compilation.
- Les imports de `dart:io` (43 fichiers) et de `dart:isolate` (2 fichiers) ne bloquent pas la
  compilation. Ils échouent à l'exécution.
- Flutter annonce que l'essai à blanc de la compilation WebAssembly réussit aussi. La compilation
  WebAssembly complète n'a pas été vérifiée.
- Taille : `main.dart.js` pèse 10,4 Mo avant compression. `assets/` pèse 3,5 Mo.

### Exécution

- Sans autre changement, la page reste blanche : une erreur non interceptée arrive au démarrage.
- Après la mise à l'écart, dans `main.dart`, de cinq appels propres au bureau (migration des
  réglages, fenêtre, sauvegarde de secours, télémétrie, recherche de polices), la page reste
  blanche. La console donne deux erreurs :
  - `Unsupported operation: Platform._operatingSystem` ;
  - `LateInitializationError: Field 'appLocalizations' has not been initialized`, dans le
    dialogue d'erreur qui tente d'afficher la première.
- `Platform.` apparaît 40 fois, dans 18 fichiers de `lib/`.

### Même mesure sur le `main` de l'amont

La mesure a été refaite sur le `main` de l'amont, au commit `70ea2876`. Les résultats sont les
mêmes : la même cause d'échec, la compilation réussie après la correction des deux constantes,
`main.dart.js` de 10,3 Mo, la page blanche au démarrage, et les mêmes comptages.

### Depuis le ticket #11

La compilation web réussit sur `saas` sans changement local. `mp_constants.dart` exporte les
limites entières de `mp_int_limits_native.dart` sur le bureau, et celles de
`mp_int_limits_web.dart` dans un navigateur. Le dossier `web/` existe de nouveau. La tâche
`build-web` de la CI du fork vérifie la compilation à chaque PR. L'exécution ne change pas : la
page reste blanche tant que le ticket #12 n'est pas fait.

## Ce que ces mesures disent

- Le compilateur n'est pas l'obstacle. L'obstacle est l'exécution : chaque accès au système
  (`Platform`, `File`, `Directory`, `Process`) doit passer par une interface.
- L'amont a déjà un exemple d'import conditionnel : `mp_url_launcher.dart` choisit entre
  `mp_url_launcher_io.dart` et `mp_url_launcher_stub.dart`. Ce modèle se reprend.
- Le travail se range en quatre lots, du plus simple au plus lourd :

| Lot | Fichiers concernés | Nature |
|---|---|---|
| Constantes entières | 1 | deux lignes ; un test garde le comportement du bureau |
| Plateforme (`Platform.`) | 18 | une interface « plateforme », ou `defaultTargetPlatform` de Flutter |
| Fichiers (`File`, `Directory`) | environ 30 | une interface de système de fichiers, passée aux analyseurs et aux contrôleurs |
| Processus, isolates, fenêtre | environ 8 | une variante web ou une absence déclarée (T-MAP-02 à T-MAP-04) |

Les analyseurs (`th2_file_parser.dart`, `th_file_parser.dart`, `th_config_file_parser.dart`,
`th_project_parser.dart`, `xvi_file_parser.dart`) emploient `File` en peu d'endroits : un à six
par fichier. Les usages les plus denses sont dans `mp_autosave_store.dart`,
`mp_directory_aux.dart`, `mp_therion_runner.dart` et `th2_file_edit_controller.dart`.

## Ce qui reste à faire pour clore le prototype A

- Franchir le démarrage : remplacer les 40 usages de `Platform.` par une interface d'essai.
- Fournir un système de fichiers d'essai en mémoire, chargé avec `sous-dine`.
- Ouvrir un `thconfig`, afficher l'arbre, ouvrir un `.th2` en lecture.
- Mesurer : temps de premier chargement, mémoire, fluidité sur le plus gros `.th2` de
  `sous-dine`.
- Vérifier le rendu : polices, symboles Therion, images de fond `.jpg` et `.pnm`.

Ces mesures ne disent rien encore sur les performances ni sur le rendu dans un navigateur.
