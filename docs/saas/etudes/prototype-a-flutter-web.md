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

### Depuis le ticket #13

Relevé du 22 décembre 2026, sur la branche du ticket #13. Les analyseurs, les contrôleurs et les
fonctions de projet lisent et écrivent par `MPFileSystem`. Le champ `MPLocator.mpFileSystem` porte le
système employé : le disque sur le bureau, un système vide en mémoire dans un navigateur.

| Fichiers de `lib/` | Avant #13 | Après #13 |
|---|---|---|
| importent `dart:io` | 38 | 29 |
| dont : seulement les classes d'exception, qui marchent dans un navigateur | 1 | 8 |
| dont : le reste de `dart:io` | 37 | 21 |
| importent `dart:isolate` | 2 | 2 |

Les 21 fichiers qui gardent `dart:io` se rangent ainsi :

| Usage | Fichiers |
|---|---|
| Implémentations propres au bureau | `mp_local_file_system.dart`, `mp_platform_native.dart`, `mp_url_launcher_io.dart` |
| Therion et `Process` | `mp_therion_runner.dart`, `mp_macos_therion_runner.dart`, `mp_windows_therion_runner.dart`, `mp_therion_run_dialog_widget.dart`, `mp_general_controller.dart`, `mp_new_instance_aux.dart` |
| Sauvegarde de secours | `mp_autosave_controller.dart`, `mp_autosave_recovery.dart`, `mp_autosave_store.dart` |
| Réglages et dossiers de l'application | `mp_settings_migration_aux.dart`, `mp_directory_aux.dart` |
| Lien IDE | `mp_ide_bridge_connection.dart`, `mp_ide_bridge_controller.dart`, `mp_ide_bridge_endpoint.dart` |
| Télémétrie | `mp_telemetry_controller.dart` |
| Démarrage, polices et version de développement | `main.dart`, `mp_font_aux.dart`, `mp_development_build_info.dart` |

Le ticket #14 traite Therion, les isolates et ce que le web n'offre pas. Dans
`mp_general_controller.dart` et `mp_directory_aux.dart`, la lecture des projets passe déjà par
`MPFileSystem`.

Une image de fond matricielle (`.png`, `.jpg`) se lit encore en synchrone, dans
`mp_element_edit_aux.dart`. Une lecture asynchrone bloque le test `t4150`. Une lecture du disque lancée
dans l'horloge simulée d'un test de widget ne se termine pas. Le ticket #34 doit donc charger ces
images en mémoire avant leur affichage, ou changer cette lecture. Une image `.svg` ou `.xvi` se lit en
asynchrone.

Le ticket #34 a changé cette lecture : elle devient asynchrone quand `MPFileSystem.canAlwaysReadSync`
est faux. Le disque et la mémoire gardent la lecture synchrone.

### Depuis le ticket #14

Relevé du 22 décembre 2026, sur la branche du ticket #14. La page est construite par
`flutter build web --no-web-resources-cdn`, servie en local, puis ouverte dans Chrome sans interface.

**Mapiah démarre dans le navigateur.** La page d'accueil s'affiche : barre d'outils, panneau du
projet, boutons « Open project/file », « New project » et « Run Therion ».

| Contrôle | Résultat |
|---|---|
| Dialogue au démarrage | aucun |
| Erreur non interceptée dans la console | aucune |
| Requêtes hors de l'hôte local | aucune, sur 13 requêtes |
| « Appliquer » dans les réglages | aucune requête ; les réglages vont dans `localStorage` |
| Réglages de télémétrie et de sauvegarde de secours | absents de la page des réglages |
| Taille de `main.dart.js` | 10,4 Mo, 3,0 Mo avec gzip |

Sans l'option `--no-web-resources-cdn`, Flutter charge CanvasKit et les polices depuis des serveurs
de Google. La construction du service doit donc employer cette option.

Ce qui a changé dans le code :

- `MPLocator.mpTherionBackend` porte le service qui lance Therion. `MPLocalTherionBackend` lance un
  processus, comme avant. L'exécuteur distant (#36) sera une autre implémentation de
  `MPTherionBackend`. Il faut la fixer avant la création de `MPSettingsController`.
- Aucun fichier de `lib/` n'emploie plus `Isolate.run`. La fonction `compute` de Flutter la remplace.
  Dans un navigateur, l'analyse d'un gros `.xvi` bloque donc l'interface le temps du calcul.
- La sauvegarde de secours, la télémétrie, la recherche de nouvelle version et le lien IDE ne font
  rien dans un navigateur.

Dans un navigateur, le service local ne trouve pas Therion. « Run Therion » ne marche donc pas avant
#36. L'ouverture d'un projet réel n'a pas été essayée : elle demande #34, puis #35.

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

- Fournir le système de fichiers distant (#34), à la place du système vide en mémoire.
- Ouvrir un `thconfig` de `sous-dine`, afficher l'arbre, ouvrir un `.th2` en lecture (#35).
- Mesurer : temps de premier chargement, mémoire, fluidité sur le plus gros `.th2` de
  `sous-dine`.
- Vérifier le rendu : polices, symboles Therion, images de fond `.jpg` et `.pnm`.

Ces mesures ne disent rien encore sur les performances ni sur le rendu d'un dessin dans un
navigateur.
