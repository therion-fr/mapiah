<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
# ADR-0008 — Les images de fond lourdes sortent de git

- **Statut** : accepté
- **Date** : 2026-12-18
- **Ticket** : #9

## Contexte

Les deux dépôts du SCASSE pèsent 212 et 231 Mo d'arbre de travail, et 153 et 163 Mo de `.git`. Les
plus gros fichiers sont des images : une photo de 13,4 Mo, des `.pnm` de 4,6 à 7,7 Mo. Aucun des
deux dépôts n'emploie Git LFS. Underock garde un clone de chaque projet et un arbre de travail par
brouillon ouvert. Le navigateur charge les images de fond d'un `.th2`.

## Décision

Les images de fond lourdes sortent de git, vers Git LFS (Large File Storage) de Gitea. Git garde
un pointeur à la place de chaque image. Gitea garde l'image, rangée par son empreinte.

## Conséquences

- Un clone et un brouillon deviennent légers.
- Les chemins ne changent pas : aucun `.th2` ni `thconfig` n'est modifié.
- Une image reste versionnée : chaque commit désigne la version de l'image qu'il emploie.
- Un topographe qui travaille avec git installe `git-lfs` une fois. Sans lui, il voit le pointeur
  à la place de l'image.
- La CI `thkit` active LFS à la récupération du dépôt. Des images servent à la compilation :
  `map-image` dans des `thconfig`, `bitmap` dans un `.th`.
- Gitea garde chaque version d'une image en entier.
- L'historique des dépôts garde les anciennes images, sauf réécriture. Une réécriture change tous
  les identifiants de commit : elle demande une décision à part.
- À vérifier avant la migration : LFS est activé sur `archive.cds74.org`, et vps2 a la place.
- Restent ouverts : le seuil qui définit « lourde », la migration des deux dépôts, et la
  conversion des `.pnm` en PNG (110 Mo sur 189 Mo d'images dans `sous-dine`).
- Alternative écartée : un stockage propre à Underock. Les utilisateurs de git auraient besoin
  d'un outil neuf pour obtenir les images.
- Alternative écartée : les documents de ngkarst. L'image ne serait plus liée à une version du
  projet.
