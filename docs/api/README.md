# API du backend

Contrat de référence : [`openapi.yaml`](openapi.yaml) (OpenAPI 3.1). Il est rédigé avant le code et sert aux trois clients (iOS, Android, web). Toute modification est notée dans `docs/decisions.md`.

## Principes

- **Versionnement** : `/v1` dans le chemin. Ajouter un champ optionnel ou un endpoint ne change pas la version ; retirer ou changer le sens d'un champ crée `/v2`, et `/v1` reste servi tant que des apps l'utilisent (en-têtes `Deprecation` / `Sunset`). `info.version` suit le contrat (semver).
- **`schema_version`** : version unique du catalogue (types de demande, banque de questions, modèles de plan) et du contrat de l'analyse IA. L'app la lit dans `GET /v1/catalog`, l'envoie dans `POST /v1/ai/analyze-goal`, et le backend peut en supporter plusieurs à la fois. Une version non supportée donne `422 unsupported_schema_version` : l'app rafraîchit le catalogue ou utilise son repli.
- **Authentification** : jeton Bearer (JWT Supabase Auth). La connexion Apple, Google ou e-mail se fait avec le SDK Supabase, hors de ce contrat. Seuls `GET /health` et `GET /catalog` sont publics.
- **Le catalogue ne contient aucun texte affiché** : seulement identifiants, bornes et options. Les libellés FR/EN restent dans les apps.
- **Aucun texte libre de l'IA** n'est renvoyé. La sortie de l'analyse est le JSON strict de `docs/specs/objectif-guide.md`, validé par le backend (et revalidé par l'app).
- **Hors ligne d'abord** : les apps fonctionnent sans serveur. Les endpoints de données ne servent qu'avec le consentement `server_sync`.
- **Identifiants** : UUID générés par le client. Dates en ISO 8601 (UTC pour les horodatages serveur).

## Erreurs

Format unique : `{ "error": { "code", "request_id", "retryable?", "retry_after_seconds?", "details?" } }`. Le `code` est stable ; il n'y a pas de message affichable (l'app utilise ses propres textes). `details` ne contient que des données structurées non sensibles (noms de champs, consentement manquant, versions supportées), jamais une valeur saisie ni un détail interne.

| Code | HTTP | Repli local de l'app |
|---|---|---|
| `invalid_request` | 400 | non (bug client) |
| `unauthorized` / `reauth_required` | 401 | reconnexion |
| `consent_required` | 403 | oui (sélecteur local) |
| `age_restricted` | 403 | oui (usage local seul) |
| `not_found` | 404 | non |
| `conflict` | 409 | résoudre (voir synchronisation) |
| `payload_too_large` | 413 | non |
| `unsupported_schema_version` | 422 / 404 | oui, après rafraîchissement du catalogue |
| `quota_exceeded` | 429 | oui |
| `rate_limited` | 429 | oui, réessayer après `Retry-After` |
| `ai_invalid_response` | 502 | oui |
| `ai_unavailable` | 503 | oui |
| `ai_timeout` | 504 | oui |
| `internal_error` | 500 | oui |

Un échec réseau (pas de réponse) équivaut au repli local. Le backend appelle OpenRouter avec un délai borné et une seule nouvelle tentative, puis répond clairement ; il n'y a pas de relance infinie.

## Analyse d'un objectif

Entrée : texte (1 à 1000 caractères) + `profile_summary` facultatif + `schema_version`. Le résumé de profil est un objet à champs fermés (énumérations), sans prénom, date de naissance, identifiant ni enfant identifié ; il n'est transmis à l'IA que si `ai_profile_personalization` est accordé. Le consentement `ai_text_processing` est exigé avant tout envoi de texte.

Validation stricte côté backend : JSON valide, aucun champ inconnu, identifiants existants, questions applicables au type et sans doublon, au plus 5, valeurs préremplies conformes au type de réponse, `plan_params` dans les bornes. Sinon nouvelle tentative une fois, puis `502 ai_invalid_response`. Les réponses en texte libre ne sont jamais préremplies (`prefillable: false`). Quota décompté uniquement pour un résultat valide ; reste visible dans `X-Quota-Remaining` et `GET /v1/quota`.

## Synchronisation

- Chaque enregistrement (profil, objectif, plan, note) a une `revision` serveur. L'écriture exige `base_revision` ; en cas d'écart, rien n'est écrasé et l'état serveur est renvoyé (`409` ou liste `conflicts` du lot).
- `GET /v1/sync/changes?cursor=` tire les changements, `POST /v1/sync/changes` pousse un lot (idempotent par élément). Suppressions = tombstones.
- Règle recommandée côté client : dernière écriture gagnante pour profil, objectifs, plans ; pour les notes, garder les deux versions plutôt que perdre du texte.
- Retrait du consentement `server_sync` : l'app propose `DELETE /v1/sync/changes` pour effacer les données serveur.

## Ce que le backend ne stocke ni ne journalise

- **Jamais stocké** : le texte envoyé à l'analyse, la réponse brute du modèle, le résumé de profil envoyé à l'IA.
- **Jamais journalisé** : texte utilisateur (objectifs, notes, profil), jetons, clé OpenRouter, corps de requête. Les logs contiennent : `request_id`, route, code HTTP, durée, identifiant utilisateur pseudonyme, et pour l'IA : modèle, nombre de jetons, coût, résultat (valide / invalide / erreur).
- **Stocké seulement avec consentement `server_sync`** : profil, objectifs, plans, notes.
- **Stocké toujours** (nécessaire au service) : compte (Supabase Auth), consentements horodatés avec version de la politique, compteurs d'usage et de coût par jour.
- Les enfants ne sont jamais identifiés (nombre et tranches d'âge seulement). La date de naissance complète n'est jamais stockée (jour et mois, tranche d'âge).
- Export (`GET /v1/account/export`) et suppression (`POST /v1/account/deletion`) couvrent tout ce qui précède.

## Points ouverts (voir aussi le rapport de conception)

Banque de questions : listes d'options de plusieurs questions à définir ; catégories de tâches provisoires ; bornes de `plan.routine`, `plan.appointment` et `plan.task_breakdown` provisoires ; limite de longueur des notes (5000 provisoire) ; quotas chiffrés ; âge minimum ; région UE ; délai de purge des sauvegardes.
