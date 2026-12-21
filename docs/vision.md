# Vision produit

Application d'organisation du quotidien. Elle réduit la charge mentale : savoir quoi faire, quand, et ce qui suit, sans ajouter de pression.

## Les six piliers

### 1. Organiser son quotidien
Transformer tâches, rendez-vous et obligations en un planning visuel facile à comprendre.
**Objectif** : savoir quoi faire, quand le faire et ce qui arrive ensuite.

### 2. Mieux percevoir le temps
Minuteurs visuels, estimations de durée, rappels.
**Objectif** : aider à gérer la perception du temps, les retards et les transitions entre activités.

### 3. Faciliter le démarrage des tâches
Décomposer une tâche complexe en petites étapes concrètes.
**Objectif** : réduire la difficulté à commencer et le sentiment d'être dépassé.

### 4. Construire des routines
Habitudes quotidiennes : réveil, préparation, repas, travail, coucher.
**Objectif** : réduire la charge mentale liée aux décisions répétitives.

### 5. Vider son esprit et organiser ses idées
Capturer rapidement pensées, tâches et idées dans une liste, puis les organiser.
**Objectif** : éviter de tout garder en mémoire.

### 6. Favoriser le bien-être
Suivi de l'humeur, bilans quotidiens, planning adapté à l'énergie.
**Objectif** : mieux comprendre son fonctionnement et éviter que l'organisation devienne une source de pression.

## Principes de conception

- Visuel d'abord : peu de texte, informations lisibles d'un coup d'œil.
- Une seule chose à faire à la fois à l'écran quand c'est possible.
- Ton bienveillant : pas de culpabilisation sur les retards ou les tâches non faites.
- Saisie rapide : capturer une idée en quelques secondes.
- Accessibilité soignée (Dynamic Type, VoiceOver, contrastes, réduction des animations).

## Premier écran : le profil

Avant tout, un court questionnaire optionnel (prénom ou surnom, date de naissance facultative, situation, enfants à charge, rythme, difficultés) pour adapter les programmes. Voir [specs/profil-onboarding.md](specs/profil-onboarding.md).

## Point d'entrée : l'objectif guidé

L'utilisateur écrit librement ce qu'il veut (même vaguement), puis l'app pose quelques questions pour structurer l'idée et propose un plan dans l'emploi du temps. Voir [specs/objectif-guide.md](specs/objectif-guide.md).

## Découpage retenu

| Version | Contenu |
|---|---|
| v1 (iPhone) | Objectif guidé (saisie libre + questions, règles locales), capture rapide (5), tâches et planning du jour (1), minuteur visuel et durées estimées (2), tâche décomposée en étapes (3) |
| v2 | Routines (4), rappels et notifications, comptes et synchronisation |
| v3 | Humeur, bilans, planning selon l'énergie (6), raccourcis Siri |
| Plus tard | iPad, Apple Watch, Mac, collaboration, abonnement |

## Questions ouvertes

- Nom de l'application.
- Public visé : tout le monde, ou des personnes avec des difficultés d'organisation précises ?
- Contenu gratuit et contenu payant (abonnement).
