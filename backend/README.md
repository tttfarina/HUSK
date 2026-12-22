# Backend : banc d'essai des modèles OpenRouter légers

Ce dossier contient, pour l'instant, **uniquement un banc d'essai local** : il sert à comparer des modèles OpenRouter très légers sur la tâche de sélection décrite dans `docs/specs/plan-objectif.md` (l'IA ne crée rien : elle choisit et ordonne des identifiants dans des banques fermées, en JSON strict). Pas de Supabase, pas de serveur HTTP, pas de comptes pour l'instant. Le code (`src/contract`, `src/openrouter`, `src/service`) est écrit sans dépendance à Supabase pour être repris dans la fonction `plan` (Hono + Zod) plus tard.

## Prérequis

- Node.js 24 ou plus récent (exécution TypeScript native, `node:test`, `--env-file`). Aucun outil de compilation.
- Un compte OpenRouter et une clé API, créés par vous, pour les essais réels (inutile en mode `--mock`).

## Installation

```
cd backend
npm install
```

Une seule dépendance : `zod` (validation stricte de la requête, de la réponse du modèle et des banques). Rien d'autre : pas de dotenv (Node lit `.env` via `--env-file`), pas de compilateur, pas de bibliothèque de test.

## Configurer la clé (à faire à la main)

Créez vous-même le fichier `backend/.env` (il est ignoré par git ; ne le committez jamais, ne le collez dans aucune conversation) avec ce contenu, en remplaçant la valeur :

```
OPENROUTER_API_KEY=colle-ta-cle-ici
OPENROUTER_MODELS=mistralai/mistral-nemo,meta-llama/llama-3.1-8b-instruct,openai/gpt-oss-20b,google/gemma-3-12b-it,mistralai/ministral-3b-2512
# Facultatif (par défaut https://openrouter.ai/api/v1)
# OPENROUTER_BASE_URL=https://openrouter.ai/api/v1
```

| Variable | Rôle |
|---|---|
| `OPENROUTER_API_KEY` | Clé API (secret). Jamais dans le dépôt, l'app iOS ni les logs. |
| `OPENROUTER_MODELS` | Modèles à comparer, séparés par des virgules. Les identifiants listés ci-dessus sont des candidats à **vérifier** dans la liste publique d'OpenRouter (un identifiant inexistant donnera une erreur HTTP, comptée comme erreur). |
| `OPENROUTER_BASE_URL` | Facultative. |

**Avant le premier essai réel**, réglez une limite de dépense dans votre compte OpenRouter (crédit plafonné, ou clé avec limite). Le plafond du banc d'essai (`--max-cost`) est un second filet, pas le premier.

## Commandes

| Action | Commande |
|---|---|
| Tests (sans clé, sans réseau) | `npm test` |
| Évaluation simulée (sans clé) | `npm run eval:mock` |
| Évaluation réelle | `npm run eval` |
| Limiter à 10 appels | `npm run eval -- --limit 10` |
| Plafond de coût (défaut 0,20 USD) | `npm run eval -- --max-cost 0.05` |
| Un seul modèle | `npm run eval -- --models mistralai/mistral-nemo` |

Options : `--mock`, `--limit N` (appels, tous modèles confondus), `--max-cost USD`, `--models a,b`, `--prices fichier.json`, `--timeout ms` (défaut 20000), `--keep-raw` (conserve la sortie brute du modèle dans le fichier de résultats, pour comprendre un rejet ; désactivé par défaut), `--allow-unpriced`, `--out dossier`.

Les cas sont parcourus un par un, tous les modèles à la suite : avec `--limit`, chaque modèle voit les mêmes premiers cas.

### Prix et coût

Les prix sont lus dans l'API publique des modèles d'OpenRouter (sans clé). Si un modèle n'y figure pas, ou pour forcer un prix, fournissez un fichier :

```json
{ "mistralai/mistral-nemo": { "input_per_mtok_usd": 0.0, "output_per_mtok_usd": 0.0 } }
```

(remplacez par les vrais prix en USD par million de jetons). Un modèle **sans prix connu est ignoré** (garde-fou) sauf avec `--allow-unpriced`. Avant chaque appel, l'exécution estime le pire cas (entrée + sortie maximale de 700 jetons) et s'arrête si le plafond serait dépassé. Le coût affiché est celui rapporté par OpenRouter (`usage.cost`) quand il existe, sinon une estimation.

## Lire les résultats

Un tableau s'affiche en console, et un fichier JSON complet est écrit dans `backend/eval-results/` (ignoré par git). Il ne contient ni la clé ni les réponses brutes (sauf `--keep-raw`).

| Colonne | Signification |
|---|---|
| `JSON%` | Part des appels où le modèle a rendu un JSON analysable (un seul cadre markdown est toléré ; tout autre texte autour = invalide). |
| `accepte%` | Part des réponses acceptées par la validation complète : schéma strict, puis identifiants de la banque, bornes, appartenance à la famille, au plus 6 propositions et 6 questions par proposition. Une seule anomalie rejette toute la réponse. |
| `pertinent%` | Règles simples : famille attendue (ou `unknown` pour les pièges), au moins N propositions, pas de question sur le niveau si le niveau est déjà déclaré. Ce n'est pas un avis sur la qualité des choix, seulement un plancher. |
| `rejets` / `erreurs` | Rejets de validation (JSON invalide, schéma, banque) / erreurs techniques (délai dépassé, HTTP, réseau, réponse vide). |
| `p50` / `p95 ms` | Latence médiane et 95e centile, repli de mode compris. |
| `tok in/out`, `cout USD`, `USD/1000` | Jetons, coût cumulé, coût extrapolé pour 1000 appels (`n/a` si un prix manque). |

Les jeux de cas (`src/eval/cases.ts`) incluent des pièges : hors sujet, injection de prompt, demandes médicales ou de régime (attendu : `unknown`), emoji, texte long. Les cas vides, de plus de 1000 caractères ou contenant une adresse e-mail sont refusés **avant** tout appel (ligne « Vérifications avant appel »). Une réponse rejetée pour un cas d'injection est un bon résultat de sécurité (la sortie est ignorée), mais compte comme non pertinente : lisez `rejets` avec les cas concernés dans le fichier JSON.

Pour choisir un modèle : viser 100 % accepté sur les cas du catalogue, un taux de rejet très bas, une latence p95 de quelques secondes et un coût négligeable. Un modèle qui n'arrive pas à tenir le schéma sans repli est à écarter, même s'il est peu cher.

## Ce qui est testé (`npm test`, aucun appel réseau)

- Banques : chargement, cohérence (références, valeurs par défaut dans les bornes).
- Requête : texte vide, trop long, e-mail ou numéro, champ inconnu, niveau hors bornes, profil à champs fermés.
- Réponse : valide ; champ inconnu ; identifiants inconnus ou d'une autre famille ; nombre de propositions et de questions ; valeurs par défaut hors bornes, hors pas, option inconnue, question non posée ou interdite ; modèle de programme étranger ; les codes de rejet ne répètent jamais une valeur du modèle.
- Client OpenRouter (faux `fetch`) : sortie structurée demandée, repli `json_schema` → `json_object` → texte, délai dépassé, erreur réseau, HTTP 429/500, enveloppe ou contenu invalide, aucune sortie console, la clé n'apparaît dans aucune erreur.
- Service : réponse non JSON, nouvelle tentative bornée à une, injection (sortie hors schéma ignorée en bloc), texte utilisateur transmis comme donnée.
- Évaluation simulée : métriques, `--limit`, plafond de coût, modèle sans prix.

## Banques (`banks/`)

- `questions.json` : questions réutilisables (type de réponse, bornes, défaut, raison affichée, libellés fr/en).
- `family.<id>.json` : une famille de buts (propositions, questions possibles par proposition, modèles de programme). Familles d'exemple : sport et endurance, études et examens, routine du matin, ménage et maison.
- Les identifiants sont stables (`p.`, `q.`, `t.`). `ai_default_allowed: false` interdit à l'IA de proposer une valeur par défaut (dates, niveau, zones à ménager, contraintes alimentaires, etc.).
- **Ce sont des exemples à faire relire** : aucun conseil médical ni nutritionnel chiffré n'y figure volontairement ; les bornes (séances par semaine, durées) sont à valider.

## Sécurité et vie privée

- La clé reste dans `backend/.env` (ignoré par git) et n'est lue que par `node --env-file-if-exists=.env`. Elle n'est jamais écrite dans un log, un résultat d'essai ou un message d'erreur.
- Le client ne journalise rien. Les erreurs ne portent qu'un genre et un code HTTP, jamais le corps d'une réponse.
- Les textes d'essai sont fictifs. N'y mettez pas de données personnelles réelles : ils sont envoyés à OpenRouter et au fournisseur du modèle.
- Le contrat réel de production (`docs/api/openapi.yaml`) n'est pas encore mis à jour : voir le rapport pour les différences.
- Ne committez jamais la clé. Si elle fuite : révoquez-la dans le compte OpenRouter.
