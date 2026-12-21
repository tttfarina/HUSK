# Spec : Profil et questionnaire d'accueil

Plateforme : iOS (iPhone), v1. Premier écran après l'installation, avant l'[objectif guidé](objectif-guide.md).

## Objectif
Mieux connaître la personne pour adapter les plannings, les durées proposées, le ton et les rappels. Le questionnaire est court, bienveillant, et entièrement passable.

## Principes
- **Tout est optionnel**, sauf un prénom ou surnom (utilisé pour s'adresser à la personne). Chaque question a « Passer » ou « Je préfère ne pas répondre ».
- **Une question par écran**, 2 minutes maximum au total. Barre de progression discrète.
- **Modifiable à tout moment** depuis un écran « Mon profil ». Le profil évolue : un rappel doux propose de le revoir de temps en temps.
- **Minimisation** : on ne demande que ce qui change réellement ce que l'app propose. Chaque question doit pouvoir répondre à « à quoi ça sert ? », et cette raison est affichée sous la question.
- **Pas de jugement, pas de diagnostic.** L'app n'en tire aucune conclusion médicale.

## Questions proposées (v1)

### Identité
| Question | Type | Usage |
|---|---|---|
| Comment veux-tu qu'on t'appelle ? | texte court (prénom ou surnom), **obligatoire** | S'adresser à la personne |
| Date de naissance (optionnel) | date, ou « préférer ne pas dire » | Adapter les propositions à l'âge, petites surprises (anniversaire). Seul le jour et le mois suffisent pour les surprises. |

### Situation de vie
| Question | Type | Usage |
|---|---|---|
| Ta situation principale | choix multiples : études, travail, recherche d'emploi, au foyer, retraite, autre | Types de journées et de plannings |
| Enfants à charge | nombre (0, 1, 2, 3+) | Contraintes horaires (école, crèche, sorties), routines familiales |
| Âge des enfants (si au moins un) | tranches : 0-3, 4-6, 7-11, 12-17 | Durée des routines du matin et du soir |
| Vis-tu seul(e) ou avec d'autres personnes ? | choix | Partage des tâches, présence ou non de rythmes imposés |

### Rythme et énergie
| Question | Type | Usage |
|---|---|---|
| Heure de réveil et de coucher habituelles | deux heures | Fenêtre du planning |
| Moment où tu as le plus d'énergie | matin, après-midi, soir, variable | Placer les tâches difficiles |
| Heures de travail ou d'études fixes | plages par jour de semaine | Créneaux déjà occupés |
| Temps de trajet quotidien | durée | Transitions et départs |

### Ce qui est difficile (aide à choisir les fonctions mises en avant)
Choix multiples : commencer une tâche, perception du temps, ne pas se laisser dépasser, tenir une routine, tout garder en tête, gérer l'énergie. Aucune réponse n'est obligatoire.

### Préférences
| Question | Type | Usage |
|---|---|---|
| Rappels | peu, normal, beaucoup | Fréquence des notifications |
| Ton | doux, neutre, motivant | Messages de l'app |

## Données et vie privée
- **Stockage local d'abord** (SwiftData), sur l'appareil. Synchronisation avec le backend seulement avec un compte et un consentement explicite.
- **Données sensibles** : la situation familiale et l'âge des enfants relèvent de la vie privée. Les enfants ne sont **jamais identifiés** : seulement un nombre et des tranches d'âge, pas de prénom ni de date de naissance.
- **Envoi à l'IA (OpenRouter)** : n'envoyer que ce qui est utile à la tâche, sous forme de **résumé anonymisé** du profil (ex. « 2 enfants de 4 à 11 ans, plus d'énergie le matin »), sans nom, sans date de naissance exacte, sans identifiant. Le prénom peut être ajouté dans la réponse par l'app, pas par le service.
- **Consentement** : écran clair expliquant ce qui est collecté, pourquoi, où c'est stocké, et si un texte est envoyé à un service tiers. Consentements distincts : (1) enregistrer le profil sur l'appareil, (2) l'envoyer au serveur, (3) l'utiliser pour personnaliser l'IA.
- **Droits** : exporter et supprimer toutes ses données depuis l'app (RGPD, et exigence de l'App Store sur la suppression de compte).
- **Âge** : le consentement numérique en France est à 15 ans. Si la date de naissance indique moins de 15 ans, ne pas envoyer de données au serveur sans accord d'un parent, ou limiter l'app à l'usage local. À valider.
- **Politique de confidentialité** et fiche « App Privacy » de l'App Store à préparer avant la publication.

## Utilisation du profil
- Le `QuestionPlanner` reçoit le profil pour ne pas redemander ce qui est connu (ex. horaires de travail) et pour proposer des durées réalistes.
- Les plannings tiennent compte des créneaux fixes, des temps de trajet et du moment d'énergie.
- Le ton et la fréquence des rappels suivent les préférences.
- Surprises : une attention discrète à l'anniversaire, désactivable.

## Critères d'acceptation
- [ ] Le seul champ obligatoire est le prénom ou surnom.
- [ ] Chaque autre question peut être passée, et passer ne bloque jamais la suite.
- [ ] Le questionnaire est interrompu puis repris sans perdre les réponses.
- [ ] Chaque question affiche à quoi sert la réponse.
- [ ] Le profil s'affiche et se modifie depuis « Mon profil ».
- [ ] Aucun enfant n'est identifié par son nom ni sa date de naissance.
- [ ] Le profil fonctionne hors ligne et reste sur l'appareil tant qu'aucun consentement d'envoi n'est donné.
- [ ] Le texte envoyé à l'IA ne contient ni prénom, ni date de naissance, ni identifiant.
- [ ] Export et suppression des données disponibles dans l'app.
- [ ] Accessible : VoiceOver, Dynamic Type, textes en français et en anglais.

## Tests attendus (logique)
- Validation : prénom obligatoire, autres champs facultatifs, dates et nombres invalides.
- Conversion du profil en résumé anonymisé : aucune donnée directe ne fuit.
- Sauvegarde et reprise d'un questionnaire partiel.
- Suppression complète du profil.

## Hors périmètre (v1)
Diagnostics ou questionnaires médicaux, profils multiples (famille), photo de profil, import depuis les contacts ou la santé Apple.

## Questions ouvertes
- Les questions sur les enfants sont-elles utiles dès la v1, ou à demander plus tard quand une routine familiale est créée ?
- Garde-t-on la question « ce qui est difficile », qui oriente beaucoup l'app mais touche à l'intime ?
- Âge minimum d'utilisation de l'app (13 ans ? 15 ans ?) et traitement des mineurs.
- Le profil sert-il à d'autres plateformes (Android, web) via le compte ?
