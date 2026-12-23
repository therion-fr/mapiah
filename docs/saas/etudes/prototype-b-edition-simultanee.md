<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Prototype B — Édition simultanée d'un `.th2` : mesures

Ticket #16. Mesures du 22 et du 23 décembre 2026, sur la branche `tristan/enh/therion-web` au commit
`e9640661`, avec Flutter 3.50.3. Le code d'essai est au commit `e0516043` de la branche
`tristan/enh/proto-coedit`, dans `prototype/coedition/`. Il ne sera pas fusionné. Son `README.md`
donne les commandes.

Les dessins des bancs sont fabriqués. Un seul banc lit aussi un corpus privé, sur le poste. Cette
étude n'en donne que des totaux.

## Réponses courtes

| Question | Réponse |
|---|---|
| L'identifiant d'un élément reste-t-il stable pendant la session ? | Oui, si le serveur donne un préfixe à chaque session et garde la table des identifiants. |
| Le retrouve-t-on après une version ? | Oui, pour tous les éléments, si le fichier n'a pas changé hors du service. Sinon, l'élément modifié est souvent perdu, mais jamais confondu avec un autre. |
| Une `MPCommand` peut-elle servir d'opération partagée ? | Pas telle quelle. Les lignes des éléments touchés conviennent aux 41 commandes. |
| Que se passe-t-il quand deux personnes modifient le même élément ? | Le serveur garde la première modification reçue. Il refuse l'autre en entier et prévient son auteur. |
| Le texte et le dessin d'un même `.th2` s'ouvrent-ils en écriture ensemble ? | Non. Deux des quatre cas perdent une modification. La limite T-TPS-06 reste. |
| Quelle bibliothèque pour le texte ? | Yjs dans le navigateur, `yrs` sur le serveur. |

L'[ADR-0018](../adr/0018-modele-edition-simultanee.md) donne les décisions.

## Ce que le prototype prouve, et ne prouve pas

**Il prouve :**

- Les 41 types de commandes s'expriment par les lignes des éléments touchés. Le texte obtenu est
  identique à l'octet, dans le vrai code de Mapiah.
- Un serveur qui ordonne et refuse suffit pour que deux navigateurs gardent le même dessin, avec
  200 ms de délai ajouté dans chaque sens et des coupures.
- Un dessin ouvert dans Mapiah reçoit une modification sans changer les MPID des autres éléments.
- Yjs, Loro et des opérations de texte ordonnées marchent depuis une page Dart compilée en
  JavaScript, avec un serveur Rust.

**Il ne prouve pas :**

- L'édition simultanée dans Mapiah web. Les deux navigateurs emploient une petite page d'essai, avec
  un modèle réduit du dessin. Aucun banc ne relie deux Mapiah par un réseau.
- La réception d'une modification dans Mapiah compilé en JavaScript. Le banc tourne dans la machine
  virtuelle Dart, sans interface.
- Le comportement avec plus de deux personnes, avec de vrais réseaux, ni pendant des heures.
- L'annulation par personne dans le dessin, la présence et l'affichage des sélections (#17).
- La cohérence entre plusieurs fichiers : voir [Limites](#limites).
- Que les messages sont clairs pour un utilisateur. Personne n'a essayé la page.

## Banc 1 : rejouer les commandes

`mapiah/replay_test.dart` exécute un cas pour chacun des 41 types de `MPCommand`. Il compare le
fichier écrit par la copie d'origine et celui d'une autre copie.

- **Forme A** : la commande elle-même, par `toMap()`. Un identifiant partagé remplace chaque MPID.
- **Forme B** : les lignes de chaque bloc touché. Un bloc est un point, une ligne entière, une aire
  entière, l'en-tête d'un scrap ou une autre ligne du fichier. L'opération ajoute, remplace,
  déplace ou retire un bloc.

| Essai | Forme A | Forme B |
|---|---|---|
| Rejeu avec les MPID d'origine | 6 types sur 41 | sans objet |
| Rejeu avec des identifiants partagés | 41 sur 41 | 41 sur 41 |
| Rejeu après une modification d'une autre personne, ailleurs dans le fichier | 29 sur 41 | 41 sur 41 |
| Texte relu par Mapiah, puis réécrit identique | non mesuré | 41 sur 41 |

La forme A échoue à cause du rang. Une commande dit « insérer au rang 5 ». Si une autre personne a
ajouté un élément avant, le rang 5 n'est plus la même place. La forme B dit « après tel bloc ».

### Sort de chaque commande

L'issue décrit la forme A avec des identifiants partagés :

- **partagée telle quelle** (29) : le résultat est identique, même après la modification d'une autre
  personne ;
- **à traduire** (10) : la commande contient un rang, à remplacer par un bloc voisin ;
- **composée** (1) : la commande contient d'autres commandes. Il faut traduire chacune, puis les
  appliquer ensemble ou pas du tout ;
- **non partagée** (1) : la commande remplace tout le fichier. Elle efface le travail des autres.

Avec la forme B, les 41 commandes suivent un seul chemin. La dernière colonne dit si l'inverse de la
commande donne le bon texte après une modification d'une autre personne.

| Commande | Issue | Blocs | Octets, forme A | Octets, forme B | Annulation tardive juste |
|---|---|---|---|---|---|
| `addArea` | à traduire | 1 | 573 | 97 | oui |
| `addAreaBorderTHID` | partagée telle quelle | 1 | 267 | 92 | oui |
| `addElement` | à traduire | 1 | 252 | 83 | oui |
| `addEmptyLine` | à traduire | 1 | 220 | 66 | oui |
| `addImageInsertConfig` | à traduire | 1 | 586 | 132 | oui |
| `addLine` | à traduire | 1 | 965 | 107 | oui |
| `addLineSegment` | partagée telle quelle | 1 | 382 | 152 | oui |
| `addPoint` | à traduire | 1 | 598 | 108 | oui |
| `addScrap` | à traduire | 3 | 1889 | 233 | non |
| `editAreaType` | partagée telle quelle | 1 | 148 | 83 | oui |
| `editLineSegment` | partagée telle quelle | 1 | 643 | 138 | oui |
| `editLineType` | partagée telle quelle | 1 | 151 | 145 | oui |
| `editPointType` | partagée telle quelle | 1 | 158 | 80 | oui |
| `moveArea` | partagée telle quelle | 2 | 3742 | 214 | oui |
| `moveBezierLineSegment` | partagée telle quelle | 1 | 859 | 130 | oui |
| `moveElements` | à traduire | 1 | 139 | 128 | non |
| `moveImageInsertConfig` | partagée telle quelle | 1 | 480 | 103 | oui |
| `moveLine` | partagée telle quelle | 1 | 2234 | 118 | oui |
| `movePoint` | partagée telle quelle | 1 | 365 | 80 | oui |
| `moveStraightLineSegment` | partagée telle quelle | 1 | 387 | 138 | oui |
| `multipleElements` | composée | 3 | 1235 | 278 | oui |
| `removeArea` | partagée telle quelle | 1 | 94 | 33 | non |
| `removeAreaBorderTHID` | partagée telle quelle | 1 | 124 | 76 | oui |
| `removeAttrOptionFromElement` | partagée telle quelle | 1 | 154 | 60 | oui |
| `removeElement` | partagée telle quelle | 1 | 103 | 33 | non |
| `removeEmptyLine` | partagée telle quelle | 1 | 90 | 32 | non |
| `removeImageInsertConfig` | partagée telle quelle | 1 | 140 | 32 | non |
| `removeLine` | partagée telle quelle | 1 | 146 | 33 | non |
| `removeLineSegment` | partagée telle quelle | 1 | 115 | 128 | oui |
| `removeOptionFromElement` | partagée telle quelle | 1 | 161 | 78 | oui |
| `removePoint` | partagée telle quelle | 2 | 182 | 37 | non |
| `removeScrap` | partagée telle quelle | 4 | 184 | 51 | non |
| `reorderImages` | à traduire | 1 | 91 | 135 | non |
| `reorderScraps` | à traduire | 4 | 91 | 281 | non |
| `replaceLineSegments` | partagée telle quelle | 1 | 2130 | 89 | oui |
| `replaceTH2FileContents` | non partagée | 14 | 31330 | 516 | non |
| `rotateImageInsertConfig` | partagée telle quelle | 1 | 1058 | 198 | oui |
| `scaleImageInsertConfig` | partagée telle quelle | 1 | 833 | 202 | oui |
| `setAttrOptionToElement` | partagée telle quelle | 1 | 285 | 92 | oui |
| `setFileEncoding` | partagée telle quelle | 1 | 117 | 55 | non |
| `setOptionToElement` | partagée telle quelle | 1 | 199 | 90 | oui |

Deux commandes ne rendent pas le texte de départ quand on les annule, même seules. L'annulation de
`addScrap` retire aussi la ligne vide qui suit. L'annulation de `setFileEncoding` écrit `UTF-8` à la
place de `utf-8`. Ces défauts existent dans la version de bureau.

### Recevoir une modification dans un dessin ouvert

`mapiah/apply_test.dart` relit le texte reçu, puis remplace le contenu du dessin ouvert. Il
fournit à Mapiah la correspondance des identifiants. Moyenne de cinq réceptions d'un point déplacé :

| Éléments du dessin | Durée totale | dont relecture du texte | MPID gardés |
|---|---|---|---|
| 93 | 17 ms | 13 ms | tous |
| 903 | 51 ms | 33 ms | tous |
| 4 503 | 205 ms | 138 ms | tous |

Ce chemin relit tout le fichier. Il convient à un dessin moyen. Un gros dessin demande une lecture
du seul bloc reçu : #17 doit l'écrire. Le banc emploie la commande `replaceTH2FileContents` : la
réception entre donc dans la pile d'annulation. #17 doit aussi l'éviter.

## Banc 2 : retrouver l'identifiant après une version

Un fichier `.th2` ne contient pas l'identifiant. Le banc compare deux moyens de le retrouver.

**Une table sur le serveur**, liée à l'empreinte du fichier écrit : 8 029 éléments relus, aucun
perdu, aucun faux. Ce moyen marche seulement si le fichier relu est celui que le service a écrit.

**`TH2TextIdentityMatcher`**, qui existe dans Mapiah, compare les contenus. Il sert quand le fichier
a changé ailleurs. Sur 40 dessins fabriqués :

| Modification | Cas | Élément modifié retrouvé |
|---|---|---|
| Point déplacé, ou avec une option de plus | 80 | 0 |
| Point d'un autre type | 2 | 0 |
| Point placé ailleurs dans le fichier | 40 | 34 |
| Ligne avec un sommet déplacé, ou avec une option de plus | 80 | 80 |
| Ligne entière déplacée | 40 | 7 |
| Ligne déplacée, avec une option de plus | 40 | 0 |
| Aire ou scrap avec une option de plus | 80 | 80 |

- **Aucune association fausse**, dans les dessins fabriqués comme dans le corpus privé.
- Environ 5 % des éléments non modifiés sont perdus dans les dessins fabriqués. Ce sont des éléments
  jumeaux, que rien ne distingue.
- Entre deux versions successives de l'historique du corpus privé (75 paires), le banc retrouve
  95,4 % des points, 97,8 % des lignes, et tous les scraps et toutes les aires.

Un élément perdu reçoit un identifiant neuf. Le dessin reste juste. Seules la sélection et
l'annulation qui visaient l'ancien identifiant ne servent plus.

### Ce que le corpus privé montre aussi

- Mapiah lit 237 fichiers sur 372, anciennes versions comprises. La cause principale est un mot-clé
  entre guillemets, comme `line wall -subtype "presumed"`. Therion 6.4.1 accepte cette écriture.
  C'est un défaut à corriger chez l'amont.
- Mapiah réécrit 251 fichiers sans changement. Pour les autres, il retire une ligne trop courte, une
  aire vide ou un point de ligne en double. Le découpage en blocs doit donc partir du texte lu, pas
  du texte réécrit. Sinon, l'ouverture change des lignes que personne n'a touchées (F-EDI-10).

## Banc 3 : deux navigateurs, un dessin

Chromium et Firefox modifient le même dessin par un serveur local. Le banc ajoute 200 ms dans chaque
sens et coupe la connexion une fois par personne et par suite.

| Mesure | Résultat |
|---|---|
| Suites de 200 modifications | 100 |
| Suites où les textes diffèrent à la fin | 0 |
| Modifications refusées | 4 372 sur 20 000 |
| Refus sans message à l'auteur | 0 |
| Modifications appliquées en partie | 0 |
| Délai de réception : médiane, 95e centile, maximum | 401 ms, 867 ms, 1 402 ms |
| Textes finaux compilés par Therion 6.4.1 | 114 sur 114 |
| Textes finaux relus et réécrits identiques par Mapiah | 114 sur 114 |

Le taux de refus vient du banc : les deux personnes visent exprès les mêmes éléments. Il ne prédit
pas l'usage réel. Le délai respecte F-COL-02, sur ce réseau simulé.

Quatorze cas nommés passent aussi. Les principaux :

| Cas | Résultat |
|---|---|
| Deux personnes déplacent le même point | la première gagne, la seconde est prévenue |
| Deux personnes déplacent chacune un sommet de la même ligne | la première gagne, la seconde est prévenue |
| L'une supprime l'élément, l'autre le modifie | la première gagne |
| Deux éléments reçoivent le même `-id` | le second est refusé |
| L'une supprime une ligne, l'autre crée une aire qui la cite | le second est refusé |
| Un scrap change de place, un point s'y ajoute | les deux sont gardés |
| Une action touche deux éléments, dont un déjà modifié | rien n'est appliqué |
| Coupure après l'envoi, avant la réponse | la modification est appliquée une seule fois |

Trois règles sont nées de ces essais :

1. La version d'un bloc est l'identifiant de la modification qui l'a écrit. Un compteur ne suffit
   pas. Après un refus, une deuxième modification du même auteur efface alors celle de l'autre.
2. Le serveur vérifie des règles de Therion que deux bonnes modifications cassent ensemble : `-id`
   en double, aire qui cite une ligne absente ou d'un autre scrap.
3. Rien ne se place avant la ligne `encoding`. Therion l'accepte, Mapiah ne relit pas le fichier.

## Banc 4 : le texte et le dessin en écriture ensemble

`web/test/mixed.ts` essaie trois manières de partager le même fichier :

- **lignes** : un document de texte Yjs. Une opération de dessin remplace les lignes de l'élément ;
- **caractères** : le même document. Une opération de dessin remplace seulement les caractères
  changés ;
- **blocs** : la forme B. Le mode texte envoie ses blocs dès que le texte se relit.

Chaque cas contient deux modifications simultanées. Le tableau donne les modifications perdues, puis
les identifiants perdus. « Illisible » veut dire que le texte final n'est plus un `.th2` correct.

| Cas | Lignes | Caractères | Blocs |
|---|---|---|---|
| Texte incomplet pendant un déplacement | 0 ; 1 | 0 ; 0 | 0 ; 0 |
| Même point, deux mots différents | 0 ; 1, illisible | 0 ; 0 | 1 annoncée ; 0 |
| Même point, le même nombre | 1 ; 1, illisible | 2 ; 0, illisible | 1 annoncée ; 0 |
| Ligne coupée puis collée, modifiée dans le dessin | 1 ; 2, illisible | 1 ; 1, illisible | 1 annoncée ; 0 |
| Ligne coupée puis collée, autre élément modifié | 0 ; 2 | 0 ; 1 | 0 ; 1 |
| Fins de ligne CRLF | 0 ; 1 | 0 ; 0 | 0 ; 0 |

Le même essai sur 1 000 paires de modifications tirées au hasard, sur un même point :

| Manière | Les deux gardées | Une gardée, auteur prévenu | Perte sans message | Texte illisible |
|---|---|---|---|---|
| Lignes | 0 | 0 | 0 | 1 000 |
| Caractères | 521 | 0 | 6 | 473 |
| Blocs | 0 | 1 000 | 0 | 0 |

- Un document de texte unique ne convient pas. Il mélange deux nombres : `3.1` et `7.5` deviennent
  `3.17.5`. Il perd parfois une modification sans prévenir.
- Les blocs ne produisent jamais un fichier illisible, et chaque perte est annoncée. Ils perdent
  pourtant une modification dans deux des quatre cas du plan. Selon la règle fixée dans #16, **la
  limite T-TPS-06 reste**.
- Avec les blocs, la personne en mode texte perd ce qu'elle a tapé dans le bloc refusé. Ses
  modifications attendent aussi que son texte se relise. Un essai avec des utilisateurs doit
  précéder toute levée de la limite.

Ce banc n'emploie ni réseau ni l'analyseur de Mapiah. Un contrôle simple des lignes dit si le texte
est lisible.

## Banc 5 : la bibliothèque de texte

### Les candidats

Relevé du 23 décembre 2026, sur npm, crates.io, pub.dev et GitHub.

| Candidat | Version, date | Licence | Depuis Dart en JavaScript | Serveur Rust | Suite |
|---|---|---|---|---|---|
| [Yjs](https://github.com/yjs/yjs) et [yrs](https://github.com/y-crdt/y-crdt) | 13.6.33, 2026-09-23 ; 0.28.2, 2026-11-19 | MIT | oui, par interopérabilité JavaScript | `yrs` | mesuré |
| [Loro](https://github.com/loro-dev/loro) | 1.21.2, 2026-12-19 | MIT | oui, avec WebAssembly | `loro` | mesuré |
| [Automerge](https://github.com/automerge/automerge) | 3.6.0, 2026-12-18 ; crate 0.13.0 | MIT | non essayé ; paquet JavaScript avec WebAssembly | `automerge` | écarté : poids, API Rust |
| [yjs_dart](https://pub.dev/packages/yjs_dart) | 1.1.15, 2026-02-22 | BSD-3-Clause | oui, en Dart | par `yrs`, non vérifié | écarté : un auteur, portage d'une préversion de Yjs 14 |
| [y_crdt](https://pub.dev/packages/y_crdt) | 0.2.0, 2026-07-25 | MIT | web non déclaré | `yrs` | écarté : pas de cible web |
| [loro_crdt](https://pub.dev/packages/loro_crdt) | 0.1.0, 2026-10-15 | MIT | web par `wasm_ffi` | `loro` | écarté : une seule version |
| [crdt_lf](https://pub.dev/packages/crdt_lf) | 5.5.0, 2026-11-28 | MIT | oui, en Dart | aucun | écarté : pas de serveur Rust |
| Sans CRDT : opérations ordonnées par le serveur | code du prototype | GPL-3.0-or-later | oui, en Dart | à écrire | mesuré |

Deux autres paquets en Dart existent : [convergent](https://pub.dev/packages/convergent) 0.7.0 (MIT)
et [dart_crdt](https://pub.dev/packages/dart_crdt) 0.4.0 (Apache-2.0). Le relevé n'a pas trouvé
d'implémentation Rust de leur format. Ils sont écartés.

Les licences MIT, BSD-3-Clause et Apache-2.0 sont compatibles avec la GPL-3.0-or-later de Mapiah et
avec l'AGPL-3.0-only du serveur. Loro emploie sur le serveur deux paquets sous MPL-2.0 ou ultérieure
(`imbl`, `imbl-sized-chunks`), une licence compatible elle aussi.

| Point | Yjs et yrs | Loro | Automerge | Sans CRDT |
|---|---|---|---|---|
| Stabilité du format | `yrs` [vise la compatibilité](https://github.com/y-crdt/y-crdt#readme) avec le protocole binaire de Yjs ; échange réel mesuré | [format stable depuis 1.0](https://loro.dev/blog/v1.0) | [format publié](https://automerge.org/automerge-binary-format-spec/) | le nôtre |
| Unité des positions, en JavaScript | [UTF-16](https://docs.yjs.dev/api/shared-types/y.text) | UTF-16, mesuré | UTF-16, mesuré | UTF-16 |
| Position au milieu d'un emoji | acceptée : l'emoji est abîmé | refusée par une erreur | déplacée après l'emoji | acceptée : à interdire |
| Annulation par personne | [`UndoManager`](https://docs.yjs.dev/api/undo-manager) | `UndoManager` | absente du paquet | à écrire ; fait dans l'essai |
| Présence | [`y-protocols`](https://github.com/yjs/y-protocols/blob/master/PROTOCOL.md) et `yrs` | `EphemeralStore` | [messages éphémères](https://automerge.org/docs/reference/repositories/ephemeral/) d'`automerge-repo` | à écrire |
| WebAssembly nécessaire | non | oui | oui | non |

Automerge pèse 1,4 Mo après gzip pour son seul fichier WebAssembly. Son
[README](https://github.com/automerge/automerge#rust) dit que l'API Rust est de bas niveau et peu
documentée.

### Les mesures

Une page Dart, compilée par `dart compile js`, tourne dans Chromium et dans Firefox. Le serveur Rust
garde le document et le renvoie. Chaque candidat reçoit les mêmes tirages : cinq suites, deux
personnes, 2 000 modifications par personne, avec des accents, des emoji et des CRLF. Chaque
personne est coupée pendant 20 modifications.

| Mesure | Yjs et yrs | Loro | Sans CRDT |
|---|---|---|---|
| Suites avec le même texte partout, serveur compris | 5 sur 5 | 5 sur 5 | 5 sur 5 |
| Textes abîmés (emoji, CRLF) | 0 | 0 | 0 |
| Annulation d'une personne, sans toucher l'autre | oui | oui | oui |
| Poids ajouté à la page, gzip | 26 ko | 1 041 ko | environ 0 |
| Appliquer sa propre modification | 40 µs | 60 µs | 7 µs |
| Appliquer une modification reçue | 27 µs | 106 µs | 648 µs |
| Travail du serveur par message | 6 µs | 25 µs | 5 µs |
| Octets envoyés par modification | 26 | 91 | 39 |
| Document gardé, pour un texte de 6,4 ko | 74,6 ko | 46,9 ko | 6,4 ko |
| Arrivée d'une personne en fin de suite | 7 ms | 3 ms | 1 ms |

- Les trois candidats donnent un résultat juste. Leurs durées sont toutes imperceptibles.
- Le document Yjs garde la trace des textes supprimés : il grossit à chaque modification. Le banc
  est un mauvais cas, avec des frappes à des places tirées au hasard. Le serveur doit repartir d'un
  document neuf quand plus personne n'édite le fichier.
- Le témoin sans CRDT est le plus léger. En échange, le projet porte seul la transformation des
  opérations, l'annulation et la présence. Une erreur dans ce code corrompt un texte.
- **Yjs l'emporte sur Loro** : il pèse quarante fois moins, n'a pas besoin de WebAssembly, et deux
  implémentations tenues à jour parlent son format.

**Effet sur la version de bureau.** Yjs est du JavaScript : il ne tourne pas dans la version de
bureau. Un import conditionnel le réserve à la page web. La version de bureau n'emporte rien. Elle
n'a donc pas d'édition simultanée, ce que la spécification ne demande pas.

## Limites

- **Conflits entre fichiers.** Un `.th` peut citer un scrap dans une `map`. Si une autre personne
  supprime ce scrap dans le `.th2`, Therion refuse le projet. Le contrôle d'un seul fichier ne voit
  pas ce cas. F-COL-05 demande aussi un contrôle au niveau du projet, par exemple à la compilation.
- **Annulation tardive.** Pour 13 commandes, l'inverse donne un mauvais texte si une autre personne
  a modifié le fichier entre-temps. #17 doit construire l'annulation sur les blocs, pas sur
  l'inverse de la commande.
- **Coupé puis collé.** En mode texte, un bloc coupé puis collé en deux envois reçoit un identifiant
  neuf.
- **Unité de conflit.** Une ligne est un seul bloc. Deux personnes ne modifient donc pas deux
  sommets de la même ligne en même temps.
- **Réseau.** Le banc des bibliothèques tourne sur un seul poste, sans délai ajouté.
