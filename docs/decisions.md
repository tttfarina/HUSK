# Journal des décisions

Une entrée par décision structurante (choix de stack, de bibliothèque, de modèle de données…). Les plus récentes en haut.

## Modèle

### AAAA-MM-JJ : titre de la décision
- **Contexte** : pourquoi la question se pose.
- **Décision** : ce qui est retenu.
- **Alternatives écartées** : et pourquoi.
- **Conséquences** : ce que cela impose.

---

### 2026-12-21 : contrat d'API v1 (`docs/api/openapi.yaml`)
- **Contexte** : le contrat doit servir aux trois clients avant tout code.
- **Décision** : (1) le catalogue servi par `GET /v1/catalog` ne contient aucun texte affiché (identifiants, bornes, options) ; (2) le profil envoyé à l'IA est un objet à champs fermés (énumérations), jamais du texte libre ; (3) les réponses en texte libre ne sont jamais préremplies par l'IA ; (4) quota décompté uniquement pour une réponse IA valide ; (5) synchronisation par révision par enregistrement (`base_revision`, conflit renvoyé sans écrasement) ; (6) le profil serveur stocke jour et mois de naissance et une tranche d'âge, pas la date complète ; (7) `schema_version` unique pour catalogue et contrat IA.
- **Conséquences** : les libellés FR/EN restent dans les apps ; plusieurs bornes et listes d'options sont provisoires (voir `docs/api/README.md`, points ouverts).

### 2026-12-21 : backend sur Supabase (option B)
- **Contexte** : comparaison de trois options dans `docs/backend-techno.md`.
- **Décision** : Supabase (authentification Apple, Google, e-mail, PostgreSQL) avec des fonctions TypeScript (Hono + Zod) pour le proxy OpenRouter et la validation du contrat IA.
- **Alternatives écartées** : serveur TypeScript autonome (option A, repli possible), Python FastAPI (option C).
- **Conséquences** : le proxy IA et le contrat sont écrits dans un module indépendant de Supabase, pour pouvoir basculer vers l'option A. Contrat OpenAPI rédigé dans `docs/api/` avant le code. Prix et limites des offres non vérifiés : à confirmer avant la production.
- **Encore ouvert** : budget mensuel maximal, région UE obligatoire pour toutes les données, âge minimum (13 ou 15 ans).

### 2026-12-21 : l'IA choisit dans des listes fermées
- **Contexte** : les questions et plans doivent rester cadrés, prévisibles et testables.
- **Décision** : l'IA ne génère aucun texte affiché. Elle choisit un type de demande, des questions dans une banque et un modèle de plan dans une liste, avec des paramètres bornés, en JSON validé strictement. Un sélecteur local sert de repli sans IA.
- **Conséquences** : contenu écrit, traduit et testé par nous ; réponses invalides rejetées automatiquement ; coût faible ; une banque de questions à maintenir. Voir `docs/specs/objectif-guide.md`.

### 2026-12-21 : IA via OpenRouter, derrière un backend
- **Contexte** : l'objectif guidé pose des questions adaptées au texte libre de l'utilisateur.
- **Décision** : appeler un modèle de langage via OpenRouter, uniquement depuis un backend proxy. L'app iOS parle au backend, jamais directement à OpenRouter.
- **Alternatives écartées** : règles locales seules (trop rigides), IA sur l'appareil (disponibilité limitée). Les règles locales restent le repli hors ligne.
- **Conséquences** : un backend est nécessaire dès la v1 (authentification, quotas, clé secrète) ; consentement et politique de confidentialité requis ; coût par usage à maîtriser.

### 2026-12-21 : mise en place des agents
- **Contexte** : développement du projet par plusieurs agents spécialisés.
- **Décision** : trois agents versionnés dans `.claude/agents/` (développement, qualité, sécurité).
- **Conséquences** : l'auditeur est en lecture seule ; aucun agent ne commite sans demande.
