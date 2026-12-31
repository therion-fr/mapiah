<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Spécification technique de l'éditeur

Ticket #9. Ce document fixe les composants de l'éditeur et les contrats entre eux. Chaque exigence
porte un identifiant stable `T-…`. Le comportement vu par l'utilisateur suit
[spec-editeur.md](spec-editeur.md) (règles `F-…`). Les raisons de chaque choix sont dans les
[ADR](../adr/README.md).

Une exigence marquée « (ouvert) » attend une décision. Le plan de développement nomme l'ADR ou le
prototype qui la tranche.

## Composants

- **T-CMP-01** La **coque web** est une application monopage en React et TypeScript. Elle porte :
  l'accueil, l'arbre du projet, les brouillons, l'historique, les propositions, la compilation et
  les aperçus.
- **T-CMP-02** **Mapiah web** est la construction Flutter web du fork. La coque la charge pour
  éditer un fichier, en texte ou en dessin.
- **T-CMP-03** Le **serveur** est écrit en Rust, dans un dépôt neuf. Il porte : l'API, les
  sessions temps réel, l'accès à git et à Gitea, la file de compilation, le stockage des aperçus.
- **T-CMP-04** Les **exécuteurs** compilent un projet avec Therion, dans un bac à sable.
- **T-CMP-05** **ngkarst** identifie l'utilisateur et donne ses rôles. **Gitea** garde les dépôts,
  les branches et les PR.
- **T-CMP-06** Le serveur sert la coque et Mapiah web depuis la même origine. Aucun fichier
  d'interface ne vient d'un service tiers.

## Identité et droits

- **T-IDN-01** ngkarst est fournisseur OIDC (OpenID Connect). Il expose le flux « authorization
  code » avec PKCE (Proof Key for Code Exchange), un document de découverte et ses clés publiques.
- **T-IDN-02** Le serveur est un client OIDC confidentiel. Le navigateur ne reçoit jamais un jeton
  de ngkarst : il reçoit un cookie de session du serveur, `HttpOnly`, `Secure`, `SameSite=Lax`.
- **T-IDN-03** Le jeton d'identité porte un identifiant stable de l'utilisateur, son nom et son
  adresse. Le serveur n'emploie l'adresse que pour signer les commits.
- **T-IDN-04** ngkarst expose une route qui donne les rôles d'un utilisateur sur un projet :
  aucun, éditeur, responsable. Le serveur l'appelle à chaque ouverture de projet, et garde la
  réponse une heure au plus (F-DRO-05).
- **T-IDN-05** Un projet est désigné par `<propriétaire>/<dépôt>`, par exemple `SCASSE/sous-dine`.
  C'est la forme que `thkit` écrit dans la référence d'un dossier :
  `<propriétaire>/<dépôt>#<chemin du thconfig>`. Ce n'est pas une URL.
- **T-IDN-06** L'hôte de l'émetteur OIDC est unique. (ouvert) Les sessions de ngkarst sont propres
  à chaque hôte d'organisation : un ADR de ngkarst fixe comment l'émetteur retrouve la session.
- **T-IDN-07** Le serveur vérifie le rôle avant chaque opération d'écriture, et à l'ouverture de
  chaque connexion temps réel.
- **T-IDN-08** Sur chaque connexion temps réel ouverte, le serveur vérifie de nouveau le rôle
  toutes les heures au moins. Cette vérification interroge ngkarst, sans employer la réponse
  gardée de T-IDN-04. Le serveur coupe la connexion quand le rôle est retiré (F-DRO-05).

## Git et Gitea

- **T-GIT-01** Un brouillon est une branche du dépôt Gitea. Son nom suit `brouillon/<identifiant>`.
  Le nom que l'utilisateur donne est une étiquette, gardée par le serveur.
- **T-GIT-02** Le serveur garde un clone nu de chaque projet, et un arbre de travail par
  brouillon ouvert.
- **T-GIT-03** « Enregistrer une version » crée un commit et le pousse vers Gitea. L'auteur du
  commit est l'utilisateur (F-VER-13).
- **T-GIT-04** Quand l'utilisateur a lié son compte Gitea, le serveur pousse et ouvre la PR en son
  nom, avec un jeton OAuth2 de Gitea. Sinon, le compte de service de l'éditeur le fait.
- **T-GIT-05** Une proposition est une PR vers la branche par défaut du dépôt. Une acceptation
  fusionne la PR par l'API de Gitea.
- **T-GIT-06** Le serveur ne pousse jamais directement sur la branche par défaut. La protection de
  branche de Gitea l'interdit aussi.
- **T-GIT-07** Le serveur ne publie rien vers ngkarst. La CI `thkit` du dépôt le fait, sur un push
  vers la branche par défaut.
- **T-GIT-08** `thkit-forge` reçoit les opérations qui lui manquent : créer et supprimer une
  branche, créer, lire et fusionner une PR.
- **T-GIT-09** L'état d'un brouillon entre deux versions vit sur le serveur. Il survit à un
  redémarrage du serveur.
- **T-GIT-10** Le serveur écrit un fichier avec l'encodage et les fins de ligne qu'il avait à la
  lecture. Un fichier ouvert puis enregistré sans modification est identique à l'octet près. Un
  test le vérifie par `cmp` sur tous les fichiers des deux dépôts du SCASSE.
- **T-GIT-11** Le serveur accepte les chemins qui contiennent des espaces et des lettres
  accentuées.
- **T-GIT-12** Les images de fond lourdes vivent hors de git, dans Git LFS (Large File Storage)
  de Gitea (ADR-0008). Les chemins des images ne changent pas. (ouvert) Le seuil qui définit
  « lourde », et la migration des deux dépôts.
- **T-GIT-13** Le serveur télécharge une image de Git LFS seulement quand un brouillon l'affiche
  ou qu'une compilation la demande.
- **T-GIT-14** Une proposition s'accepte dans Underock ou dans Gitea. Le serveur détecte une
  fusion, un refus ou un commentaire fait dans Gitea, et met à jour ses brouillons.
- **T-GIT-15** Le rôle responsable de ngkarst et le droit de fusionner dans Gitea désignent les
  mêmes personnes. (ouvert) Le moyen de garder ces deux listes alignées.

## Temps réel

- **T-TPS-01** Le navigateur et le serveur échangent les modifications par WebSocket, sur la même
  origine que l'API.
- **T-TPS-02** Chaque fichier ouvert d'un brouillon a un document partagé sur le serveur. Le
  serveur est la référence : il ordonne et diffuse les opérations.
- **T-TPS-03** Un fichier texte (`thconfig`, `.th`, `.th2` en mode texte) emploie un CRDT
  (Conflict-free Replicated Data Type) de texte. (ouvert) Le choix de la bibliothèque demande un
  ADR.
- **T-TPS-04** Un `.th2` en mode dessin emploie des opérations par élément : créer, supprimer,
  modifier une propriété, changer l'ordre. Une opération correspond à une `MPCommand` de Mapiah.
- **T-TPS-05** Chaque élément d'un `.th2` partagé a un identifiant stable pendant la session. Le
  fichier `.th2` n'en contient pas, et le MPID de Mapiah ne vit qu'en mémoire. (ouvert) Le
  prototype B fixe comment le serveur attribue cet identifiant et le retrouve après une version.
- **T-TPS-06** Le mode texte et le mode dessin d'un même `.th2` ne sont pas ouverts en écriture en
  même temps. (ouvert) Le prototype B dit si cette limite peut tomber.
- **T-TPS-07** Le serveur refuse une opération qui rend le fichier illisible par le parseur. Il
  prévient son auteur (F-COL-05).
- **T-TPS-08** La présence (qui, où, sélection) voyage sur la même connexion. Elle n'est pas
  gardée.
- **T-TPS-09** Le client garde les opérations non confirmées. Il les renvoie après une reconnexion
  (F-COL-07).
- **T-TPS-10** L'annulation est propre à chaque personne : elle inverse les opérations de cette
  personne seulement (F-EDI-08).

## Mapiah dans le navigateur

- **T-MAP-01** Mapiah lit et écrit ses fichiers à travers une interface de système de fichiers.
  L'implémentation de bureau emploie `dart:io`. L'implémentation web emploie le serveur.
- **T-MAP-02** `MPTherionRunner` reçoit un exécuteur distant, qui emploie la file de compilation
  du serveur.
- **T-MAP-03** Les deux usages d'`Isolate.run` (lecture d'un `.xvi`, recherche des fichiers non
  inclus) ont une variante sans isolate.
- **T-MAP-04** La fenêtre de bureau, la nouvelle instance, la sauvegarde de secours sur disque et
  le lien IDE sont absents de la construction web.
- **T-MAP-05** Les réglages de l'utilisateur sont gardés par compte, sur le serveur. Sans taille
  enregistrée, le texte des éditeurs et leurs numéros de ligne mesurent 16 px (F-ACC-02), au lieu
  de 13 dans la version de bureau. Une taille enregistrée prime, même plus petite. Le code est
  `mpUnderockDoubleSettingDefaults`, dans `lib/src/underock/mp_underock_constants.dart`.
- **T-MAP-06** Mapiah web est dans un cadre de la page d'Underock. Les deux échangent des messages
  JSON-RPC 2.0 sur un port : ouvrir un fichier, montrer une ligne, diagnostics, relecture, lecture
  seule, état d'enregistrement, taille du texte, focus du clavier, session. Le contrat est
  `docs/specs/spec-protocole-mapiah.md` de `CDS74/underock` (T-PMW-01 et suivantes). Le code est
  dans `lib/src/underock/`, à partir de `MPUnderockHost`.
  Le protocole du lien IDE (`docs/ide_bridge_protocol.md`) est distinct et ne change pas.
- **T-MAP-10** Dans le cadre, la coque nomme le brouillon à l'ouverture du lien, et l'adresse de
  Mapiah n'a pas de paramètre. Hors du cadre, l'adresse le nomme :

  | Paramètre | Contenu |
  |---|---|
  | `depot` | le dépôt, `<propriétaire>/<nom>` |
  | `brouillon` | l'identifiant du brouillon |
  | `topo` | le chemin du `thconfig` à ouvrir, depuis la racine du dépôt |

  Le serveur est toujours l'origine de la page. Mapiah refuse une adresse dont un paramètre manque
  ou n'est pas valide.
- **T-MAP-11** Le navigateur demande une confirmation avant de fermer la page si un texte n'est pas
  sur le serveur, dans le cadre et hors du cadre.
- **T-MAP-12** Mapiah enregistre chaque modification dans le brouillon 1 seconde après la dernière
  (F-EDI-07). Pendant une saisie continue, il enregistre 10 secondes après la première au plus tard.
  Il enregistre aussi quand la page passe en arrière-plan et quand un onglet se ferme.
- **T-MAP-13** Un fichier seulement ouvert n'est jamais écrit. Une écriture automatique ne change ni
  l'annulation, ni la sélection, ni le curseur. Elle attend la fin d'un glisser et la fermeture de
  la boîte de simplification des lignes.

  | Fichier | Ce qui s'écrit |
  |---|---|
  | `.th`, `thconfig` | le texte saisi, même incomplet |
  | `.th2` en dessin | le dessin, comme avec Ctrl+S |
  | `.th2` en texte | le texte saisi, si Mapiah sait le lire ; sinon rien |
  | `.th2` dont tout est annulé | les octets d'avant la première écriture, tout de suite |
  | dessin neuf sans nom | rien |

- **T-MAP-14** Un fichier qui ne peut pas s'écrire attend la modification suivante. À la fermeture
  de son onglet, Mapiah pose sa question habituelle.
- **T-MAP-15** Mapiah montre une ligne que la coque nomme : il sélectionne la ligne en texte, et les
  éléments de la ligne en dessin. Il montre les diagnostics de la dernière compilation dans le texte
  et dans l'arbre du projet. Le message commence par « Erreur » ou « Avertissement ».
- **T-MAP-16** Quand la coque change des fichiers sur le serveur, Mapiah relit seulement ceux qui ont
  changé. Les onglets, le zoom et la ligne restent en place. L'annulation des fichiers relus se vide.

  | Fichier | Relecture simple | Relecture avec abandon (`discard`) |
  |---|---|---|
  | sans modification en attente | prend le texte du serveur | prend le texte du serveur |
  | avec une modification en attente | garde son texte et l'empreinte qu'il connaît | prend le texte du serveur |
  | absent du serveur | son onglet se ferme, et une boîte le nomme | idem |

  Un conflit n'est donc jamais caché. Un texte abandonné ne part plus vers le serveur, même si le
  serveur ne répond pas à la relecture.

  Les éditeurs prennent les nouveaux textes dans la même étape que les fichiers. Une modification
  arrive donc avant ou après la relecture, jamais entre les deux. Avant, elle reste en attente et
  garde l'empreinte connue. Après, elle porte sur le nouveau texte, et rien ne l'efface. La relecture
  attend la fin d'un geste en cours, dans la limite de 3 secondes.
- **T-MAP-17** En lecture seule, un voile couvre Mapiah et donne la raison de la coque. Aucun clic ni
  aucune touche n'atteint l'éditeur. L'enregistrement automatique n'écrit rien. `document/flush` écrit
  encore les textes en attente. À la fin, le contrôle qui avait le focus le reprend. Mapiah vérifie
  que le navigateur lui donne aussi les touches, même sur une machine lente. Sinon, il les redemande.
  Si le focus était dans la coque, il y reste : ni le départ du voile, ni une relecture, ni la boîte
  des fichiers fermés ne le prennent (T-PMW-34).
- **T-MAP-18** Mapiah web ne demande aucune police absente de sa construction. « About Mapiah » ne
  cherche pas de nouvelle version : le serveur choisit celle qu'il sert.
- **T-MAP-19** Après un clic sur un bouton, le focus reste dans le texte, le dessin ou l'autre contrôle
  qui l'avait, comme sur le bureau. Le contrôle garde donc ses touches. Un champ de texte, un menu ou
  une boîte de dialogue prend toujours le focus. Au clavier, rien ne change : le focus va sur le
  bouton et y reste. Si le focus était dans la coque, le clic le donne au bouton. Le code est
  `keepFocus`, dans `lib/src/underock/mp_underock_browser_web.dart`. Il arrête le navigateur à la
  pression, puis le moteur web de Flutter au clic. Le moteur prend un clic à des coordonnées entières
  pour celui d'un lecteur d'écran. Un clic sans pointeur, qu'un lecteur d'écran peut envoyer, donne
  encore le focus au bouton.
- **T-MAP-07** La construction web du fork n'envoie aucune télémétrie vers l'amont.
- **T-MAP-08** Chaque abstraction (T-MAP-01 à T-MAP-03) est d'abord proposée à l'amont. Le code
  propre à l'éditeur vit dans des fichiers neufs. Un fichier de l'amont ne reçoit que le point
  d'accroche.
- **T-MAP-09** La construction de bureau garde son comportement. Les tests existants passent sans
  changement.

## Compilation

- **T-CPL-01** Le serveur garde une file de compilations. Plusieurs exécuteurs la servent. Un
  exécuteur traite une compilation à la fois.
- **T-CPL-02** L'image d'un exécuteur dérive de celle de ngkarst (`apps/therion`) : Therion 6.4.1,
  la même version que `thkit`.
- **T-CPL-03** Un exécuteur n'a ni réseau ni secret. Son système de fichiers est en lecture seule,
  hors le dossier de travail. Il a une limite de temps, de mémoire, de processus et de disque.
- **T-CPL-04** Les limites de départ sont celles de ngkarst : 10 minutes, 1 Gio de mémoire, 256
  processus, 256 Mo par fichier écrit.
- **T-CPL-05** Un exécuteur reçoit une copie des fichiers du brouillon. Il ne voit aucun autre
  projet ni aucun autre brouillon.
- **T-CPL-06** Le serveur retire les commandes `system` de la copie, comme `thkit` le fait.
- **T-CPL-07** Le serveur garde les sorties d'une compilation avec la clé : projet, état des
  fichiers, `thconfig`. Deux demandes sur le même état partagent le résultat.
- **T-CPL-08** Le serveur rattache chaque erreur et chaque avertissement du journal à un fichier
  et à une ligne.
- **T-CPL-09** Pour comparer (F-CMP-08), le serveur réutilise les sorties gardées de la version
  publiée, ou la compile si elles manquent.
- **T-CPL-10** Le serveur limite le nombre de compilations en attente par personne.
- **T-CPL-11** Un aperçu n'est servi qu'à une personne qui a un rôle sur le projet (F-DRO-01).

## Sécurité

- **T-SEC-01** Toute route du serveur demande une session, sauf la connexion et le contrôle de
  santé.
- **T-SEC-02** Une requête qui modifie un état vérifie son origine.
- **T-SEC-03** Le serveur garde les jetons de Gitea chiffrés. Il n'en écrit aucun dans un journal.
- **T-SEC-04** Le serveur applique une politique de sécurité du contenu (CSP) qui interdit tout
  script d'une autre origine.
- **T-SEC-05** Le serveur journalise : connexion, ouverture de projet, version, proposition,
  validation.

## Exploitation

- **T-EXP-01** L'éditeur est hébergé sur vps2 (ADR-0007). Son adresse est
  `underock.cds74.org`.
- **T-EXP-02** Le déploiement suit le modèle de ngkarst : conteneurs, Caddy, dépôt Ansible du
  CDS74.
- **T-EXP-03** Le serveur est sauvegardé : sa base, et l'état des brouillons non encore
  enregistrés en version.
