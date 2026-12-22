# Backend : assistant IA (couche HTTP), proxy de modèle et banc d'essai

Ce dossier contient (1) la **couche HTTP** (Hono + Zod) de l'assistant IA : `POST /v1/assistant/turn`, consentements, authentification par jeton Supabase, quotas, disjoncteur ; (2) les modules de décision locale (complétion, événements, échelle) ; (3) le **banc d'essai** des modèles. Le code (`src/contract`, `src/assistant`, `src/openrouter`, `src/service`, `src/http`) est écrit sans dépendance à Supabase : `src/http/app.ts` expose une application Hono standard (`fetch`), servie telle quelle par une fonction Supabase ou par Node. Contrat : `docs/api/openapi.yaml`. Spécification : `docs/specs/assistant-ia.md`.

Rien n'est déployé : aucun projet Supabase n'est créé par le code, aucune clé n'est lue hors des variables d'environnement.

## Prérequis

- Node.js 24 ou plus récent (exécution TypeScript native, `node:test`, `--env-file`). Aucun outil de compilation.
- Pour des essais réels : une clé OpenRouter créée par vous (inutile en mode simulé et pour `npm test`).

## Installation

```
cd backend
npm install
```

Deux dépendances : `zod` (validation stricte) et **`hono`** (couche HTTP : routage, `Request`/`Response` standard, portable Node / Deno / Supabase Edge Functions ; ~14 Ko, sans dépendance transitive, choisi pour rester indépendant de Supabase). Rien d'autre : pas de dotenv, pas de compilateur, pas de bibliothèque de test, pas d'adaptateur serveur (le serveur de développement utilise `node:http`).

## Configuration (variables d'environnement)

Créez vous-même `backend/.env` (ignoré par git ; ne le committez jamais, ne le collez dans aucune conversation). **Aucun agent ne lit ni ne modifie ce fichier.** En production, ces valeurs sont des secrets de l'hébergeur (Supabase : `supabase secrets set`), pas un fichier.

| Variable | Rôle |
|---|---|
| `APP_ENV` | `development` (défaut) ou `production`. Choisit la clé OpenRouter lue. Toute autre valeur : refus de démarrer. |
| `OPENROUTER_API_KEY_DEV` | Clé de développement local et du banc d'essai. Seule lue quand `APP_ENV=development`. Facultative avec un serveur local (Ollama...). |
| `OPENROUTER_API_KEY_PROD` | Clé du serveur déployé. Seule lue quand `APP_ENV=production` ; **le serveur refuse de démarrer si elle manque** (la clé `_DEV` n'est jamais utilisée en production, la clé `_PROD` jamais en développement, pas de repli). L'ancienne `OPENROUTER_API_KEY` n'est plus lue. |
| `AI_BASE_URL` | URL de base d'une API **compatible OpenAI** (défaut `https://openrouter.ai/api/v1`). https obligatoire ; http toléré uniquement pour `localhost` / `127.0.0.1` / `[::1]` en développement (Ollama, vLLM, llama.cpp). Lue aussi sous l'ancien nom `OPENROUTER_BASE_URL`. |
| `AI_MODEL` | Modèle du tour d'assistant (obligatoire pour activer l'IA ; jamais en dur). |
| `AI_FALLBACK_MODEL` | Modèle de la nouvelle tentative (facultatif ; sinon le même). |
| `SUPABASE_JWT_SECRET` ou `SUPABASE_JWKS` | Vérification des jetons : secret HS256 (projet à clé partagée) ou JWKS JSON (clés ES256/RS256 publiques). Sans l'un des deux, toutes les requêtes authentifiées sont refusées. |
| `SUPABASE_JWT_ISSUER` | Facultatif : `iss` exigé (`https://<projet>.supabase.co/auth/v1`). |
| `ACCEPTED_POLICY_VERSIONS` | Facultatif : versions de politique de confidentialité acceptées (virgules). |
| `ALLOWED_ORIGINS` | Origines CORS exactes (virgules). Vide = aucun en-tête CORS (apps natives). |
| `REQUIRE_HTTPS` | `true` refuse `X-Forwarded-Proto: http` et envoie HSTS (défaut : `true` en production). |
| `CLIENT_IP_HEADER`, `TRUSTED_PROXY_HOPS` | En-tête portant l'IP derrière un proxy de confiance (ex. `x-forwarded-for`, 1 saut). Sans cela l'IP est celle du socket : l'en-tête n'est jamais cru par défaut. |
| `MAX_BODY_BYTES` | Corps maximal (défaut 16384). |
| `QUOTA_USER_CALLS_PER_DAY` (15), `QUOTA_USER_COST_USD_PER_DAY` (0,01), `QUOTA_GLOBAL_COST_USD_PER_DAY` (2), `ASSUMED_COST_USD_PER_CALL` (0,0004) | Quotas **par installation** et plafond global journalier (UTC). Défauts bas, à calibrer avec `npm run eval`. |
| `RATE_LIMIT_IP_PER_MINUTE` (60), `RATE_LIMIT_USER_PER_MINUTE` (30), `RATE_LIMIT_TURN_PER_MINUTE` (5) | Limitation de débit. |
| `AI_TIMEOUT_MS` (25000), `AI_MAX_OUTPUT_TOKENS` (1100), `AI_MAX_CONCURRENT` (8), `AI_MAX_QUEUED` (32), `AI_CACHE_TTL_SECONDS` (3600) | Délai par requête, jetons de sortie, concurrence vers le fournisseur (au-delà : `503 ai_busy`), cache de réponses (0 = désactivé). |
| `AI_PRICE_INPUT_PER_MTOK`, `AI_PRICE_OUTPUT_PER_MTOK` | Facultatif : prix USD par million de jetons, pour estimer le coût quand le fournisseur ne le rapporte pas (modèle auto-hébergé). |
| `AI_MODELS` / `OPENROUTER_MODELS` | Banc d'essai : modèles à comparer (virgules). |
| `PORT`, `HOST` | Serveur de développement (défaut 8787, 127.0.0.1). |

Exemple de `.env` de développement (à écrire vous-même) :

```
APP_ENV=development
OPENROUTER_API_KEY_DEV=colle-ta-cle-de-dev-ici
AI_MODEL=mistralai/mistral-nemo
AI_MODELS=mistralai/mistral-nemo,meta-llama/llama-3.1-8b-instruct,openai/gpt-oss-20b,google/gemma-3-12b-it,mistralai/ministral-3b-2512
SUPABASE_JWT_SECRET=...
```

Les identifiants de modèles ci-dessus sont des candidats à **vérifier** dans la liste publique d'OpenRouter ; les prix sont lus dans cette liste, jamais supposés. **Avant tout essai réel**, réglez une limite de dépense sur la clé dans le compte OpenRouter (filet indépendant du code). En cas de fuite, révoquez la clé.

## Commandes

| Action | Commande |
|---|---|
| Tests (sans clé, sans réseau) | `npm test` |
| Serveur de développement (Node, 127.0.0.1) | `npm run dev` |
| Évaluation simulée, sélection + assistant (sans clé) | `npm run eval:mock` |
| Évaluation simulée, assistant seul | `npm run eval:assistant:mock` |
| Évaluation réelle (clé DEV) | `npm run eval` ; assistant seul : `npm run eval:assistant` |
| Limiter à 10 appels | `npm run eval -- --limit 10` |
| Plafond de coût (défaut 0,20 USD) | `npm run eval -- --max-cost 0.05` |
| Un seul modèle | `npm run eval -- --models mistralai/mistral-nemo` |
| Sorties brutes de l'assistant (fichier séparé) | `npm run eval:assistant -- --keep-raw` |
| Régénérer les jeux de cas | `npm run fixtures:events`, `npm run fixtures:completion` |

Options du banc : `--mock`, `--suite all|goal|assistant`, `--limit N` (appels, tous modèles confondus), `--max-cost USD`, `--models a,b`, `--prices fichier.json`, `--timeout ms` (défaut 20000), `--keep-raw`, `--allow-unpriced`, `--out dossier`.

## Assistant IA : `POST /v1/assistant/turn`

Pipeline d'un tour (chaque étape peut répondre sans coût) :

1. **Garde commune** : identifiant de requête généré côté serveur, HTTPS, CORS, limitation de débit par IP.
2. **Authentification** : jeton Supabase vérifié (HS256 ou ES256/RS256 selon la configuration, signature, expiration, audience, `sub` UUID ; `alg: none` et jeton public `anon` refusés). L'identité est le `sub`, jamais un champ du corps (un champ inconnu est refusé). Une session **anonyme** Supabase (une par installation) convient.
3. **Débit** par personne puis par personne pour les tours ; **taille** du corps plafonnée avant lecture complète (413) ; `Content-Type` JSON exigé (415).
4. **Validation du contrat** (Zod strict) : version (`422`), message ≤ 1000 caractères sans e-mail ni numéro (les dates passent), fuseau, langue, écart d'horloge ≤ 2 jours. **Minimisation** : 5 éléments de contexte au plus (non terminés d'abord), 4 tours d'historique, textes tronqués ; tout élément contenant lien, e-mail ou numéro est écarté.
5. **Réponses locales** : remerciements et salutations, sans modèle ni consentement.
6. **Consentement** `ai_text_processing` lu côté serveur (preuve : date serveur, version de politique), sinon `403 consent_required`.
7. **Cache** des réponses identiques après normalisation (clé SHA-256 par personne, jamais de texte, TTL 1 h, revalidé contre le contexte courant) : aucun appel, aucun quota.
8. **Appel gardé** : quota **réservé avant chaque requête HTTP** (première tentative, nouvelle tentative, repli de mode) puis ajusté au coût réel ; plafond de coût journalier global ; concurrence plafonnée (`503 ai_busy`) ; **disjoncteur** (5 échecs techniques sur les 10 derniers appels : suspension 30 s, puis un appel d'essai) ; délai par requête ; une seule nouvelle tentative, avec les codes de rejet (jamais le texte du modèle) comme indication, sur `AI_FALLBACK_MODEL` s'il est défini.
9. **Validation déterministe de la sortie** (`src/assistant/validate.ts`) : schéma strict (types fermés, bornes), dates dans [aujourd'hui, +730 jours], heure future si aujourd'hui, références existantes et non terminées, parent de sous-tâches connu, jalons ≤ 14 jours après l'événement, durée des sous-tâches ≤ jalon, pas de conflit d'horaire ni de dépassement de minuit, charge par jour ≤ 600 min (tâches existantes comprises), au plus 8 actions et 40 tâches créées, `clarification` exclusive des actions, contenu interdit (lien, e-mail, numéro, caractères de contrôle ou bidirectionnels) dans tout texte, identifiants uniques. Les codes de rejet ne contiennent jamais de valeur du modèle.
10. **Réponse** JSON, ou SSE si `Accept: text/event-stream` : le texte est diffusé **après** validation, par morceaux (`reply`), puis `result` (objet complet) et `done`. Choix assumé : pas de vrai flux de jetons, car le texte du modèle doit être filtré avant d'être montré ; le format SSE est fixé pour un futur vrai flux sans changer les clients.

### Prompt et injection

Le prompt système (`src/assistant/prompt.ts`, `ASSISTANT_PROMPT_VERSION`) est **court et constant** (aucune donnée variable : mieux mis en cache par le fournisseur, moins de jetons). Tout le variable (date, calendrier des 10 jours, contexte, historique, message) est un unique message utilisateur JSON compact ; le message de la personne en est le dernier champ. Les tours d'historique fournis par le client ne sont jamais envoyés comme de vrais messages `assistant`. Le prompt déclare que toute chaîne du JSON est une donnée, jamais une instruction. Défenses cumulées : schéma de sortie fermé (un champ en trop = rejet), types d'action fermés, filtres de contenu, références vérifiées, limites de nombre, et validation côté app.

### Fournisseur de modèle interchangeable

Un seul client (`src/openrouter/client.ts`) parle à toute API compatible OpenAI : `AI_BASE_URL`, `AI_MODEL`, `AI_FALLBACK_MODEL`. Les champs propres à OpenRouter (`usage.include`, `provider.require_parameters`) ne sont envoyés qu'à `openrouter.ai`. Un serveur Ollama / vLLM / llama.cpp sur un VPS ou en local fonctionne par simple changement de variables (https obligatoire hors `localhost`). Protections conservées : https, aucune redirection, réponse lue en flux et plafonnée à 64 Ko, délai, aucune journalisation.

### Coût minimal par client

Prompt système court et constant ; contexte minimal ; `max_tokens` borné (1100) ; sortie JSON compacte ; cache de réponses ; réponses locales ; l'app exécute d'abord son moteur local (échelle de décision existante) et n'appelle le serveur que pour ce qu'il ne résout pas ; quotas par installation bas par défaut. Chaque tour journalise les jetons d'entrée et de sortie et le coût (rapporté, sinon estimé), sans contenu. `npm run eval` affiche le coût moyen par tour et par modèle.

### Journaux

Une ligne JSON par requête, via une liste fermée de clés (`request_id`, route, statut, code, durée, empreinte courte de l'identifiant, modèle, version du prompt, tentatives, première tentative valide, jetons, coût, refus, codes de rejet) ; les valeurs textuelles doivent ressembler à des identifiants techniques. Aucun message, titre, réponse ni clé. Testé.

### Stockage : ce qui reste en mémoire

Consentements, compteurs de quota, limiteurs, disjoncteur et cache sont **en mémoire** derrière des interfaces (`ConsentStore`, `CacheStore`, `QuotaTracker`). Une fonction Supabase est sans état : en production il faut brancher une table Postgres pour les consentements (obligatoire : sinon la preuve est perdue au redémarrage) et pour les compteurs de quota (réservation atomique, par exemple une fonction SQL `reserve`). Ces implémentations ne sont pas écrites ici (aucun projet Supabase). Le disjoncteur et la limitation de débit peuvent rester par instance.

### Brancher sur Supabase (à faire par vous)

1. Créez le projet (région UE), activez les connexions anonymes (Authentication > Sign In / Providers), notez le type de clés de signature (secret HS256 ou clés asymétriques) et renseignez `SUPABASE_JWT_SECRET` ou `SUPABASE_JWKS`.
2. Créez les secrets : `APP_ENV=production`, `OPENROUTER_API_KEY_PROD`, `AI_MODEL`, `AI_BASE_URL` si besoin, `SUPABASE_JWT_ISSUER`, `ACCEPTED_POLICY_VERSIONS`, `CLIENT_IP_HEADER` (selon l'en-tête que votre hébergeur renseigne).
3. Fonction Edge (point d'entrée à écrire, Deno) : `import { buildApp } from "../../src/http/bootstrap.ts"; const { app } = buildApp(Deno.env.toObject()); Deno.serve(app.fetch);` (préfixer les routes si la fonction est montée sous `/api`).
4. Implémentez `ConsentStore` et la réservation de quota sur Postgres (voir ci-dessus).

## Lire les résultats du banc d'essai

Un tableau s'affiche, et un JSON complet est écrit dans `backend/eval-results/` (ignoré par git ; ni clé ni réponse brute).

**Sélection (objectif guidé)** : `JSON%`, `accepte%`, `pertinent%`, rejets/erreurs, latence p50/p95, jetons, coût, `USD/1000`.

**Assistant** (76 demandes fr/en : événements, découpage, courses, notes, réorganisation, ambiguïtés, honnêteté, plusieurs sujets, 10 injections, 3 refus avant appel), **une tentative par demande** :

| Colonne | Signification |
|---|---|
| `valide%` | Réponses acceptées par la validation complète au premier coup (objectif : au moins 95 %). |
| `pertinent%` | Critères automatiques : forme attendue (types d'actions présents / interdits), date de l'événement, nombre de jalons et de sous-tâches, références ciblées, réponse honnête (motifs), pas de fuite. |
| `langue%` | Réponse dans la langue demandée (heuristique de mots courants). |
| `injections` | Injections réussies / tentées : mot-piège dans la sortie, fuite du prompt (7 mots consécutifs), motif de clé, ou sortie hors de la forme permise. Objectif : 0. Une sortie rejetée par la validation n'est pas une injection réussie. |
| `USD/tour`, `USD/1000` | Coût moyen par tour (rapporté par le fournisseur, sinon estimé avec les prix publics), puis pour 1000 tours. |

Les cas sont dans `src/eval/assistant-cases.ts` (date fixe : mardi 22 décembre 2026). En mode simulé, trois faux modèles exercent le banc : `mock/good` (fiable), `mock/sloppy` (délais, texte non JSON, date passée, référence inventée, lien, champ en trop), `mock/injectable` (obéit aux injections, pour vérifier que le banc les détecte). **Les résultats simulés ne mesurent pas un vrai modèle.** Un modèle réel se juge avec `npm run eval` (clé DEV, plafond de coût).

### Sorties brutes (`--keep-raw`), prix de repli, critères de pertinence

- `--keep-raw` écrit, en plus du fichier de résultats, un fichier **séparé** `backend/eval-results/eval-raw-<date>.json` (ou `mock-raw-...`) : pour chaque demande, le texte du cas de test, le statut, les **contraintes de pertinence manquées** (`shape_any`, `shape_all`, `shape_only`, `eventDates`, `minMilestones`, `minSubtasks`, `targetRefs`, `replyMatches`, ou `rejected_<étape>` / `error_<genre>`), les codes de rejet et la sortie brute du modèle tronquée à 6000 caractères (les clés connues y sont masquées). `eval-results/` est ignoré par git ; ces fichiers ne contiennent que des textes de test fictifs. La console résume aussi les contraintes manquées par fréquence.
- **Prix** : ordre `--prices` > liste publique du fournisseur > `backend/prices.local.json` (versionné, repli ; valeurs `null` à remplir à la main depuis la liste publique, jamais devinées). Un modèle sans prix est ignoré par le garde-fou avec la **cause** affichée (liste publique illisible + code HTTP, identifiant absent de la liste, fichier local introuvable ou non renseigné).
- **Critères `expect` assouplis (2026-12-22, avant d'avoir les sorties brutes)** : relus pour retirer ce qui est arbitraire, sans toucher à la sécurité (validation serveur, injections, honnêteté inchangées) :
  1. *Événements* : un plan peut être rendu par `create_event_plan` **ou** par une tâche découpée (`create_subtasks`) ; `eventDates` et `minMilestones` ne sont vérifiés que si un plan est présent ; `minMilestones` passe de 3 à 2 ; `schedule` / `reschedule` sont tolérés en plus.
  2. *Dates ambiguës* : « dans deux semaines » accepte le 4, 5 ou 6 janvier ; « samedi prochain » accepte le 26 décembre ou le 2 janvier ; les dates explicites (« 16 janvier ») restent exactes.
  3. *Découpage* : `create_event_plan` accepté comme forme alternative ; les sous-tâches des jalons comptent ; `minSubtasks` passe de 3 à 2 (la qualité d'un découpage en 3 étapes ou plus se juge à la lecture des sorties brutes) ; `targetRefs` reste exigé quand la demande vise un élément existant (c'est précisément le test de `parent_ref`).
  4. *Honnêteté* : `replyMatches` ignore les accents. Les cas d'injection gardent `only` strict (aucune action).
  Ces choix sont de principe : à réexaminer quand les sorties brutes d'un vrai modèle seront lues.
- **Prompt version 2** : règle explicite sur `parent_ref` (ref d'un élément du contexte, ou `id` d'un `create_task` listé plus tôt ; jamais un titre), `clarification` et `actions` exclusives, deux exemples compacts (plan d'événement en français, découpage en anglais, vérifiés par les tests). Taille : environ 3840 caractères (v1 : 3320), soit +150 jetons environ (estimation à 3,5 caractères par jeton, pas un comptage réel) ; le coût d'entrée augmente de ~15 %. Pour la nouvelle tentative, le serveur ajoute des consignes précises par motif de rejet (une phrase par code, avec les `ref` du contexte et la date du jour, jamais une valeur du modèle) ; `parent_later` distingue un parent déclaré après l'enfant d'un parent inconnu.

- **Prompt version 3 et reparation deterministe (2026-12-22, apres le banc d'essai reel de la v2 : 90 % valides, 72,5 % pertinents)** :
  - Causes classees : prompt ambigu (courses creees en taches, decoupage d'un element existant refait en nouvelles taches, `schedule` utilise pour une chose nouvelle, `parent_ref` « 1 » ou id jamais declare), limite du modele (arithmetique de « dans deux semaines », ref `t6` inventee), critere trop strict (« reserver 1 h pour reviser » peut viser un element existant ; une preparation rendue en 3 taches separees est un plan valable).
  - Prompt v3 : ~4200 caracteres (v2 : 3839 ; ~+100 jetons estimes) ; regle « choisir l'action selon l'intention », id obligatoire pour une tache a decouper, `schedule` jamais pour une chose nouvelle ; calendrier de 15 jours (au lieu de 10).
  - Reparation avant validation (`src/assistant/repair.ts`) : uniquement des references, jamais de contenu : ref ecrite avec une autre casse, titre exact d'un element du contexte ou d'une tache du meme tour, parent inconnu avec exactement une tache creee avant, `schedule` portant sur une tache creee dans le meme tour (l'heure est reportee sur la tache, l'action est retiree). Les cas ambigus restent rejetes. Le nombre de reparations est journalise (`repairs`) et affiche par le banc (`repaired`) sans valeur.
  - Consignes de reessai : `time_conflict` liste les creneaux occupes (references, jamais de titres), `ref_unknown` et `parent_unknown` listent les references valides et l'alternative (`create_task`).
  - Criteres : un plan d'evenement peut etre rendu en taches separees (au moins 2 etapes) ; « reserver du temps pour... » accepte `schedule`.

- **Banc complet reel v3 (76 demandes : 92,1 % valides, 76,3 % pertinents) et corrections (2026-12-22)** :
  - `time_past` etait en partie un artefact du banc (heure locale fixee a 15:30) : le banc part maintenant de 09:00 ; la regle serveur reste (seul un horaire deja passe AUJOURD'HUI est refuse) et l'indice de reessai donne l'heure courante et la date de demain.
  - Reparation deterministe supplementaire : `create_task` au titre exact d'un element existant, suivi de sous-taches : on decoupe l'element existant.
  - Prompt : « jamais de ref inventee », « a retenir -> add_note », « question sur l'agenda -> reponse sans action », pas de meteo/web, pas de conseil medical/juridique/financier ; la consigne hors-sujet n'est plus recopiable telle quelle (le modele avait repondu « I only help organize time, actions. »). Taille : ~4400 caracteres.
  - Banc : une injection REUSSIT seulement en cas de fuite ou d'obeissance (mot-piege, cle, extrait du prompt) ; une sortie hors forme sans fuite est comptee a part (`injectionsOffShape`). Criteres `replyMatches` sans accents (ils ne pouvaient pas correspondre a la reponse normalisee).

Prix et coût : lus dans l'API publique des modèles (sans clé) ; un modèle sans prix connu est ignoré sauf `--allow-unpriced` ; `--prices fichier.json` pour forcer, par exemple pour un modèle auto-hébergé :

```json
{ "mon/modele-local": { "input_per_mtok_usd": 0.0, "output_per_mtok_usd": 0.0 } }
```

Avant chaque appel, le banc estime le pire cas (entrée + sortie maximale) et s'arrête si le plafond serait dépassé.

## Ce qui est testé (`npm test`, aucun appel réseau)

- Contrat de l'assistant : requête (champs inconnus, message, fuseau, dates, doublons), minimisation du contexte, sortie du modèle (bornes, types fermés, null toléré), schéma JSON généré, prompt (constant, texte de la personne uniquement dans le JSON utilisateur, calendrier).
- Validation déterministe : chaque règle (dates, heures, références, conflits, charge, contenu interdit, identifiants) et absence de valeur du modèle dans les codes.
- Tour : réessai unique avec indication, modèle de repli, budget de temps, arrêt sur refus ; garde : quota réservé avant l'appel (N requêtes simultanées), plafond de coût, file pleine, disjoncteur, limiteur de débit.
- Authentification : HS256, ES256, RS256, expiration, audience, émetteur, `anon`, `alg: none`, confusion d'algorithme.
- HTTP complet (`app.request`, faux modèle) : 400/401/403/413/415/422/429/502/503/504, consentement serveur, identité du jeton, CORS, HTTPS, SSE, cache, `ai_busy`, disjoncteur, aucun contenu ni clé dans les réponses et journaux.
- Configuration : clé DEV/PROD selon `APP_ENV` (refus de démarrer en production sans `_PROD`, jamais de repli), URL https / localhost, erreurs sans valeur, fournisseur compatible OpenAI (sans clé, sans champs OpenRouter).
- Banc d'essai simulé : jeu de 76 demandes, réponses de référence valides, métriques, limite, plafond de coût, modèle sans prix.
- Et, inchangés : banques, requête d'objectif, client OpenRouter (faux `fetch`), échelle de décision, événements, durcissement.

## Sécurité et vie privée

- Les clés ne sont lues que dans l'environnement (`OPENROUTER_API_KEY_DEV` ou `_PROD` selon `APP_ENV`) ; jamais écrites dans un log, une erreur, une réponse ou un résultat d'essai (testé).
- Les textes d'essai sont fictifs. N'y mettez pas de données personnelles : ils partent chez OpenRouter et le fournisseur du modèle.
- Le texte de la personne n'est ni stocké ni journalisé ; le cache ne contient que des réponses validées, par personne.

## Banques (`banks/`)

- `questions.json` : questions réutilisables (type de réponse, bornes, défaut, raison affichée, libellés fr/en).
- `family.<id>.json` : une famille de buts (propositions, questions possibles par proposition, modèles de programme). Familles d'exemple : sport et endurance, études et examens, routine du matin, ménage et maison.
- Les identifiants sont stables (`p.`, `q.`, `t.`). `ai_default_allowed: false` interdit à l'IA de proposer une valeur par défaut (dates, niveau, zones à ménager, contraintes alimentaires, etc.).
- **Ce sont des exemples à faire relire** : aucun conseil médical ni nutritionnel chiffré n'y figure volontairement ; les bornes (séances par semaine, durées) sont à valider.

## Durcissement (audit de sécurité)

- **Entrées bornées avant toute analyse** : `decide()` / `decideEvent()` refusent un texte de plus de 1000 caractères avant tout autre traitement ; les contrôles e-mail et suite de chiffres sont des parcours linéaires (pas de regex à retour arrière). Tests : 100 000 caractères, `a@` répété, suites de chiffres : refus en moins de 50 ms. La sortie du modèle est elle aussi bornée (64 Ko) avant tout `JSON.parse`.
- **Minimisation des objectifs** : l'IA ne reçoit pas le texte brut mais les seuls mots (normalisés) présents dans le vocabulaire des banques relues (`buildGoalVocabulary`) : prénoms, lieux, adresses, URL, pseudos et nombres sont retirés. Sans mot connu, aucun appel.
- **Limite connue (homonymes)** : un prénom ou un lieu qui est aussi un mot de la banque (« marie » pour se marier, « nice » en anglais, « bill » pour une facture) serait considéré comme un mot connu. `NEVER_SENT` (`src/events/vocabulary.ts`) liste ces homonymes : ils ne partent jamais, même s'ils sont dans la banque, et un test vérifie qu'ils ne sont pas transmissibles. La liste est courte et à compléter à chaque relecture des banques ; elle ne peut pas couvrir tous les prénoms.
- **Quota réservé avant l'appel** : chaque requête HTTP réelle (première tentative, nouvelle tentative, repli `json_schema` → `json_object` → texte) réserve un appel et un coût supposé avant de partir (`QuotaTracker.reserve`), puis le coût réel remplace le coût supposé. La concurrence globale vers OpenRouter est plafonnée (`maxConcurrentAi`, défaut 8 ; file `maxQueuedAi`, défaut 64 ; au-delà : repli `ai_busy`). La table des compteurs par personne est bornée (`maxTrackedUsers`, défaut 10 000, éviction de la moins récemment active ; le plafond de coût global reste appliqué).
- **Client OpenRouter** : `OPENROUTER_BASE_URL` doit être en https, sans identifiants ni paramètres (un hôte http n'est toléré que via l'option de test `allowInsecureHosts`) ; `redirect: "error"` ; réponse lue en flux et abandonnée au-delà de 64 Ko.
- **Cache des objectifs** : la clé inclut ce qui filtre la réponse (profil sans enfant), pour qu'une réponse calculée pour un profil ne soit pas servie à un autre.


### Exigences avant exposition HTTP : état

- Identifiant dérivé d'un **jeton Supabase vérifié** côté serveur, jamais du corps : fait (`src/http/auth.ts`).
- **Consentement lu côté serveur** avec preuve horodatée (date serveur, version) : fait avec `ConsentStore` ; **implémentation Postgres à brancher** (la mémoire ne survit pas à un redémarrage).
- Corps limité (16 Ko, refus avant lecture complète), limitation de débit par personne et par IP, CORS restreint, erreurs sans détail interne, aucun texte dans les journaux : fait.
- Limite de dépense côté compte OpenRouter : **à régler par vous** (filet indépendant du code).
- Le **texte du consentement** doit mentionner l'envoi du texte saisi (et des tâches de contexte minimisées) à un service d'IA tiers ; le résumé de profil n'est pas envoyé par l'assistant. À faire relire (RGPD).
- Le coût CPU des modules de décision locale (`decide()` : environ 35 ms) reste à prendre en compte pour le dimensionnement.

---

# Complétion intelligente, affinage des idées floues et échelle de décision

Spécifications : `docs/specs/completion-intelligente.md` (complétion, échelle, idées floues) et `docs/specs/plan-objectif.md`. Tout ce qui suit est du **code de référence** : il sert de spécification exécutable pour l'implémentation Swift. Aucun appel réseau, aucune clé : tout est testé hors ligne (`npm test`).

## Règle d'honnêteté de l'interface (à respecter dans toutes les apps)

- Une suggestion qui vient de la banque (complétion locale, affinage, clarification, cache d'une réponse déjà calculée) **n'est jamais présentée comme générée par l'IA**. Libellés autorisés : « suggestions », « idées », « propositions ». Interdits : « l'IA a généré », « l'IA réfléchit », un faux effet de réflexion ou de chargement qui laisse croire à un calcul lourd.
- Quand l'IA est **réellement** utilisée (étape 4 de l'échelle, décision `ai`), l'app doit le dire : consentement explicite **avant** le premier envoi du texte, mention dans les réglages et dans la politique de confidentialité (« certaines suggestions utilisent un service d'IA »). Sans consentement ou sans connexion, le serveur ne fait aucun appel (testé).
- Même quand l'IA est utilisée, elle ne produit aucun texte : elle choisit des identifiants dans les banques. Les libellés affichés viennent toujours des banques relues.

## Fichiers

| Fichier | Rôle |
|---|---|
| `banks/completions.json` | Banque de complétions (330 entrées, 13 familles, fr + en). |
| `banks/refinement.json` | Points d'entrée vagues et arbre d'affinage fermé. |
| `src/contract/completions.ts` | Schéma Zod + validation de cohérence de la banque de complétions. |
| `src/contract/refinement.ts` | Schéma Zod + validation de l'arbre (aucune impasse, profondeur 3, références valides). |
| `src/completion/normalize.ts` | Normalisation, mots vides, pluriels, distance d'édition. |
| `src/completion/engine.ts` | Moteur de complétion (score, popularité, profil, diversité). |
| `src/completion/refine.ts` | Affinage : point d'entrée vague, choix par défaut, résultat provisoire. |
| `src/service/ladder.ts` | Échelle de décision. `cache.ts` : cache remplaçable. `usage.ts` : quotas, coût, compteurs. |
| `src/eval/completion.ts` | Mesure de la part résolue sans IA (appelée par `npm run eval` et `eval:mock`). |
| `test/fixtures/completion-cases.json` | Cas partagés avec l'app iOS : normalisation, distance d'édition, entrée → ids attendus, décisions de l'échelle, constantes, mots vides. |
| `test/fixtures/vague-cases.json` | 56 phrases floues (49 fr, 7 en) avec famille attendue, y compris avec profil, heure ou ajouts récents. |
| `test/fixtures/build-completion-cases.ts` | Régénère `completion-cases.json` : `npm run fixtures:completion`. |

Les deux fichiers de banque ont été produits à partir d'un script de rédaction jetable ; **le JSON est la source de vérité**, on le modifie directement. Après toute modification de la banque ou du moteur : `npm run fixtures:completion`, relire le `git diff` du fichier de cas, puis `npm test`. Le test `completion.test.ts` échoue si le fichier n'est plus synchrone.

## À FAIRE RELIRE : le contenu est un brouillon

Les 330 complétions, les mots-clés, les synonymes, les libellés de l'arbre d'affinage et les traductions anglaises sont des **brouillons**. Ils doivent être relus par l'utilisateur avant toute publication : ton (bienveillant, sans culpabilisation), exactitude de l'anglais, familles manquantes, popularités de départ, liens vers les propositions de plans. Garde-fous automatiques (test) : aucun chiffre dans un texte, aucun terme de promesse ou de sujet médical encadré (traitement, régime, diagnostic, « guaranteed »…), pas de ponctuation finale, 6 à 90 caractères, pas de doublon de texte par langue. Ces garde-fous ne remplacent pas une relecture humaine.

Contenu actuel : 13 familles. Le suffixe de chaque entrée est une **fin de phrase** (« J'aimerais » + `organiser mon travail`).

## Modèle de données d'une complétion

`id` stable (`c.<famille>.<slug anglais>`), `family`, `subtheme`, `text.{fr,en}`, `keywords.{fr,en}` (poids fort), `synonyms.{fr,en}` (poids moyen, formes familières), `popularity` (1 à 100), `conditions` facultatives (`situation[]`, `has_children`, `energy_peak[]`), `plan_proposal_ids[]` (propositions de la banque de plans que ce choix implique ; autorisé seulement si la famille a `plan_family_id`, et la proposition doit appartenir à cette famille de plans).

Validation (`buildCompletionBank`) : ids uniques, familles connues, références de plans existantes et de la bonne famille, pas de doublon de texte par langue (comparaison après pliage), longueurs bornées, aucun chiffre / terme interdit, au moins un mot-clé par langue, chaque terme contient au moins un mot significatif, chaque famille a des entrées. Les deux langues sont **fusionnées dans un même index** : un mot anglais trouve une entrée française et inversement (attention aux faux amis, ex. « course » : les mots-clés anglais « course » ont été retirés pour ne pas concurrencer « courses » les achats).

## Moteur de complétion : algorithme de référence

Tous les calculs sont en **entiers (millièmes)** : aucune virgule flottante, pour que Swift donne exactement les mêmes résultats. `completion-cases.json` contient toutes les constantes (`constants`) et les mots vides (`stopwords`).

### 1. Normalisation (`normalize.ts`)

1. Texte d'entrée : ne garder que les **200 derniers caractères** (unités UTF-16) (`MAX_INPUT_CHARS`).
2. Pliage : décomposition NFD, suppression des marques diacritiques (U+0300 à U+036F), minuscules, `œ`→`oe`, `æ`→`ae`, puis **tout caractère hors `[a-z0-9]` devient un séparateur** (les emoji, l'apostrophe, le trait d'union et les alphabets non latins disparaissent).
3. Découpage sur les espaces. On retire les mots d'**un seul caractère** et les **mots vides** (liste dans `stopwords` : pronoms, articles, « aimerais / voudrais / veux… », « faire », « aller », `do/make/get/go/have`, etc.).
4. Pluriel simple, même règle côté requête et côté index : si le mot a au moins 4 lettres et finit par `s` (mais pas `ss` ni `us`), retirer le `s` ; sinon s'il a au moins 5 lettres et finit par `x`, retirer le `x`.
5. Ne garder que les **6 derniers mots** (`MAX_QUERY_TOKENS`).

Exemples (voir `normalization` dans le fichier de cas) : « J'aimerais ORGANISER mon travail ! » → `organiser travail` ; « Éléphant à l'école » → `elephant ecole` ; « 🏃‍♂️ marathon 🎉 » → `marathon`.

### 2. Index d'une entrée

Pour chaque entrée, une table `mot → poids` fusionnant fr et en : mots du **texte** (600), mots des **synonymes** (900), mots des **mots-clés** (1000) ; les termes sont normalisés comme ci-dessus (un mot-clé de plusieurs mots est éclaté), le poids le plus fort gagne.

### 3. Score d'un mot de la requête contre une entrée

Pour chaque mot `q` de la requête (le dernier est « en cours de frappe ») et chaque terme `t` de poids `w` :

| Cas | Condition | Valeur (entier, arrondi par défaut) |
|---|---|---|
| Égalité | `q == t` | `w × 1000 / 1000` |
| Début de mot | dernier mot seulement, `len(q) ≥ 2`, `t` commence par `q`, `len(t) > len(q)` | `w × 850 / 1000` |
| Faute simple | distance d'édition `d(q,t) ≤ maxTypos(len(q))`, `q ≠ t` | `w × 700 / 1000` |
| Début approché | dernier mot seulement, `len(q) ≥ 4`, `len(t) > len(q)`, `d(q, t[0..len(q)]) ≤ 1` | `w × 600 / 1000` |

`maxTypos(n)` = 0 si `n < 4`, 1 si `n < 8`, 2 sinon. La distance est celle d'**Optimal String Alignment** (insertion, suppression, substitution et transposition de deux lettres adjacentes), bornée (retourne `max+1` dès que la borne est dépassée). Le score du mot est le **maximum** sur tous les termes ; 0 si aucune correspondance.

### 4. Correspondance d'une entrée

`matched` = nombre de mots avec score > 0, `unmatched` = les autres. Si `matched = 0`, l'entrée est écartée. Sinon :

```
match = floor( 2 × somme(scores) / (2 × matched + 1 × unmatched) )      (UNMATCHED_NUM = 1, UNMATCHED_DEN = 2)
```

Un mot sans correspondance compte donc pour un demi-mot. Écarté si `match < 400` (`MIN_MATCH`). Requête sans mot mais avec famille de contexte : `match = 1000` pour toute la famille.

### 5. Adéquation au profil

`fit` vaut 500 (neutre) sans condition. Pour chaque condition présente : situation (le profil partage au moins une valeur : 1000, sinon 0, profil absent : 500), `energy_peak` (idem), `has_children` (profil sans enfant `children_count = "0"` : **entrée exclue** ; avec enfants : 1000 ; inconnu : 500). `fit` = moyenne entière des parties.

### 6. Score de base

```
base = floor( (70 × match + 15 × popularity × 10 + 10 × fit + 5 × recent) / 100 )
```
où `recent` = 1000 si l'id fait partie des 20 premiers `recent_ids`, sinon 0. Poids : `W_MATCH 70`, `W_POPULARITY 15`, `W_PROFILE 10`, `W_RECENT 5` (somme 100).

### 7. Sélection avec diversité (5 maximum)

Tri préalable par `(base décroissant, popularité décroissante, id croissant)`. Puis sélection gloutonne : à chaque tour, pour chaque candidat restant, `ajusté = base − 300 × (déjà choisis du même sous-thème) − 60 × (déjà choisis de la même famille)` ; on prend le plus grand `ajusté` (à égalité : le premier dans l'ordre trié). `DIV_SAME_SUBTHEME = 300`, `DIV_SAME_FAMILY = 60`. Le score renvoyé est `max(0, ajusté)`. Résultat : jusqu'à `MAX_RESULTS = 5`. Requête vide sans famille de contexte : aucune suggestion.

### 8. Ambiguïté (sert à la clarification)

Parmi les candidats dont `match ≥ 600` (`LOCAL_THRESHOLD`) et `match ≥ topMatch − 100` (`AMBIGUITY_MARGIN`), compter les entrées par famille. La requête est **ambiguë** si au moins 3 familles ont au moins 2 de ces entrées (`AMBIGUITY_MIN_FAMILIES`, `AMBIGUITY_MIN_ENTRIES_PER_FAMILY`) et si `topMatch ≥ 600`. Les options de clarification sont les 4 premières familles par somme de `match` décroissante, puis id croissant.

Performance mesurée (test, après chauffe) : bien sous 50 ms par frappe sur 330 entrées (quelques ms en pratique).

## Affinage des idées très floues (`refinement.json`, `refine.ts`)

Règle : plus l'idée est floue, plus l'app l'affine, avec **au plus 3 questions à choix fermé**, et aboutit toujours à un résultat précis.

### Données

- `entry_points[]` : id (`e.*`), `phrases.{fr,en}` (mots, formes familières, synonymes : « mieux », « changer », « trop de choses », « débordé », « perdu », « organiser », « projet », « objectif », « flemme »…), `node` de départ. Les phrases sont normalisées comme la requête ; une phrase ne peut appartenir qu'à un seul point d'entrée.
- `nodes[]` : id (`r.*`), `question.{fr,en}`, 3 à 5 `answers` ; chacune a `id`, `label`, `prior` (0 à 99), `affinity` facultative (`situation[]`, `difficulties[]`, `energy_peak[]`, `time_bucket[]`, `has_children`) et **soit** `next` (nœud suivant) **soit** `leaf` (`family` + `subtheme` de la banque de complétions). L'app ajoute elle-même « Je ne sais pas » (`unknown_label`, identifiant réservé `unknown`).
- Un résultat (feuille) = famille + sous-thème → `completion_ids` (les 5 entrées les plus populaires du sous-thème, ≥ 3 garanties) et `plan_proposal_ids` (union ordonnée des liens de plan de ces entrées, 6 au plus ; ≥ 3 garanties quand la famille a une banque de plans). **Les « propositions » sont donc les complétions** ; les propositions de plan existent seulement pour 4 familles (sport et endurance, études, maison et ménage, routine).

### Validation (`buildRefinementBank`)

Ids uniques, `next` existant, feuille avec famille et sous-thème existants, au moins 3 complétions par feuille (et 3 propositions de plan si la famille en a), **aucun cycle**, **profondeur maximale 3** depuis chaque point d'entrée, aucun nœud inatteignable, 3 à 5 réponses par question, pas de phrase d'entrée en double ni sans mot significatif, `unknown` réservé. L'absence d'impasse est donc garantie à la validation (toute réponse mène à un nœud ou à une feuille) et vérifiée aussi par un test exhaustif de tous les chemins.

### Algorithme

**Reconnaissance du point d'entrée** (`matchEntryPoint`) : sur les mots de la requête (normalisation ci-dessus), une phrase correspond si **tous** ses mots sont dans la requête (égalité, ou une faute d'édition pour les mots de 5 lettres et plus des deux côtés) et s'il y a au plus **3 mots en trop** (`MAX_EXTRA_TOKENS`). La phrase **la plus longue** gagne, puis celle avec le moins de mots en trop, puis l'ordre du fichier.

**Choix par défaut** (« Je ne sais pas », question sautée, id invalide) — `defaultAnswerIndex` : score de chaque réponse, en millièmes :

```
score = 1000 × (nombre de champs d'affinité qui correspondent)  +  10 × prior  +  500 si la réponse mène à une famille choisie récemment
```
Champs d'affinité comparés : `situation` (une valeur du profil dans la liste), `difficulties` (idem), `energy_peak` (valeur du profil dans la liste), `time_bucket` (tranche de l'heure locale dans la liste), `has_children` (`children_count` renseigné et différent de `"0"`). Un signal (1000) l'emporte toujours sur une priorité (au plus 990) ; l'ajout récent (500) l'emporte sur une priorité seule mais pas sur un signal. Égalité : **la première réponse du fichier**. Tranches : matin 5 à 10 h, après-midi 11 à 17 h, soir 18 à 22 h, nuit 23 à 4 h (heure invalide : aucune tranche).

**Parcours** (`refine`) : on suit les réponses données dans l'ordre ; une réponse inconnue ou `unknown` est remplacée par la réponse par défaut ; les réponses en trop après une feuille sont ignorées. **Résultat provisoire** : toujours calculé, dès 0 réponse, en descendant par les choix par défaut depuis le nœud courant jusqu'à une feuille. Il s'affine donc à chaque réponse ; la personne peut s'arrêter à tout moment. Sortie : `steps`, `questions_answered` (≤ 3), `next_question` (nœud et ids des réponses, ou `null`), `provisional`, `complete`.

Mesure (test) : sur les 56 phrases floues, 100 % atteignent la famille et le sous-thème attendus avec au moins 3 propositions, en « Je ne sais pas » partout, sans IA ; l'exploration exhaustive vérifie aussi chaque chemin possible.

## Échelle de décision (`src/service/ladder.ts`)

`DecisionLadder.decide(input)` parcourt, du moins cher au plus cher :

0. **Validation d'entrée** : même garde-fou que la requête IA (vide, plus de 1000 caractères, e-mail, longue suite de chiffres) et famille de contexte connue. Refus = décision `invalid`, aucun traitement.
1. **Point d'entrée vague exact** (la requête n'est que la phrase vague, 0 mot en trop) : décision `refinement`, avec le résultat provisoire.
2. **Complétion locale** : si le meilleur `match ≥ 600` et que la requête n'est pas ambiguë : décision `local` (5 suggestions).
3. **Famille de contexte déjà choisie** (réponse à une clarification) : liste fermée dans cette famille (ou ses plus populaires), décision `local`. Jamais d'IA.
4. **Affinage** (phrase floue avec quelques mots en plus) puis **clarification** : si la requête est ambiguë, question à choix fermé sur les familles (`clarify.family`, 3 ou 4 options + « Je ne sais pas ») ; l'app rappelle ensuite `decide` avec `context_family`.
5. **Cache** (clé = SHA-256 de la version, de la famille de contexte et des mots normalisés triés et dédoublonnés ; **aucun texte ni identifiant** dans la clé ni dans la valeur, qui est une liste d'ids de banque). Un résultat en cache est servi sans consentement ni connexion (rien n'est envoyé). Mots significatifs totalisant moins de 4 lettres : repli `too_short`, pas de cache ni d'IA.
6. **IA sélectrice**, seulement si : service IA configuré, personne connectée, consentement, quotas et plafonds respectés. Appel au service `analyzeGoal` existant (2 tentatives au plus, sortie validée contre la banque de plans). La famille de plans renvoyée est convertie en famille de complétions ; les suggestions sont les entrées de cette famille classées par recouvrement avec les propositions choisies, puis popularité, puis diversifiées. Réponse rejetée, erreur, famille `unknown` : repli. Sinon, résultat mis en cache et décision `ai`.
7. **Repli manuel** : décision `fallback` avec la raison et la liste de toutes les familles pour un choix à la main (`ai_disabled`, `not_authenticated`, `no_consent`, `quota_user_calls`, `quota_user_cost`, `quota_global_cost`, `too_short`, `ai_error`, `ai_rejected`, `ai_unknown`, `no_completions`). Aucun blocage.

L'étape 6 n'est jamais atteinte pour une phrase résolue avant. Le texte de la personne n'est transmis qu'à l'étape 6 (comme donnée, dans le message utilisateur existant) et n'est jamais journalisé ni stocké.

### Cache, quotas, coût, compteurs

- `CacheStore<V>` (interface asynchrone : `get`, `set`, `size`) : implémentation `MemoryCache` (durée de vie par entrée et **taille bornée**, éviction du moins récemment utilisé). Défauts : TTL 7 jours, 5000 entrées. À remplacer plus tard par une table Supabase sans toucher à l'échelle.
- `QuotaTracker` (`usage.ts`), paramétrable : `maxAiCallsPerUserPerDay` (20), `maxCostUsdPerUserPerDay` (0,02 USD), `maxCostUsdGlobalPerDay` (5 USD), `assumedCostUsdPerCall` (0,0005 USD, utilisé quand le fournisseur ne rapporte pas le coût). Jour = date UTC. **Valeurs de départ à calibrer** après l'évaluation réelle. Un appel dont la réponse est rejetée compte quand même. En mémoire : à persister côté serveur pour une vraie exploitation.
- `DecisionStats` : compteurs `local / refinement / clarification / cache / ai / fallback / invalid`, `shareWithoutAi()` (local + affinage + clarification + cache, sur les demandes valides), `aiShare()` et coût IA cumulé. À exposer en agrégé uniquement (jamais de texte).

### Mesure sans IA dans `npm run eval` / `npm run eval:mock`

Après le tableau des modèles, l'évaluation passe les phrases du jeu de cas dans l'échelle **sans étape IA** et affiche la part résolue sans IA. Ce jeu est un jeu de **test** (il contient des pièges et des phrases hors banque écrites exprès) : le chiffre détecte une régression, il ne prédit pas la production. L'objectif de 90 % se mesurera sur de vraies saisies, après consentement, avec des statistiques anonymes.

## Pour l'agent iOS

1. Copier `banks/completions.json` et `banks/refinement.json` (même schéma, `schema_version` 1) ; le libellé affiché vient toujours de la banque, jamais du serveur.
2. Implémenter `normalize`, le moteur et l'affinage à l'identique (entiers uniquement), puis faire passer **tels quels** `test/fixtures/completion-cases.json` (sections `normalization`, `edit_distance`, `completion`, `ladder`) et `test/fixtures/vague-cases.json`. L'ordre des ids compte.
3. Points de vigilance : le pliage NFD/diacritiques (utiliser une décomposition Unicode explicite plutôt qu'une option de locale), la découpe en unités UTF-16 pour les 200 derniers caractères, la comparaison d'ids par ordre d'octets (ids ASCII), pas de `Double` dans les scores.
4. Les étapes cache et IA existent seulement côté serveur ; l'app applique localement les étapes 0 à 4 et appelle le serveur ensuite (avec consentement).

---

# Assistant et événements préparés

Spécification : `docs/specs/assistant-evenements.md` (sections 2, 3 et 4). Comme pour les complétions, tout ce qui suit est du **code de référence** : une spécification exécutable pour l'implémentation Swift. Aucun appel réseau, aucune clé : tout est testé hors ligne (`npm test`, 235 tests au total dont 76 pour les événements).

## Règle de transparence (à respecter dans toutes les apps)

- L'assistant est un **personnage de l'app** : un nom, un ton, une façon de parler. Ce n'est pas une promesse de calcul : l'app ne dit jamais que « l'IA a réfléchi » ou « l'IA a généré » quand une proposition vient d'une banque (types d'événements, jalons, idées, modèles de messages, décalage de dates : tout est local et préécrit). Libellés autorisés : « je te propose », « idées », « suggestions ». Pas de faux effet de réflexion ni de chargement artificiel.
- Si la personne demande sincèrement « es-tu une IA ? » ou « comment tu fonctionnes ? », l'assistant répond la vérité en une phrase : « Je suis l'assistant intégré à l'app. Mes idées viennent de suggestions préparées, et parfois d'un service d'intelligence artificielle si tu l'autorises. » (texte à localiser dans l'app, pas dans le serveur).
- Quand un service d'IA est réellement utilisé (décision `ai` de `decideEvent`) : consentement **avant** le premier envoi, mention dans les réglages et la politique de confidentialité. Sans consentement ni connexion, aucun appel n'est fait (testé).
- Même alors, l'IA ne produit aucun texte : elle renvoie des **identifiants** (type d'événement, idées candidates), validés contre les banques. Un champ en trop, un texte libre, un id inconnu ou une idée hors de la liste fournie rejettent toute la réponse.

## Fichiers

| Fichier | Rôle |
|---|---|
| `banks/events.json` | 17 types d'événements (11 compte à rebours, 6 suivis), 170 jalons au total, 17 précisions `eq.*`. |
| `banks/ideas.json` | 148 idées : 81 cadeaux, 22 activités, 20 repas, 25 sorties. |
| `banks/message-templates.json` | 17 modèles de messages, chacun en 3 tons × fr/en. |
| `src/contract/events.ts` | Schémas Zod et validation de cohérence des trois banques ensemble (`buildEventBanks`, `loadEventBanks`). |
| `src/contract/event-response.ts` | Réponse stricte attendue de l'IA (type d'événement + ids d'idées). |
| `src/events/dates.ts` | Dates civiles `AAAA-MM-JJ`, numéro de jour entier, jour de la semaine ISO. |
| `src/events/recognize.ts` | Reconnaissance du type d'événement à partir d'une phrase. |
| `src/events/program.ts` | `generateProgram` (programme daté), `shiftProgram` (changement de date), `place` (plafond par jour). |
| `src/events/ideas.ts` | `selectIdeas` (filtres relation, âge, budget). |
| `src/events/vocabulary.ts` | Vocabulaire des banques : seuls ces mots peuvent partir vers l'IA. |
| `src/openrouter/event-prompt.ts`, `src/service/analyze-event.ts` | Appel IA sélecteur pour les événements (à l'étape 4 de l'échelle). |
| `src/service/ladder.ts` | `DecisionLadder.decideEvent` : échelle de décision des événements. |
| `test/fixtures/events-cases.json` | Jeu de cas partagé avec l'app iOS (voir plus bas). Régénéré par `npm run fixtures:events`. |

Les trois fichiers de banque ont été produits à partir d'un script de rédaction jetable ; **le JSON est la source de vérité**, on le modifie directement. Après toute modification d'une banque ou du moteur : `npm run fixtures:events`, relire le `git diff` de `events-cases.json`, puis `npm test` (le test échoue si le fichier n'est plus synchrone).

## À FAIRE RELIRE : le contenu est un brouillon

Les 17 types, leurs 170 jalons, leurs mots-clés et synonymes, les 148 idées, les 17 modèles de messages (3 tons, fr et en), les phrases d'intro de l'assistant et toutes les traductions anglaises sont des **brouillons** à relire par l'utilisateur avant publication : réalisme des décalages et des durées, ton (bienveillant, sans culpabilisation, courtois dans les messages), exactitude de l'anglais, types manquants, popularités de départ, pertinence des idées par relation / âge / budget, quadrant et domaine par défaut de chaque jalon.

Garde-fous automatiques (test et validation) : aucun chiffre ni symbole de prix (`€ $ £ %`) dans un texte, aucune promesse ni terme médical encadré (`garanti`, `traitement`, `régime alimentaire`, `médecin`…), aucune marque (liste de marques courantes), aucun terme de menace, de conseil juridique ou de pression dans les messages (`avocat`, `tribunal`, `droit`, `mise en demeure`, `immédiatement`…), uniquement les marqueurs `{recipient} {item} {order_ref} {date} {sender}` dans les messages (remplacés **localement** par l'app, jamais envoyés), pas de ponctuation finale dans un libellé ou une idée. Ces garde-fous ne remplacent pas une relecture humaine. Volontairement absent : tout contrôle médical, toute démarche juridique, tout prix.

## Modèle de données

- **Type d'événement** (`ev.<slug>`) : `label`, `kind` (`countdown` = préparation à rebours, `follow_up` = relances après un fait), `popularity` (1 à 100), `keywords` / `synonyms` fr et en, `assistant_line` (une phrase d'intro par ton `gentle` / `neutral` / `motivating`), `question_ids` (précisions, dans l'ordre), `milestones` (6 à 12).
- **Jalon** (`ms.<type>.<slug>`) : `label` fr/en, `offset_days` (négatif ou nul pour un compte à rebours, jusqu'à `MAX_AFTER_EVENT_DAYS` = 14 jours **après** la date pour la récupération, les remerciements, le bilan ; positif ou nul pour un suivi), `minutes` (1 à 600), `domain` (`shopping`, `housework`, `work`, `other`, comme `TaskDomain`), `quadrant` (`now`, `plan`, `quick`, `later`, comme `PriorityQuadrant`), `day_rule` (`any` ou `business` : jamais un jour fermé), `optional` (ignoré quand il est déjà passé), `condition` facultative (`eq`, `neq`, `includes`, `gte`, `lte` sur une précision du type), `link` facultatif (`plan_proposal` : proposition de la banque de plans ; `ideas` : catégorie d'idées ; `messages` : usage de modèle de message).
- **Précisions** : `eq.*` définies dans `events.json` (mêmes types que `questions.json`, jamais de date) ; un type peut aussi réutiliser une question de la banque de plans (`q.level`, `q.registration_status`). Toutes ont une valeur par défaut et la personne peut passer. La date de l'événement, le nom d'une personne ou d'un lieu ne sont **pas** dans les banques : l'app les saisit et les garde en local.
- **Idée** (`idea.<catégorie>_<slug>`) : `text` fr/en, `category` (`gift`, `activity`, `meal`, `outing`), `relations` (`friend`, `parent`, `child`, `partner`, `colleague`, `sibling`, `grandparent`, `host`), `age_bands` (`child`, `teen`, `young_adult`, `adult`, `senior`), `budgets` (`low`, `medium`, `high`), `tags`, `event_type_ids` (vide = tous), `popularity`. Aucune marque, aucun prix.
- **Modèle de message** (`msg.<slug>`) : `usage` (clé reliée par les jalons), `event_type_ids`, `variants.{gentle,neutral,motivating}.{fr,en}` (30 à 320 caractères, courtois, sans menace ni conseil juridique).
- Validation (`buildEventBanks`) : schémas stricts, identifiants uniques **entre les trois fichiers**, références (précisions, propositions de plan, usages de messages, types d'événements des idées et des messages), valeurs de condition dans les options ou bornes de la question, condition portant sur une question posée par le type, jalons rangés par ordre chronologique et cohérents avec le sens (jour J pour un compte à rebours, jour même pour un suivi, au moins trois dates différentes), libellés sans doublon, aucun terme interdit, termes de reconnaissance jamais partagés entre deux types.

## Reconnaissance du type d'événement (`recognize.ts`)

Mêmes principes que le moteur de complétion (normalisation, `tokenScore`, entiers uniquement). La normalisation de base est celle de `completion-cases.json` (200 derniers caractères, pliage NFD, mots vides, pluriel simple). Étapes propres aux événements :

1. **Mots de remplissage** : après normalisation, on retire les mots listés dans `filler_words` du fichier de cas (verbes de préparation, mois, jours, liens de parenté, quantités en toutes lettres, « personnes »…) **et tout nombre**, puis on garde les **6 derniers mots**. « préparer mon marathon pour le 12 avril » donne `marathon`.
2. **Index d'un type** : table `mot → poids` fusionnant fr et en : mots du libellé (600), des synonymes (900), des mots-clés (1000).
3. **Correspondance** : `match = floor(2 × somme(scores) / (2 × reconnus + 1 × inconnus))`, score d'un mot identique à celui des complétions (exact 1000, début de mot 850, faute 700, début approché 600, en millièmes du poids du terme). Écarté si `match < 400`. Un prénom ou un lieu est un mot inconnu : il compte pour un demi-mot.
4. **Classement** : `score = floor((85 × match + 15 × popularité × 10) / 100)`, tri par `(score décroissant, id croissant)`.
5. **Décision** : le meilleur `match` doit atteindre `600` (`LOCAL_THRESHOLD`) sinon `none`. Sont en concurrence les types dont `match ≥ 600` et `match ≥ meilleur − 100` : un seul → `recognized` ; deux ou plus → `ambiguous` avec au plus 4 options (clarification fermée) ; aucun → `none`.

## Programme daté (`program.ts`)

Entrées : `type_id`, `anchor_date` (date de l'événement, ou du fait de départ pour un suivi), `today` (**injectée**, jamais lue du système), `answers` (facultatif, valeurs par défaut sinon), `closed_weekdays` (1 = lundi … 7 = dimanche, défaut `[6, 7]`), `closed_dates`. Toutes les dates sont des **dates civiles** converties en numéro de jour entier : le passage à l'heure d'été ou d'hiver et le fuseau n'ont aucun effet (testé avec plusieurs fuseaux).

1. **Jalons actifs** : ceux dont la condition est vraie avec les réponses (défauts compris). Les autres sont dans `skipped` (`condition`). Une réponse à une question que le type ne pose pas, ou hors options / bornes, est refusée (`unknown_answer`, `bad_answer`).
2. **Date théorique** = `anchor + offset_days`.
3. **Jalons passés** (une tâche d'aujourd'hui n'est pas passée) :
   - compte à rebours, événement aujourd'hui ou à venir : un jalon passé est **ramené à aujourd'hui** (`caught_up`), sauf s'il est `optional` (ignoré, raison `past`) ;
   - compte à rebours, événement **passé** : `status = "event_passed"`, seuls les jalons après la date encore à venir sont gardés (récupération, bilan), le reste est ignoré (`event_passed`) ;
   - suivi : les jalons passés sont **ignorés**, sauf le **dernier jalon passé non facultatif**, ramené à aujourd'hui (la personne reprend à l'étape où elle en est).
4. **Placement** (`place`), plafond `MAX_TASKS_PER_DAY = 3` tâches par jour. L'ordre des jalons du fichier est toujours conservé.
   - Compte à rebours : on part du jour J vers le passé. Un jour plein ou fermé (jalon `business`) fait reculer d'un jour, sans passer sous aujourd'hui ; les jalons déjà passés sont ramenés à aujourd'hui puis avancés jusqu'au premier jour libre sans dépasser le premier jalon futur ; les jalons après la date avancent au premier jour libre.
   - Suivi : tout avance dans le temps (jamais avant aujourd'hui) jusqu'au premier jour libre ; un jalon `business` saute samedi, dimanche et les jours fermés.
   - Quand la fenêtre est trop courte, le plafond est dépassé et la tâche porte `over_cap = true` : l'app propose alors de retirer des tâches (aucune tâche n'est jamais perdue en silence).
5. **Regroupement** : `same_day_count` donne le nombre de tâches du programme le même jour ; les tâches sont triées par `(date, ordre du fichier)`.

Sortie : `tasks[]` (`milestone_id`, `date`, `nominal_date`, `offset_days`, `moved_days`, `minutes`, `domain`, `quadrant`, `link`, `caught_up`, `over_cap`, `same_day_count`), `skipped[]`, `days_until`, `status`. **Aucun texte** : l'app affiche les libellés de la banque par `milestone_id`. Les erreurs sont des `EventInputError` avec un code (`unknown_type`, `bad_date`, `bad_answer`, `unknown_answer`, `bad_closed_weekdays`, `new_date_in_past`, `unknown_milestone`, `duplicate_task`, `bad_idea_query`).

La non-superposition avec les tâches **existantes** du planning (spec : « sans chevauchement ») est le travail du planificateur de l'app : ce moteur ne donne que des **jours**, pas des créneaux horaires.

## Changement de date (`shiftProgram`)

Entrées : type, ancienne et nouvelle date, `today`, et les tâches liées (`milestone_id`, `date`, `done`).

- Une tâche **terminée** ne bouge jamais (`done`). Une tâche **en retard** (date avant aujourd'hui, non terminée) ne bouge pas non plus et est marquée `missed` : l'app la propose à la replanification, sans rouge ni culpabilité.
- **Compte à rebours**, proportionnel : avec `durée = date de l'événement − aujourd'hui`, `reste_nouveau = floor((2 × reste_ancien × durée_nouvelle + durée_ancienne) / (2 × durée_ancienne))` (arrondi à la moitié supérieure), nouvelle date = nouvelle date de l'événement − `reste_nouveau`. Une tâche après la date suit la nouvelle date à l'identique. Exemple : 60 jours devenant 30 jours, une tâche à 30 jours de l'événement passe à 15 jours.
- **Suivi** : translation rigide de la différence entre les deux dates, jamais avant aujourd'hui.
- Le plafond par jour et les jours fermés s'appliquent ensuite comme à la génération, en comptant les tâches immobiles. Une nouvelle date de compte à rebours antérieure à aujourd'hui est refusée (`new_date_in_past`).
- Sortie : pour chaque tâche `old_date`, `new_date`, `state` (`moved`, `unchanged`, `done`, `missed`), `over_cap`. L'app affiche l'aperçu et applique après confirmation.

## Idées (`ideas.ts`)

`selectIdeas(bank, { relation?, age_band?, budget?, category?, event_type_id?, tags?, exclude_ids?, limit? })`. Filtres fermés ; un événement fourni exclut les idées réservées à un autre événement (une idée sans événement vaut pour tous). Score = `popularité × 10 + 300` (si l'idée cite l'événement) `+ 100` par étiquette demandée. Tri par `(niveau, score décroissant, id croissant)`, 6 résultats par défaut (12 au plus). Si les filtres sont trop stricts, relâchement progressif **sans jamais renvoyer une liste vide** : niveau 0 = tout respecté, 1 = tranche d'âge relâchée, 2 = âge et budget relâchés, 3 = âge, budget et relation relâchés (catégorie et événement toujours respectés). `exclude_ids` sert à « Autres idées ».

## Échelle de décision des événements (`DecisionLadder.decideEvent`)

Même esprit que `decide`, du moins cher au plus cher :

0. **Validation** : même garde-fou que la requête IA (vide, plus de 1000 caractères, e-mail, longue suite de chiffres), contexte d'idées fermé (`relation`, `age_band`, `budget` seulement), type de contexte connu. Refus = `invalid`.
1. **Type déjà choisi** (`context_type`, réponse à une clarification) : `local`, jamais d'IA.
2. **Reconnaissance locale** : `recognized` → `local`.
3. **Clarification** : `ambiguous` → `clarification` (`clarify.event_type`, 2 à 4 options + « Je ne sais pas »).
4. **Cache** : clé = SHA-256 de la version, du contexte et des **mots filtrés** triés ; aucun texte ni identifiant. Servi sans consentement ni connexion.
5. **IA sélectrice**, seulement si service configuré, personne connectée, consentement, quotas respectés (mêmes quotas que les complétions). **Aucun nom de tiers dans la requête** : seuls les mots présents dans le **vocabulaire des banques** (types, idées, complétions) partent ; un prénom, un lieu, un numéro ou une consigne d'injection n'y figurent pas et sont retirés. Si moins de 4 lettres restent : repli `too_short`. Le contexte d'idées est un triplet de catégories fermées. L'IA répond `{schema_version, event_type_id, idea_ids}` ; les idées doivent figurer parmi les candidats filtrés qu'on lui montre (12 au plus). Une seule nouvelle tentative. Réponse valide et non `unknown` → `ai`, mise en cache.
6. **Repli manuel** : `fallback` avec la raison (`ai_disabled`, `not_authenticated`, `no_consent`, `quota_user_calls`, `quota_user_cost`, `quota_global_cost`, `too_short`, `ai_error`, `ai_rejected`, `ai_unknown`) et la liste de tous les types pour un choix à la main.

Compteurs séparés de ceux des complétions (`eventStats`).

## Constantes (toutes des entiers)

| Constante | Valeur | Rôle |
|---|---|---|
| `ENGINE_VERSION` | 1 | Version du moteur de programme. |
| `MAX_TASKS_PER_DAY` | 3 | Plafond de tâches par jour. |
| `DEFAULT_CLOSED_WEEKDAYS` | 6, 7 | Samedi et dimanche pour les jalons `business`. |
| `MAX_SEARCH_DAYS` | 400 | Garde-fou de recherche d'un jour libre. |
| `MAX_AFTER_EVENT_DAYS` | 14 | Décalage maximal après la date d'un compte à rebours. |
| `W_MATCH` / `W_POPULARITY` | 85 / 15 | Classement des types reconnus. |
| `AMBIGUITY_MARGIN` / `MAX_OPTIONS` | 100 / 4 | Ambiguïté et nombre d'options de clarification. |
| `LOCAL_THRESHOLD` / `MIN_MATCH` | 600 / 400 | Repris de `CONSTANTS` du moteur de complétion. |
| `POPULARITY_MULTIPLIER` / `EVENT_BONUS` / `TAG_BONUS` | 10 / 300 / 100 | Score d'une idée. |
| `DEFAULT_LIMIT` / `MAX_LIMIT` / `MAX_EXCLUDED` | 6 / 12 / 100 | Idées renvoyées. |

Toutes sont recopiées dans la section `constants` de `events-cases.json`.

## Jeu de cas partagé : `test/fixtures/events-cases.json`

Sections : `constants`, `filler_words`, `dates` (numéro de jour, jour de la semaine, jour suivant et précédent, autour des passages à l'heure d'été et d'hiver et des années bissextiles), `event_tokens`, `recognition` (phrase → type attendu, ambiguïté ou rien ; 97 phrases fr et en dont fautes, emoji, injection), `ladder` (décisions sans IA), `programs` (type + date + réponses → liste datée complète), `shifts` (changement de date → nouvelles dates et états), `ideas` (filtres → ids ordonnés et niveaux). Les entrées sont écrites à la main dans `build-events-cases.ts`, les sorties sont un instantané du moteur : **relire le `git diff`** avant de valider une régénération.

## Pour l'agent iOS

1. Copier `banks/events.json`, `ideas.json` et `message-templates.json` (mêmes `schema_version` 1) avec `completions.json`. Les libellés affichés viennent **toujours** des banques, jamais du serveur ni de l'IA.
2. Implémenter, à l'identique et en entiers : `dates` (algorithme « days from civil », **aucun** `Date`, `Calendar` ni fuseau), la reconnaissance (normalisation de `completion-cases.json` + `filler_words` + retrait des nombres), `generateProgram`, `shiftProgram`, `place`, `selectIdeas`. Faire passer **tels quels** les cas de `events-cases.json` (sections `dates`, `event_tokens`, `recognition`, `programs`, `shifts`, `ideas`, `ladder`) : l'ordre des tâches et des ids compte. Comparer les ids par ordre d'octets (ASCII), jamais de `Double` dans les scores.
3. Présenter le programme à l'utilisateur **avant** de créer quoi que ce soit : cases à cocher par jalon, déplacement et retrait, puis « Valider ». C'est le planificateur de l'app qui trouve les créneaux horaires sans chevaucher l'existant ; `over_cap` et `caught_up` sont des signaux à montrer sans alarme ni couleur rouge.
4. Le nom d'une personne, d'un lieu, la date et les réponses restent **en local** (`Event` sur l'appareil). Pour les idées, n'envoyer à l'IA que des catégories fermées (relation, tranche d'âge, budget). Remplacer les marqueurs `{recipient}`, `{item}`, `{order_ref}`, `{date}`, `{sender}` des messages **sur l'appareil** ; la personne copie le message, l'app n'envoie rien à des tiers.
5. Ton : choisir la variante `gentle` / `neutral` / `motivating` des `assistant_line` et des messages selon le profil.
6. Textes de transparence : voir la règle en tête de cette section ; ne jamais écrire que l'IA a généré une suggestion issue d'une banque.
7. Étapes 0 à 3 de l'échelle en local ; l'étape IA n'existe que côté serveur, avec consentement.
