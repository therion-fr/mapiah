<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0018 — Modèle de l'édition simultanée

- **Statut** : accepté
- **Date** : 2026-12-23
- **Ticket** : #16

## Contexte

L'[ADR-0004](0004-edition-simultanee.md) décide l'édition simultanée en temps réel. Il laisse deux
points ouverts : la bibliothèque de texte et le modèle du dessin. Un fichier `.th2` ne contient pas
d'identifiant stable pour ses éléments. Le MPID de Mapiah ne vit qu'en mémoire.

Le [prototype B](../etudes/prototype-b-edition-simultanee.md) mesure les solutions. Il emploie une
page d'essai et le code de Mapiah, mais pas encore Mapiah web en réseau. L'étude donne la liste de
ce qu'il ne prouve pas.

## Décision

### Identifiant

- Le serveur donne à chaque élément un identifiant, valable pendant la session d'édition.
- Le serveur attribue un préfixe à chaque connexion. Le client nomme ses éléments neufs avec ce
  préfixe et un compteur. Le nom ne change plus ensuite.
- Le serveur garde la table des identifiants avec l'empreinte du fichier. Si le fichier relu a la
  même empreinte, chaque élément retrouve son identifiant.
- Si le fichier a changé hors du service, `TH2TextIdentityMatcher` compare les contenus. Un élément
  non retrouvé reçoit un identifiant neuf. Le serveur n'en devine jamais un.
- Rien ne s'écrit dans le fichier `.th2`.

### Forme des opérations

- L'unité est le **bloc** : un point, une ligne entière, une aire entière, l'en-tête d'un scrap, ou
  une autre ligne du fichier.
- Une opération ajoute, remplace, déplace ou retire un bloc. Elle porte le texte du bloc. Une place
  se dit « après tel bloc », jamais par un rang.
- Une **modification** groupe les opérations d'une action de l'utilisateur. Le serveur l'applique en
  entier ou pas du tout.
- Mapiah déduit la modification des lignes touchées par une `MPCommand`. La commande elle-même ne
  voyage pas.
- Le découpage part du texte lu, pas du texte réécrit par Mapiah (F-EDI-10).

### Conflit

- Le serveur ordonne les modifications. La première reçue gagne.
- La version d'un bloc est l'identifiant de la modification qui l'a écrit. Le serveur refuse une
  modification qui vise une ancienne version.
- Le serveur refuse aussi une modification qui casse une règle de Therion : `-id` en double, aire
  qui cite une ligne absente ou d'un autre scrap, bloc placé avant `encoding`.
- Le client annule en entier la modification refusée. Il dit à son auteur ce qui s'est passé
  (F-COL-06).

### Texte et dessin

- Un `.th2` s'ouvre en écriture dans un seul mode à la fois, texte ou dessin, pour toutes les
  personnes. L'autre mode reste en lecture et se met à jour. La limite de T-TPS-06 reste.
- Le passage d'un mode à l'autre attend que toutes les modifications soient confirmées.

### Bibliothèque de texte

- Les fichiers texte emploient **Yjs** dans le navigateur et **yrs** sur le serveur. Les deux sont
  sous licence MIT.
- La page Dart appelle Yjs par l'interopérabilité JavaScript, derrière une interface. La version de
  bureau n'emporte pas Yjs.
- Le client ne donne jamais une position au milieu d'un emoji, ni entre CR et LF.
- Le serveur repart d'un document Yjs neuf quand plus personne n'édite le fichier.

## Texte proposé pour la spécification technique

La spécification de référence vit dans le dépôt Underock. CDS74/underock#11 y reporte ce texte.

- **T-TPS-03** Un fichier texte (`thconfig`, `.th`, `.th2` en mode texte) emploie un CRDT
  (Conflict-free Replicated Data Type) de texte : Yjs dans le navigateur, `yrs` sur le serveur. Une
  position compte des unités UTF-16. Elle ne coupe ni un caractère, ni une fin de ligne CRLF.
- **T-TPS-04** Un `.th2` en mode dessin emploie des opérations par bloc : ajouter, remplacer,
  déplacer, retirer. Un bloc est un point, une ligne entière, une aire entière, l'en-tête d'un
  scrap ou une autre ligne du fichier. L'opération porte le texte du bloc. Les opérations d'une
  même action forment une modification. Le serveur l'applique en entier ou la refuse en entier.
- **T-TPS-05** Chaque bloc d'un `.th2` partagé a un identifiant stable pendant la session. Le
  serveur attribue un préfixe à chaque connexion, et le client nomme ses blocs neufs avec ce
  préfixe. Le serveur garde les identifiants avec l'empreinte du fichier. Si le fichier change hors
  du service, un bloc non reconnu reçoit un identifiant neuf. Le fichier ne contient aucun de ces
  identifiants.
- **T-TPS-06** Le mode texte et le mode dessin d'un même `.th2` ne sont pas ouverts en écriture en
  même temps. Le mode d'écriture vaut pour toutes les personnes. L'autre mode montre le fichier en
  lecture, à jour. L'éditeur dit qui écrit et dans quel mode.

## Conséquences

- Deux personnes ne modifient pas deux sommets de la même ligne en même temps. La seconde
  modification est refusée. Si l'usage montre que c'est gênant, un bloc plus petit demande un nouvel
  ADR.
- Un seul chemin sert aux 41 commandes. Une commande nouvelle de l'amont marche sans code de
  partage.
- La réception relit aujourd'hui tout le fichier : 205 ms pour 4 503 éléments. #17 doit lire
  seulement le bloc reçu dans un gros dessin.
- L'inverse d'une `MPCommand` ne suffit pas pour annuler après une modification d'une autre
  personne : 13 commandes sur 41 donnent un mauvais texte. #17 construit l'annulation sur les
  blocs.
- Le contrôle porte sur un fichier. Un conflit entre un `.th` et un `.th2` se voit à la compilation
  (limite de F-COL-05).
- Avant l'étape 5, Mapiah web doit rejouer le banc à deux navigateurs, avec le vrai éditeur.

### Points d'accroche à proposer à l'amont

Toute publication chez l'amont demande l'accord de l'utilisateur (ADR-0006).

1. Écouter les commandes exécutées, annulées et rétablies sur un `.th2`.
2. Appliquer un changement venu d'ailleurs, sans l'ajouter à la pile d'annulation.
3. Donner les lignes de chaque élément dans le texte lu.
4. Lire un mot-clé d'option entre guillemets, comme Therion. Ce défaut empêche Mapiah d'ouvrir des
   fichiers réels.
5. Corriger l'annulation de `addScrap` et de `setFileEncoding`, qui ne rendent pas le texte de
   départ.

### Alternatives écartées

- **Envoyer la `MPCommand`.** 12 commandes sur 41 donnent un autre dessin après une modification
  d'une autre personne, car elles contiennent un rang ou tout le fichier.
- **Un seul document de texte pour les deux modes.** Le meilleur des deux réglages essayés donne
  473 fichiers illisibles sur 1 000 conflits tirés au hasard. Il perd aussi 6 modifications sans
  message.
- **Écrire les deux modes ensemble, par blocs.** Le fichier reste lisible et chaque perte est
  annoncée. Deux des quatre cas du plan perdent pourtant une modification. Cette voie reste possible
  plus tard, après un essai avec des utilisateurs.
- **Écrire un identifiant dans le fichier**, par un commentaire ou un `-id`. Cela change des lignes
  que personne n'a modifiées (F-EDI-10).
- **Un compteur comme version d'un bloc.** Après un refus, la modification suivante du même auteur
  efface celle de l'autre personne.
- **Loro.** Le résultat est juste, mais la page pèse 1 Mo de plus et demande WebAssembly.
- **Automerge.** Son WebAssembly pèse 1,4 Mo compressé, et son API Rust est peu documentée.
- **Un paquet en Dart pur.** Aucun n'a à la fois une version éprouvée et un serveur Rust.
- **Des opérations de texte ordonnées par le serveur, sans CRDT.** Le résultat est juste et le code
  est léger. Le projet porterait seul la transformation, l'annulation et la présence.
