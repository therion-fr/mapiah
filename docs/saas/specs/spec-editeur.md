<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Spécification fonctionnelle de l'éditeur

Ticket #9. Ce document fixe ce que l'utilisateur voit et fait. Chaque exigence porte un
identifiant stable. Les contrats entre composants suivent [spec-technique.md](spec-technique.md)
(règles `T-…`).

Vocabulaire :

- **projet** : un dépôt git de topographies Therion, hébergé sur Gitea ;
- **topo** : un `thconfig` d'un projet, avec les fichiers qu'il charge ;
- **version publiée** : l'état de la branche principale du projet ;
- **brouillon** : une branche du projet, où l'utilisateur travaille sans changer la version
  publiée ;
- **version** : un état enregistré d'un brouillon, avec un message. C'est un commit ;
- **proposition** : la demande de publier un brouillon. C'est une PR (pull request) ;
- **éditeur** et **responsable** : les deux rôles d'un utilisateur sur un projet (F-DRO) ;
- **objet ngkarst** : une fiche de ngkarst qui porte des documents, par exemple une cavité.

L'interface emploie ces mots. Elle n'emploie pas les mots de git : branche, commit, fusion, PR.

## Entrer dans l'éditeur

- **F-ENT-01** ngkarst affiche un bouton « Éditer » sur un dossier publié par `thkit`, si
  l'utilisateur a le rôle éditeur ou responsable sur le projet du dossier.
- **F-ENT-02** Le bouton ouvre l'éditeur dans un nouvel onglet, sur le projet et la topo du
  dossier.
- **F-ENT-03** L'éditeur connecte l'utilisateur par ngkarst. Il ne demande aucun second mot de
  passe.
- **F-ENT-04** L'éditeur a une page d'accueil. Elle liste les projets que l'utilisateur a le droit
  d'éditer, et ses brouillons récents.
- **F-ENT-05** À l'ouverture d'un projet, l'éditeur propose de reprendre le dernier brouillon de
  l'utilisateur, ou d'en créer un.
- **F-ENT-06** Un utilisateur sans droit sur le projet voit un message qui dit à qui demander ce
  droit. Il ne voit aucun fichier du projet.

## Éditer

- **F-EDI-01** L'utilisateur voit l'arbre du projet : les fichiers, et les `survey` de chaque
  fichier.
- **F-EDI-02** L'utilisateur édite un `thconfig` ou un `.th` en texte, avec la coloration, le
  repli, la complétion et les diagnostics de Mapiah.
- **F-EDI-03** L'utilisateur édite un `.th2` en dessin, avec les outils de Mapiah : points, lignes,
  aires, scraps et leurs options.
- **F-EDI-04** L'utilisateur édite aussi un `.th2` en texte.
- **F-EDI-05** L'éditeur affiche les images de fond et les croquis `.xvi` d'un `.th2`.
- **F-EDI-06** L'utilisateur ajoute une image de fond depuis son ordinateur. L'éditeur l'ajoute
  au brouillon.
- **F-EDI-07** L'éditeur enregistre chaque modification dans le brouillon, sans action de
  l'utilisateur. Un indicateur écrit dit si tout est enregistré.
- **F-EDI-08** L'utilisateur annule et rétablit ses propres modifications. Il n'annule pas celles
  d'une autre personne.
- **F-EDI-09** L'utilisateur crée, renomme, déplace et supprime un fichier du brouillon. L'éditeur
  demande une confirmation avant une suppression.
- **F-EDI-10** L'éditeur garde l'encodage et les fins de ligne d'origine de chaque fichier. Il ne
  change aucune ligne que l'utilisateur n'a pas modifiée.
- **F-EDI-11** L'utilisateur cherche et remplace un texte dans tous les fichiers du projet.

## Travailler à plusieurs

- **F-COL-01** Plusieurs personnes éditent le même brouillon en même temps, y compris le même
  fichier, en texte comme en dessin.
- **F-COL-02** Chaque personne voit les modifications des autres en moins de deux secondes, sur
  une connexion ordinaire.
- **F-COL-03** L'éditeur montre qui est présent dans le brouillon, et dans quel fichier. Chaque
  personne a un nom écrit et une couleur. La couleur ne porte jamais seule l'information.
- **F-COL-04** Dans un texte, l'éditeur montre le curseur et la sélection des autres personnes.
  Dans un dessin, il montre les éléments qu'elles ont sélectionnés.
- **F-COL-05** Deux modifications simultanées ne produisent jamais un fichier que Therion refuse
  alors qu'il acceptait chacune des deux prise seule.
- **F-COL-06** Quand deux personnes modifient le même élément d'un dessin, l'éditeur garde une des
  deux modifications en entier. Il prévient la personne dont la modification est écartée.
- **F-COL-07** Après une coupure de réseau, l'éditeur garde les modifications locales. Il les
  envoie au retour du réseau. Un message écrit dit que la connexion est coupée.
- **F-COL-08** Un utilisateur travaille aussi seul, dans un brouillon que personne d'autre
  n'ouvre.

## Versions, brouillons et publication

- **F-VER-01** L'utilisateur crée un brouillon à partir de la version publiée. Il lui donne un nom.
- **F-VER-02** L'utilisateur renomme et supprime ses brouillons. L'éditeur demande une
  confirmation avant une suppression.
- **F-VER-03** « Enregistrer une version » garde l'état du brouillon, avec un message que
  l'utilisateur écrit. L'éditeur propose un message par défaut.
- **F-VER-04** L'historique d'un brouillon liste ses versions : date, auteur, message.
- **F-VER-05** L'utilisateur compare deux versions : fichiers modifiés, texte modifié, et aperçus
  (F-CMP-08).
- **F-VER-06** L'utilisateur ramène le brouillon à une version antérieure. Cette action crée une
  version nouvelle : elle ne détruit rien.
- **F-VER-07** « Proposer la publication » envoie le brouillon à un responsable, avec un texte
  d'explication. L'éditeur compile d'abord les topos modifiées, et signale un échec.
- **F-VER-08** Un responsable voit la liste des propositions du projet. Pour chacune, il voit les
  différences, puis il l'accepte ou la refuse avec un commentaire. Il peut aussi le faire dans
  l'interface de Gitea.
- **F-VER-09** Une proposition acceptée devient la version publiée. Les sorties partent alors vers
  ngkarst par la chaîne `thkit` existante.
- **F-VER-10** Un responsable ne valide pas sa propre proposition, sauf s'il est le seul
  responsable du projet.
- **F-VER-11** Quand la version publiée a changé depuis la création du brouillon, l'éditeur le
  signale et propose de mettre le brouillon à jour.
- **F-VER-12** Quand la mise à jour rencontre un conflit, l'éditeur montre les deux états de chaque
  fichier en conflit. L'utilisateur choisit, fichier par fichier ou élément par élément.
- **F-VER-13** L'auteur d'une version est la personne qui l'a enregistrée. Les personnes qui ont
  modifié le brouillon depuis la version précédente sont nommées co-auteurs.

## Compiler et voir

- **F-CMP-01** L'utilisateur lance la compilation d'une topo du brouillon.
- **F-CMP-02** L'éditeur affiche l'état de la compilation : en attente, en cours, réussie, en
  échec. Il affiche le rang dans la file d'attente.
- **F-CMP-03** L'utilisateur arrête une compilation qu'il a lancée.
- **F-CMP-04** Un message d'erreur dit ce qui s'est passé, puis quoi faire. Un clic mène à la
  ligne du fichier en cause.
- **F-CMP-05** Le journal brut de Therion reste accessible, en second plan.
- **F-CMP-06** L'éditeur affiche les PDF produits, à côté de l'édition, avec zoom et défilement.
- **F-CMP-07** L'éditeur affiche le modèle 3D produit, dans la visionneuse CaveView.
- **F-CMP-08** L'éditeur compare l'aperçu du brouillon avec celui de la version publiée : côte à
  côte, et en superposition pour un PDF.
- **F-CMP-09** L'utilisateur télécharge chaque fichier produit.
- **F-CMP-10** La compilation d'un brouillon ne publie rien vers ngkarst.

## Droits et confidentialité

- **F-DRO-01** Un projet est privé. Seuls ses éditeurs et ses responsables voient ses fichiers,
  ses brouillons et ses aperçus.
- **F-DRO-02** Le rôle éditeur permet : ouvrir le projet, créer des brouillons, éditer, compiler,
  proposer la publication.
- **F-DRO-03** Le rôle responsable ajoute : accepter ou refuser une proposition, supprimer le
  brouillon d'une autre personne.
- **F-DRO-04** Un administrateur d'organisation attribue et retire ces rôles dans ngkarst, projet
  par projet.
- **F-DRO-05** Le retrait d'un rôle prend effet à la prochaine ouverture du projet, et au plus
  tard une heure après. Il coupe aussi une session d'édition déjà ouverte.
- **F-DRO-06** Une position d'entrée de cavité est une donnée sensible. L'éditeur n'envoie aucune
  donnée d'un projet à un service tiers.

## Accessibilité et langue

- **F-ACC-01** L'interface est en français.
- **F-ACC-02** Le texte de l'interface mesure 16 px au moins. Chaque écran reste utilisable avec
  un texte agrandi à 200 %.
- **F-ACC-03** Une cible de clic mesure 44 px au moins. Les contrastes respectent WCAG 2.2 AA
  (Web Content Accessibility Guidelines). Le focus du clavier est visible.
- **F-ACC-04** Un libellé écrit accompagne l'icône d'une action principale.
- **F-ACC-05** Aucune action n'est réservée à un raccourci, au survol, au clic droit ou à un
  glisser précis.
- **F-ACC-06** L'éditeur demande une confirmation avant toute perte de données.
- **F-ACC-07** Un parcours guidé couvre quatre tâches : ouvrir un projet, dessiner, compiler,
  proposer la publication.
- **F-ACC-08** L'éditeur fonctionne dans les versions courantes de Firefox, Chrome, Edge et
  Safari, sur un ordinateur. Le téléphone et la tablette sont hors périmètre de la première
  version.

## Créer une topo

- **F-NEW-01** Une topo neuve se crée toujours à partir d'un objet existant de ngkarst. Underock
  n'offre aucune création sans cet objet.
- **F-NEW-02** La création est possible quand un objet parent de cet objet est rattaché à un
  dossier d'un projet existant. La topo neuve se place dans ce dossier.
- **F-NEW-03** ngkarst affiche alors un bouton « Créer la topo » sur l'objet, si l'utilisateur a
  le rôle éditeur ou responsable sur le projet.
- **F-NEW-04** La création se fait dans un brouillon. Elle suit ensuite le parcours ordinaire :
  versions, proposition, validation.
- **F-NEW-05** Underock ne crée jamais de dépôt Gitea.
- **F-NEW-06** Chaque projet peut avoir son modèle de topo neuve : les fichiers de départ
  (`thconfig`, `.th`, `.th2`) et le chargement du layout partagé du projet. (ouvert)
  L'emplacement et la forme de ce modèle dans le dépôt.
- **F-NEW-07** Underock déduit le dossier de la topo neuve. Il ne demande aucun champ nouveau à
  ngkarst. L'objet parent est une cavité, un réseau ou une zone karstique. Underock prend les
  topos déjà publiées sous ce parent et retient leur dossier commun.
- **F-NEW-08** (ouvert) Le cas où la déduction ne donne pas un dossier unique : topos du parent
  dans plusieurs dossiers sans ancêtre utile, ou dans plusieurs projets.

## Validation

L'utilisateur a validé le 18 décembre 2026 les exigences F-ENT-02, F-EDI-06, F-COL-02, F-COL-06,
F-VER-10, F-VER-13, F-DRO-03, F-DRO-05 et F-ACC-08, et la liste « Hors périmètre » ci-dessous,
avec la création d'une topo décrite ci-dessus (F-NEW-01, F-NEW-02, F-NEW-05 à F-NEW-07).
F-NEW-03 et F-NEW-04 sont des propositions du rédacteur, à confirmer.

## Hors périmètre de la première version

- Créer un dépôt de topos neuf, ou une topo sans objet ngkarst de départ (F-NEW-01, F-NEW-05).
- Éditer un projet hébergé ailleurs que sur `archive.cds74.org`.
- Travailler sans connexion pendant une longue durée.
- Compiler dans le navigateur.
