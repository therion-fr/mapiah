<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# Plan de développement

Le ticket #9 cadre l'éditeur Therion en ligne. Ce plan liste les étapes et leur état. Il ne donne
aucune durée : les prototypes de l'étape 0 les conditionnent.

Dépôts concernés : ce fork (Mapiah web), un dépôt neuf (serveur et coque), `CDS74/ngkarst` (OIDC,
rôles, bouton), `CDS74/thkit` (opérations de forge), `SCASSE/bertrand_2008_2023` (mise en place de
`thkit`).

## Étapes

| Étape | Objet | Dépôts | Dépend de | État |
|---|---|---|---|---|
| 0 | Cadrage : spécifications, ADR, prototypes A et B, proposition à l'amont | fork | — | en cours |
| 1 | Socle : dépôt neuf, OIDC et rôles dans ngkarst, bouton Éditer, coque en lecture | neuf, ngkarst | 0, décisions ouvertes | à faire |
| 2 | Brouillons, versions, historique, propositions ; `thkit` dans `bertrand_2008_2023` | neuf, thkit, SCASSE | 1 | à faire |
| 3 | Compilation en bac à sable ; aperçus PDF et 3D, erreurs, différences | neuf | 1 | à faire |
| 4 | Mapiah web embarqué, une personne par fichier ; commence avec l'étape 1 | fork, amont, neuf | 0 | à faire |
| 5 | Édition simultanée : texte, puis dessin, puis annulation par personne | fork, neuf | 4, prototype B | à faire |
| 6 | Accessibilité vérifiée, guide en français, étude WebAssembly | tous | 5 | à faire |

```mermaid
flowchart LR
    e0["0 cadrage"] --> e1["1 socle"]
    e1 --> e2["2 brouillons"]
    e1 --> e3["3 compilation"]
    e0 --> e4["4 Mapiah web"]
    e1 --> e4
    e4 --> e5["5 simultané"]
    protoB["prototype B"] --> e5
    e2 --> e6["6 ouverture"]
    e3 --> e6
    e5 --> e6
```

Les étapes 2, 3 et 4 avancent en parallèle. L'étape 4 commence avec l'étape 1 : la coque n'a pas
d'éditeur de texte provisoire. La première version complète arrive à la fin de l'étape 5.
L'échéance est le premier trimestre 2027.

## Tickets

Le ticket chapeau est CDS74/underock#1. Il liste les mêmes tickets, avec leur état.

| Étape | Ticket | Objet | Dépend de |
|---|---|---|---|
| 0 | #9 | Cadrage, spécifications et prototypes | — |
| 0 | #16 | Prototype B : édition simultanée d'un .th2 | #12 |
| 1 | CDS74/ngkarst#755 | Fournisseur OIDC pour Underock | — |
| 1 | CDS74/ngkarst#756 | Rôles éditeur et responsable par dépôt de topos | — |
| 1 | CDS74/ngkarst#757 | Boutons « Éditer » et « Créer la topo » vers Underock | CDS74/ngkarst#756 |
| 1 | CDS74/thkit#36 | Git LFS dans la chaîne de publication | — |
| 1 | SCASSE/sous-dine#10 | Migrer les images de fond vers Git LFS | CDS74/thkit#36 |
| 1 | SCASSE/bertrand_2008_2023#3 | Migrer les images de fond vers Git LFS | CDS74/thkit#36, SCASSE/sous-dine#10 |
| 1 | CDS74/underock#2 | Amorçage du dépôt : structure, licence, CI, image de conteneur | — |
| 1 | CDS74/underock#3 | Connexion par ngkarst (OIDC) et session | CDS74/underock#2, CDS74/ngkarst#755 |
| 1 | CDS74/underock#4 | Projets : accueil, droits, arbre des fichiers en lecture | CDS74/underock#3, CDS74/ngkarst#756 |
| 1 | CDS74/underock#14 | Images de fond par Git LFS, chargées à la demande | CDS74/underock#4, SCASSE/sous-dine#10 |
| 1 | CDS74/underock#15 | Déploiement sur vps2, à underock.cds74.org | CDS74/underock#2 |
| 2 | CDS74/thkit#35 | thkit-forge : branches et pull requests | — |
| 2 | SCASSE/bertrand_2008_2023#4 | Mettre en place thkit : workflows et issue de suivi | — |
| 2 | CDS74/underock#5 | Brouillons, versions et historique | CDS74/underock#4, CDS74/thkit#35 |
| 2 | CDS74/underock#6 | Propositions et validation, dans Underock ou dans Gitea | CDS74/underock#5, CDS74/thkit#35, SCASSE/bertrand_2008_2023#4 |
| 3 | CDS74/underock#7 | Service de compilation en bac à sable | CDS74/underock#4 |
| 3 | CDS74/underock#8 | Aperçus : PDF, modèle 3D, erreurs liées aux lignes | CDS74/underock#7 |
| 3 | CDS74/underock#9 | Différences entre versions : fichiers, texte et aperçus | CDS74/underock#8, CDS74/underock#5 |
| 4 | #11 | Compiler Mapiah pour le web : constantes entières et dossier web/ | — |
| 4 | #12 | Interface de plateforme à la place de Platform | #11 |
| 4 | #13 | Interface de système de fichiers | #12 |
| 4 | #14 | Service Therion remplaçable, variante sans isolate, absences du web | #13 |
| 4 | #15 | Protocole entre la coque d'Underock et Mapiah web | #12 |
| 4 | CDS74/underock#47 | API de fichiers d'un brouillon : liste, octets exacts, création, suppression, déplacement | CDS74/underock#13 |
| 4 | #34 | Système de fichiers distant d'Underock | #13, CDS74/underock#47 |
| 4 | #35 | Ouvrir `sous-dine` dans Mapiah web, et mesurer | #14, #34 |
| 4 | CDS74/underock#48 | Réglages de Mapiah par compte, côté serveur | — |
| 4 | #36 | Compiler depuis Mapiah web par la file d'Underock | #14, #34 |
| 4 | #38 | Enregistrement automatique dans Mapiah web | #36, #37, #50 |
| 4 | #51 | Réglages de Mapiah par compte, côté Mapiah web | #34, CDS74/underock#48 |
| 4 | #52 | Lignes, diagnostics, relecture et lecture seule demandés par la coque | #37, #38 |
| 4 | CDS74/underock#10 | Embarquer Mapiah web dans la coque | CDS74/underock#5, #14, #15, #34, #35 |
| 5 | #17 | Opérations partagées sur un .th2 et annulation par personne | #16, #13 |
| 5 | CDS74/underock#11 | Édition simultanée du texte | CDS74/underock#10, #16 |
| 5 | CDS74/underock#12 | Édition simultanée du dessin et annulation par personne | CDS74/underock#11, #17 |
| 6 | CDS74/underock#13 | Créer une topo depuis un objet ngkarst | CDS74/underock#5, CDS74/ngkarst#757 |
| 6 | CDS74/underock#16 | Accessibilité vérifiée, parcours guidé, guide en français | CDS74/underock#10 |
| 6 | CDS74/underock#17 | Étude : compilation Therion en WebAssembly | CDS74/underock#7 |

Le 22 décembre 2026, le ticket #13 a été coupé en quatre. Il garde l'interface et ses appelants dans
Mapiah. CDS74/underock#47 fournit l'API de fichiers du serveur. #34 écrit le système de fichiers
distant qui l'emploie. #35 ouvre un projet réel dans un navigateur et mesure.

Le même jour, le ticket #14 a été coupé en trois. Il garde les points d'accroche destinés à l'amont :
service Therion remplaçable, variante sans isolate, absences du web. CDS74/underock#48 garde les
réglages par compte sur le serveur. #36 écrit l'exécuteur distant, dans des fichiers propres au fork.
Les réglages distants ont ensuite leur propre ticket, #51.

Relevé du 23 décembre 2026 sur #34. Le système de fichiers distant est écrit, dans `lib/src/underock/`
et `lib/main_underock.dart`. L'essai s'est fait contre un vrai serveur Underock (`b3e87dd`), avec la
forge locale. Mapiah web a ouvert le projet de démonstration, affiché ses deux images de fond et
enregistré un `.th` et un `.th2`. Deux faits concernent les tickets suivants :

- La politique de sécurité du contenu d'Underock bloque Mapiah web : elle refuse WebAssembly
  (`script-src 'self'`) et l'élément `<base>` de la page (`base-uri 'none'`). L'essai l'a contournée
  dans le navigateur. CDS74/underock#10 doit l'adapter pour les pages de Mapiah.
- Une session expirée arrête la file d'écriture sans message : l'écran des états vient avec #37.

Relevé du 23 décembre 2026 sur #36. L'exécuteur distant est écrit, dans `lib/src/underock/`. Mapiah
web enregistre le brouillon, lance la compilation, suit la file, puis affiche le journal de Therion.
L'essai s'est fait contre un vrai serveur Underock (`bc5ce6d`) et un exécuteur `ngkarst-therion`,
dans Chromium et dans Firefox. Trois faits concernent les tickets suivants :

- `MPUnderockDraftSaver` enregistre le brouillon et nomme les fichiers absents du serveur. #37 et #38
  l'emploient aussi.
- Avant #38, une compilation vidait l'annulation des `.th2` modifiés, comme Ctrl+S.
- Un exécuteur local suffit pour `test/t4268_mp_underock_real_server_test.dart`. Sans exécuteur, ses
  deux tests de compilation sont ignorés.

Relevé du 23 décembre 2026 sur #38. L'enregistrement automatique est écrit, dans `lib/src/underock/`.
L'essai s'est fait contre un vrai serveur Underock et sa coque (`e8e8bf9`), dans Chromium et dans
Firefox : dessin, texte, annulation, rechargement, coupure, arrêt du serveur, session expirée et
conflit. Trois faits concernent la suite :

- `MPUnderockDrawingWriter` écrit un `.th2` sans vider son annulation. Mapiah le montre donc encore
  comme modifié. Seule la coque dit ce qui est sur le serveur.
- Une compilation et `document/flush` gardent aussi l'annulation.
- Écrire un `.th2` de 717 Ko bloque la page moins de 100 ms dans Chromium. La pause est donc la même
  pour tous les fichiers.

Relevé du 23 décembre 2026 sur #52. Mapiah web répond aux quatre groupes de messages `reveal`,
`diagnostics`, `reload` et `access`. L'essai s'est fait contre un vrai serveur Underock, sa coque
(`7c760d6`) et un exécuteur `ngkarst-therion`, dans Chromium et dans Firefox : « Aller à la ligne »,
erreurs d'une compilation, retour à une version, mise à jour avec et sans conflit, suppression du
brouillon, voile à 200 %. Trois faits concernent la suite :

- La relecture n'emploie pas `THProjectController.reloadProject()` : il abandonne toutes les
  modifications et ferme les onglets. `MPUnderockReload` relit fichier par fichier.
- Pendant une mise à jour en conflit, le voile reste jusqu'à la fin des choix. La lecture seule d'un
  seul fichier reste à faire, dans #56.
- Un glisser en cours au début de la lecture seule se termine, 3 secondes au plus, et sa modification
  compte.

Relevé du 23 décembre 2026 sur #51. Mapiah web garde ses réglages dans le compte de la personne, et
non plus dans le navigateur. L'essai s'est fait contre un vrai serveur Underock (`7c760d6`), dans
Chromium et dans Firefox : rechargement, deux comptes dans le même navigateur, deux onglets, session
expirée, serveur arrêté. Quatre faits concernent la suite :

- `MPUnderockSettingsStore` envoie seulement ce que la personne a changé. « Appliquer » sans
  changement n'envoie rien.
- Si la lecture échoue au démarrage, le brouillon s'ouvre, un message le dit et aucun réglage ne part.
- Restent dans la mémoire de l'onglet : les projets récents, la télémétrie, les dates de recherche de
  version, la fenêtre et les deux réglages de l'exécutable Therion.
- Un onglet ouvert ne voit pas les réglages changés dans un autre onglet : il les lit à son prochain
  chargement.

Relevé du 23 décembre 2026 sur #57 et #75, après le premier essai en ligne. Une image ajoutée à un
dessin part dans le brouillon, dans `img/` à côté du `.th2`, puis le dessin reçoit sa ligne. Seul le
menu de Mapiah s'ouvre au clic droit. Le menu d'un fichier de l'arbre ouvre la page des fichiers
d'Underock. Trois faits concernent la suite :

- Annuler retire la ligne du dessin. L'image reste dans le brouillon, où un autre dessin peut
  l'employer. « Fichiers du brouillon » la supprime.
- Le menu de Mapiah demande le presse-papiers au navigateur, qui peut demander à la personne. Après un
  refus, un message donne les touches. Ctrl+C, Ctrl+X et Ctrl+V ne demandent rien.
- L'arbre du projet n'ouvre son menu qu'au clic droit. Un bouton et un accès au clavier restent à
  proposer à l'amont.

Relevé du 25 décembre 2026 sur #66. Maj+↓ prend une seule ligne avec de vraies touches, dans
Chromium 159, dans le Firefox 159 de Playwright et dans le Firefox 162 de Mozilla. Le défaut vu
dans Firefox vient des touches de Playwright : le code de Mapiah ne change pas. Trois faits
concernent la suite :

- Flutter étend la sélection, puis demande au navigateur de ne rien faire. Avec une vraie touche, la
  demande arrive à temps. Avec Playwright dans Firefox, elle arrive trop tard, et Firefox déplace
  aussi la sélection.
- Maj+↑, Maj+← et Maj+→ sont faussés de la même façon. Un essai de ces touches dans Firefox
  demande `xdotool`.
- `packaging/web/check-keys.mjs` rejoue la mesure, à la main et hors de la CI.

Relevé du 25 décembre 2026 sur #54. Enregistrer un `.th2` garde son annulation. L'historique porte un
repère, et le dessin est modifié quand il n'est pas au repère. Seuls les tests automatiques le
vérifient : l'essai dans Underock reste à faire. Trois faits concernent la suite :

- `MPUnderockDrawingWriter` ne pose pas de repère et ne change pas. Quand la personne revient au
  repère, il rend au fichier les octets de son dernier Ctrl+S.
- La relecture d'un fichier et la fermeture de son onglet vident toujours l'historique.
- « Enregistrer sous » vide l'historique si le dossier change et qu'une étape contient une image.

Le déploiement demande aussi un ticket dans le dépôt Ansible du CDS74 : il reste à créer.

## Étape 0 : détail

| Tâche | État |
|---|---|
| Spécification fonctionnelle ([spec-editeur.md](../specs/spec-editeur.md)) | écrite et validée, deux points ouverts (F-NEW-06, F-NEW-08), deux à confirmer (F-NEW-03, F-NEW-04) |
| Spécification technique ([spec-technique.md](../specs/spec-technique.md)) | écrite, des points ouverts |
| ADR-0001 à ADR-0008 | écrits |
| Prototype A, Mapiah en Flutter web ([étude](../etudes/prototype-a-flutter-web.md)) | compile (#11) et démarre dans un navigateur (#14) ; l'ouverture d'un projet reste à faire (#34, #35) |
| Prototype B, édition simultanée d'un `.th2` ([étude](../etudes/prototype-b-edition-simultanee.md)) | mesuré (#16) ; l'[ADR-0018](../adr/0018-modele-edition-simultanee.md) est acceptée ; l'essai dans Mapiah web reste à faire (#17) |
| Proposition à l'amont ([texte](proposition-amont-cible-web.md)) | publiée : rsevero/mapiah#60, réponse attendue |

## Décisions prises le 18 décembre 2026

- Hébergement sur vps2, à l'adresse underock.cds74.org, licence AGPL-3.0-only, nom Underock
  (ADR-0007).
- Un seul dépôt public pour le serveur et la coque web : `CDS74/underock`.
- Échéance : premier trimestre 2027, pour la première version complète, jusqu'à l'étape 5.
- Pas d'éditeur de texte provisoire dans la coque : Mapiah web commence tout de suite. L'étape 4
  démarre donc avec l'étape 1, sans attendre les étapes 2 et 3.
- Le portage web commence dans `saas` sans attendre la réponse de l'amont à rsevero/mapiah#60
  (ADR-0006, amendé).
- Les images de fond lourdes sortent de git, vers Git LFS de Gitea (ADR-0008).
- Une proposition se valide dans Underock ou dans Gitea.
- Le dossier `SOUS-DINE/` de `bertrand_2008_2023` n'est pas masqué.
- Les exigences « à valider » de la spécification fonctionnelle sont validées. F-NEW-03 et
  F-NEW-04, ajoutées ensuite par le rédacteur, restent à confirmer.
- Une topo neuve se crée à partir d'un objet existant de ngkarst (F-NEW-01, F-NEW-02, F-NEW-05 à
  F-NEW-07).

## Décisions qui restent à l'utilisateur

1. Le moyen de garder alignés le rôle responsable de ngkarst et le droit de fusion de Gitea.
2. Le seuil et la migration des images vers Git LFS.
3. L'emplacement du modèle de topo neuve dans un dépôt (F-NEW-06), et le cas sans dossier unique
   (F-NEW-08).
4. La confirmation de F-NEW-03 (bouton « Créer la topo » dans ngkarst) et de F-NEW-04 (création
   dans un brouillon).

## Risques

| Risque | Effet | Parade |
|---|---|---|
| L'échéance du premier trimestre 2027 couvre l'étape 5 | retard probable si un prototype échoue | finir les prototypes A et B en premier ; revoir l'échéance à leur issue |
| L'amont demande une autre forme pour les interfaces | code du fork à reprendre | interfaces petites, dans des fichiers neufs ; suivre rsevero/mapiah#60 |
| Pas d'identifiant stable dans un `.th2` | le dessin simultané est fragile | table d'identifiants sur le serveur (ADR-0018) ; à confirmer dans Mapiah web (#17) |
| Dépôts lourds (212 et 231 Mo) | premier chargement long | charger à la demande ; ADR-0008 |
| Deux techniques d'interface dans une page | accessibilité incohérente | protocole entre la coque et Mapiah web (T-MAP-06, [ADR-0019](https://archive.cds74.org/CDS74/underock/src/branch/main/docs/adr/0019-mapiah-web-iframe.md)) |
| Code exécuté à la compilation | fuite ou abus | bac à sable (ADR-0005), projets privés |
