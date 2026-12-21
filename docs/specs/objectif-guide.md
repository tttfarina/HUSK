# Spec : Objectif guidé (saisie libre + questions cadrées)

Plateforme : iOS (iPhone), v1. Point d'entrée de l'app après le [profil](profil-onboarding.md). Relie les piliers 1, 2, 3 et 4 de [docs/vision.md](../vision.md).

## Objectif
L'utilisateur écrit librement ce qu'il veut faire, même vaguement (ex. « J'aimerais organiser des sessions de travail pour atteindre tel objectif »). L'app pose ensuite quelques questions courtes, une à la fois, puis propose un plan : étapes, durées, créneaux.

## Principe central : l'IA choisit, elle n'invente pas

L'IA ne rédige ni questions, ni plan, ni texte affiché. Tout le contenu est **écrit à l'avance** par nous, relu, traduit et testé. L'IA ne fait que des **choix dans des listes fermées** :

1. **Classer** la demande dans un type de la liste.
2. **Choisir** quelles questions de la banque poser, et dans quel ordre.
3. **Préremplir** des réponses que l'utilisateur a déjà données dans son texte.
4. **Choisir** un modèle de plan dans la liste et le paramétrer (valeurs bornées).

Conséquences : comportement prévisible et testable, pas de dérive de ton ni de contenu inattendu, textes déjà traduits, coût et délai réduits, et une réponse invalide est détectable automatiquement.

## Parcours

1. **Saisie libre** : grand champ d'accueil, invite du type « Qu'est-ce que tu veux mettre en place ? ». Aucun format imposé.
2. **Analyse** : le texte (et un résumé anonymisé du profil) part au backend. L'IA renvoie un choix structuré (voir « Contrat »).
3. **Questions** : une par écran, tirées de la banque, avec « Passer » et retour arrière. Barre de progression discrète. Les questions dont la réponse est déjà connue sont sautées ou affichées préremplies pour confirmation.
4. **Proposition** : le plan, construit à partir d'un modèle fixe et des réponses. Tout est modifiable.
5. **Validation** : enregistré dans le planning, ou gardé en brouillon.

## Types de demande (liste fermée, v1)

| Identifiant | Exemple | Modèle de plan |
|---|---|---|
| `goal` | « Préparer mon examen » | `plan.goal_sessions` |
| `work_sessions` | « Organiser des sessions de travail » | `plan.recurring_sessions` |
| `complex_task` | « Faire ma déclaration d'impôts » | `plan.task_breakdown` |
| `routine` | « Mieux gérer mes matins » | `plan.routine` |
| `appointment` | « Dentiste jeudi » | `plan.appointment` |
| `vague` | « Je dois m'y mettre » | aucun : une question de clarification, sinon note |
| `unknown` | texte hors sujet ou incompréhensible | aucun : demande de reformulation, ou note |

## Banque de questions (liste fermée)

Chaque question a : un **identifiant stable**, un texte FR/EN, un type de réponse borné, les types de demande où elle s'applique, une **priorité**, et les informations qu'elle fournit (`provides`). La liste ci-dessous est la base de la v1, à compléter par relecture.

| Id | Question (résumé) | Réponse | Types |
|---|---|---|---|
| `q.deadline` | Pour quand ? | date, ou « pas d'échéance » | goal, complex_task |
| `q.outcome` | Qu'est-ce qui montrera que c'est réussi ? | choix proposés + texte court | goal |
| `q.weekly_time` | Combien de temps par semaine ? | durée (tranches) | goal, work_sessions |
| `q.session_length` | Durée d'une session ? | 15 / 25 / 45 / 60 / 90 min | work_sessions, goal |
| `q.frequency` | Combien de fois par semaine ? | 1 à 7 | work_sessions, routine |
| `q.days` | Quels jours ? | jours de la semaine | work_sessions, routine |
| `q.energy_slot` | À quel moment es-tu le plus en forme ? | matin / après-midi / soir | work_sessions, goal |
| `q.breaks` | Veux-tu des pauses guidées ? | oui / non | work_sessions |
| `q.blocker` | Qu'est-ce qui bloque aujourd'hui ? | choix : démarrer, durée, distractions, motivation, autre | goal, complex_task |
| `q.first_step` | Quelle serait la plus petite première étape ? | texte court, ou « aide-moi » | complex_task |
| `q.est_duration` | Combien de temps ça prend, selon toi ? | durée | complex_task, appointment |
| `q.fear` | Qu'est-ce qui rend ça difficile ? | choix | complex_task |
| `q.wake_time` | À quelle heure te lèves-tu ? | heure | routine |
| `q.routine_steps` | Que fais-tu d'habitude ? | liste à cocher de gestes courants + ajout | routine |
| `q.time_sink` | Qu'est-ce qui prend trop de temps ? | choix | routine |
| `q.date_time` | Quand exactement ? | date et heure | appointment |
| `q.travel` | Temps de trajet ? | durée | appointment |
| `q.reminder` | Quand te rappeler ? | 1 jour avant / 1 h avant / 15 min avant | appointment |
| `q.clarify` | Peux-tu préciser en quelques mots ? | texte court | vague |

Règles : les identifiants ne changent jamais une fois publiés ; une question n'est ajoutée ou modifiée que par un changement du dépôt (relu, testé, traduit).

## Modèles de plan (liste fermée)

Chaque modèle est un gabarit fixe d'étapes avec des paramètres bornés (durée d'une session de 5 à 180 min, 1 à 14 sessions par semaine, horizon de 1 à 26 semaines, etc.). Les modèles : `plan.goal_sessions`, `plan.recurring_sessions`, `plan.task_breakdown`, `plan.routine`, `plan.appointment`.

La **décomposition d'une tâche en étapes** (pilier 3) est le seul endroit où du contenu pourrait être généré. En v1, elle repose sur des **gabarits d'étapes** par catégorie de tâche (administratif, ménage, rédaction, étude, achat, démarche en ligne…). L'IA choisit la catégorie ; les étapes viennent du gabarit. Toute génération libre d'étapes est une évolution ultérieure, avec validation (longueur, nombre, vocabulaire) et relecture par l'utilisateur.

## Contrat IA ↔ backend (JSON strict)

Le backend demande au modèle de répondre uniquement avec un objet de ce type (mode de sortie structurée / schéma JSON) :

```json
{
  "schema_version": 1,
  "request_type": "work_sessions",
  "confidence": 0.82,
  "question_ids": ["q.session_length", "q.frequency", "q.energy_slot"],
  "prefilled": [
    { "question_id": "q.frequency", "value": 3 }
  ],
  "plan_template": "plan.recurring_sessions",
  "plan_params": { "session_minutes": 45, "per_week": 3 }
}
```

Validation **sur le backend puis sur l'app** (les deux, sans faire confiance à l'IA) :
- `request_type`, `plan_template`, chaque `question_id` doivent exister dans les listes ci-dessus.
- Chaque question doit s'appliquer au type détecté ; au plus 5 questions ; pas de doublon.
- `prefilled` : la valeur doit respecter le type de réponse de la question (borne, énumération). Une valeur préremplie est **confirmée** par l'utilisateur, jamais appliquée en silence si `confidence` est basse. **Les questions à texte libre (`q.first_step`, `q.clarify`, `q.outcome`) ne sont jamais préremplies par l'IA** (décision du 2026-12-21). Au plus 5 valeurs préremplies.
- `plan_params` : bornes strictes ; hors bornes = rejeté.
- Un champ inconnu, une valeur hors liste ou un JSON invalide : **rejet complet**, une nouvelle tentative, puis repli.
- Aucun texte libre de l'IA n'est affiché à l'utilisateur.

Instruction donnée à l'IA : le prompt contient la liste des types, la banque de questions (identifiant + description + types) et les modèles de plan ; il interdit toute autre sortie. Le prompt est versionné dans le dépôt et testé sur un jeu de phrases d'exemple.

## Repli sans IA (réseau absent, erreur, rejet, consentement refusé)
Un **sélecteur local à règles** (mots-clés, puis choix manuel) :
- L'app propose directement la liste des types (« Qu'est-ce que tu veux faire ? : un objectif, des sessions de travail, une tâche, une routine, un rendez-vous ») ;
- puis enchaîne les questions de la banque pour ce type, dans l'ordre de priorité.
Le parcours fonctionne donc entièrement sans IA, avec un peu moins de personnalisation. L'IA est un accélérateur, pas une dépendance.

## Règles de conception
- Une question à la fois, courte, langage simple.
- Maximum 5 questions pour un parcours standard.
- Rien d'obligatoire : l'utilisateur peut arrêter à tout moment ; ce qu'il a donné devient un brouillon ou une note.
- Ton bienveillant, sans jugement ni injonction, garanti par des textes écrits à l'avance.
- Les estimations de durée sont des propositions modifiables.

## Architecture (rappel)
- **La clé OpenRouter ne vit jamais dans l'app iOS** : l'app appelle un backend proxy qui détient la clé, authentifie l'utilisateur, limite le débit et plafonne les coûts.
- Modèle d'IA configurable côté backend. La génération est isolée derrière un protocole `QuestionPlanner` (implémentations : IA via backend, sélecteur local).
- **Vie privée** : envoyer seulement le texte saisi et un résumé anonymisé du profil (voir spec profil). Consentement avant le premier envoi. Politique de confidentialité exigée par l'App Store.
- **Coût** : entrée courte, sortie très courte (un petit JSON) : coût par parcours faible. Quota par utilisateur à définir.
- Le catalogue (types, questions, modèles) est versionné ; l'app et le backend partagent la même version (`schema_version`).

## Modèle de données (esquisse)
- `Objectif` : texte d'origine, `request_type`, réponses (par `question_id`), état (brouillon, validé), dates.
- `Reponse` : `question_id`, valeur typée, origine (utilisateur, préremplie confirmée, passée).
- `Plan` : modèle utilisé, paramètres, étapes (titre, durée estimée, créneau proposé).

## Critères d'acceptation
- [ ] L'écran d'accueil présente le champ de saisie libre en premier.
- [ ] Aucun texte affiché à l'utilisateur ne provient directement de l'IA.
- [ ] Un type, une question ou un modèle absent des listes est rejeté.
- [ ] Au plus 5 questions, toutes applicables au type détecté, sans doublon.
- [ ] Les informations déjà présentes dans le texte ne sont pas redemandées, ou sont proposées préremplies à confirmer.
- [ ] Une seule question par écran, avec « Passer » et retour arrière.
- [ ] Une valeur préremplie hors bornes est refusée.
- [ ] Sans réseau, en cas d'erreur, de rejet ou de consentement refusé, le sélecteur local mène au même parcours de questions.
- [ ] Quitter en cours de route conserve le texte et les réponses (brouillon).
- [ ] Le plan final est modifiable avant validation, puis apparaît dans le planning du jour.
- [ ] Aucune clé API dans le code ni les ressources de l'app iOS.
- [ ] Un consentement est demandé avant le premier envoi de texte au service.
- [ ] Accessible : VoiceOver, Dynamic Type ; textes en français et en anglais.

## Tests attendus
- Validation du contrat : JSON valide, champ inconnu, identifiant inexistant, question hors type, plus de 5 questions, valeur hors bornes, JSON mal formé (faux service, sans réseau réel).
- Sélection locale des questions par type, ordre de priorité, saut des questions déjà connues.
- Construction de chaque modèle de plan à partir de réponses complètes, partielles ou absentes.
- Repli : réseau absent, délai dépassé, consentement refusé.
- **Jeu d'évaluation du prompt** (côté backend) : une cinquantaine de phrases d'exemple (vagues, précises, très courtes, hors sujet, dans les deux langues) avec le résultat attendu ; mesure du taux de bonne classification et de JSON valide, à relancer à chaque changement de prompt ou de modèle.

## Hors périmètre (v1)
Conversation libre type chatbot, texte ou questions générés par l'IA, génération libre d'étapes, replanification automatique, partage du plan, synchronisation.

## Questions ouvertes
- Relire et compléter la banque de questions : faut-il en ajouter, en retirer, en reformuler ?
- Quelles catégories de tâches pour les gabarits d'étapes de la décomposition ?
- Quel modèle OpenRouter (coût, fiabilité en sortie JSON structurée, français) ?
- Langage et hébergement du backend proxy.
- Quota gratuit par utilisateur avant l'abonnement.
- Créneaux dans le calendrier iOS (EventKit) ou planning interne seulement ?
- Une note de la capture rapide peut-elle être « développée » avec ce parcours ?
