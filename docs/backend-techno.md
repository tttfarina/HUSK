# Choix de technologie du backend (proposition)

Statut : **proposition, en attente de décision de l'utilisateur**. Aucun projet ni code n'a été créé. Une fois le choix fait, il sera consigné dans `docs/decisions.md` et les commandes dans `CLAUDE.md`.

## Besoins retenus (rappel)

- Un backend commun à iOS (d'abord), Android et web.
- Proxy vers OpenRouter : la clé reste côté serveur. Réponse du modèle validée strictement contre le contrat de `docs/specs/objectif-guide.md` (JSON court, `schema_version`, identifiants dans des listes fermées, au plus 5 questions, valeurs bornées). Pas de streaming. Un appel dure quelques secondes au plus, avec délai d'attente et une nouvelle tentative.
- Comptes : Sign in with Apple, Google, e-mail + mot de passe. Suppression de compte et export des données (RGPD, App Store).
- Quotas, limitation de débit par utilisateur, journalisation du coût sans le texte de l'utilisateur.
- Stockage et synchronisation optionnels (profil, objectifs, plans, notes), apps hors ligne d'abord. Données sensibles (situation familiale) : hébergement dans l'UE préférable.
- Contrainte : développeur solo, budget modeste, Windows, pas de Mac. Charge faible au départ (un petit JSON par parcours d'objectif).

## Avertissement sur les chiffres

Je n'ai pas pu vérifier les tarifs ni les limites des offres gratuites (pas d'accès au web pendant cette tâche). Les montants ci-dessous sont des **ordres de grandeur issus de ma connaissance générale, à revérifier sur les sites des fournisseurs avant tout engagement**. Les offres gratuites changent souvent (mise en pause de projets inactifs, limites de requêtes, régions disponibles). Le coût de l'IA (OpenRouter) est indépendant de l'option choisie : il dépend du modèle, et reste faible vu la taille des échanges, mais il n'est pas chiffré ici.

---

## Option A : TypeScript, serveur classique (Hono ou Fastify) + PostgreSQL managé

- **Langage / framework** : TypeScript sur Node.js. Hono (léger) ou Fastify. Validation avec Zod (le même schéma sert à valider la réponse du modèle, les entrées et à générer l'OpenAPI).
- **Base de données** : PostgreSQL managé (Neon, Scaleway, Supabase seul comme base, ou autre), région UE. ORM léger (Drizzle ou Prisma) ou requêtes paramétrées.
- **Authentification** : bibliothèque côté serveur (par exemple Better Auth) gérant e-mail + mot de passe, Apple et Google ; jetons ou sessions. Service d'envoi d'e-mails à ajouter (vérification, réinitialisation).
- **Hébergement** : conteneur chez un hébergeur PaaS avec région UE (Fly.io, Railway, Render, Scaleway Serverless Containers), ou petit VPS UE (Hetzner, Scaleway, OVH).

**Avantages**
- Maîtrise totale du contrat d'API, du proxy IA, des quotas et des logs (aucun texte utilisateur journalisé, par construction).
- Même langage possible pour le futur client web ; schémas partagés.
- Portable : aucun verrouillage fort, migration d'hébergeur simple (conteneur + Postgres standard).
- Excellent pour les tests : faux service OpenRouter, tests de contrat, tout s'exécute en local sous Windows.

**Inconvénients**
- Il faut construire et maintenir soi-même l'authentification (réinitialisation de mot de passe, vérification d'e-mail, jetons Apple/Google, suppression de compte). C'est la partie la plus risquée en sécurité pour un développeur solo.
- Il faut exploiter le serveur : déploiements, sauvegardes, mises à jour, surveillance.

**Coût (ordre de grandeur, à vérifier)** : départ environ 5 à 20 EUR/mois (petit conteneur ou VPS + base managée, certaines offres gratuites existent mais avec limites) ; à l'échelle (milliers d'utilisateurs actifs) quelques dizaines à une centaine d'EUR/mois, hors IA.

**Complexité solo** : moyenne à élevée (surtout auth et exploitation).

**Adéquation IA / schémas** : très bonne. Appels `fetch` avec délai (`AbortController`) et nouvelle tentative bornée triviaux ; Zod valide de façon stricte (champs inconnus refusés).

**Données UE** : faisable (régions Francfort, Paris, Amsterdam selon fournisseurs). À confirmer pour chaque service choisi, y compris l'envoi d'e-mails.

---

## Option B : Supabase (Auth + PostgreSQL) + fonctions TypeScript (Edge Functions ou petit serveur Hono)

- **Langage / framework** : TypeScript. Le proxy IA, les quotas et l'export/suppression sont écrits comme fonctions (Edge Functions Supabase, qui tournent sous Deno), idéalement avec Hono, qui s'exécute aussi sur Node : le code reste portable.
- **Base de données** : PostgreSQL fourni par Supabase, région UE (Francfort ou autre, à choisir à la création du projet). Règles d'accès par ligne (RLS) pour isoler les données de chaque utilisateur.
- **Authentification** : Supabase Auth, qui gère e-mail + mot de passe, Apple, Google, réinitialisation, vérification, jetons. SDK existants pour Swift, Kotlin et JavaScript, donc les trois plateformes en profitent.
- **Hébergement** : Supabase (géré). Rien à administrer côté serveur.

**Avantages**
- Supprime la partie la plus lourde et sensible du travail solo : l'authentification et la gestion des sessions.
- Base Postgres standard : on peut quitter Supabase en exportant la base (moins de verrouillage qu'un BaaS propriétaire).
- Un seul fournisseur pour auth, base, fonctions, sauvegardes. Les clients Swift/Kotlin/web partagent le même SDK.
- Démarrage rapide, coût de départ bas.

**Inconvénients**
- Dépendance à un fournisseur pour l'auth ; il faut apprendre RLS et les limites des Edge Functions (durée d'exécution, mémoire, démarrage à froid : valeurs à vérifier dans la documentation actuelle).
- Environnement Deno des fonctions un peu différent de Node ; tests et débogage local demandent la CLI Supabase (Docker, installable sous Windows).
- Quotas et limitation de débit à écrire quand même (compteurs en base, mises à jour atomiques).
- Sign in with Apple nécessite de toute façon un compte développeur Apple (hors de portée pour l'instant, quelle que soit l'option).
- Le contrat OpenAPI reste à rédiger et à maintenir à la main ou via Zod.

**Coût (ordre de grandeur, à vérifier)** : une offre gratuite existe, mais avec limites et risque de mise en pause des projets inactifs, donc non adaptée à la production ; l'offre payante d'entrée était d'environ 25 USD/mois. À l'échelle : croissance par paliers, dizaines à centaines d'EUR/mois, hors IA.

**Complexité solo** : faible à moyenne.

**Adéquation IA / schémas** : bonne. Mêmes `fetch` et Zod qu'en option A ; contrainte principale : délais maximum d'une fonction (largement suffisant pour un appel de quelques secondes, à confirmer).

**Données UE** : région UE sélectionnable ; à vérifier les sous-traitants (e-mails, journaux) et le contrat de traitement des données (DPA).

---

## Option C : Python (FastAPI) + PostgreSQL managé

- **Langage / framework** : Python avec FastAPI et Pydantic (validation stricte, OpenAPI généré automatiquement).
- **Base de données** : PostgreSQL managé UE (même choix qu'en A), SQLAlchemy ou SQLModel.
- **Authentification** : bibliothèque (Authlib, fastapi-users) ou fournisseur externe (Auth0, Clerk, Keycloak auto-hébergé : plus lourd). Pas d'équivalent aussi complet que Better Auth ou Supabase Auth côté Python pour Apple + Google + e-mail.
- **Hébergement** : conteneur chez un PaaS UE ou VPS UE.

**Avantages**
- Pydantic est excellent pour la validation stricte du contrat ; l'OpenAPI est produit directement depuis le code, ce qui sert de contrat aux trois clients.
- Langage lisible, très bon écosystème IA et évaluation (le jeu d'évaluation de prompt de la spec est facile à écrire en Python).

**Inconvénients**
- Aucun langage en commun avec les futurs clients (Swift, Kotlin, web) ; moins de partage de schémas.
- Même charge d'authentification qu'en A, avec des bibliothèques moins intégrées.
- Exploitation identique à A (déploiement, sauvegardes).

**Coût (ordre de grandeur, à vérifier)** : comparable à A (5 à 20 EUR/mois au départ).

**Complexité solo** : moyenne à élevée.

**Adéquation IA / schémas** : excellente. **Données UE** : comme A.

---

## Tableau comparatif

| Critère | A. TypeScript + Postgres (serveur) | B. Supabase + fonctions TypeScript | C. Python FastAPI + Postgres |
|---|---|---|---|
| Authentification | À assembler (bibliothèque) | Fournie (Apple, Google, e-mail) | À assembler, moins intégrée |
| Charge d'exploitation | Moyenne | Faible | Moyenne |
| Complexité solo | Moyenne à élevée | Faible à moyenne | Moyenne à élevée |
| Coût de départ (à vérifier) | environ 5 à 20 EUR/mois | gratuit limité, puis environ 25 USD/mois | environ 5 à 20 EUR/mois |
| Coût à l'échelle (à vérifier) | linéaire, maîtrisé | par paliers | linéaire, maîtrisé |
| Validation du contrat IA | Très bonne (Zod) | Bonne (Zod) | Excellente (Pydantic) |
| Contrat OpenAPI | Généré depuis Zod ou rédigé | Rédigé / généré depuis Zod | Généré automatiquement |
| Tests locaux sous Windows | Simples | Corrects (CLI + Docker) | Simples |
| Verrouillage fournisseur | Faible | Moyen (auth), faible (base) | Faible |
| Partage avec le futur client web | Fort | Fort | Faible |
| Données dans l'UE | Faisable | Faisable (région à choisir) | Faisable |
| Suppression / export RGPD | À écrire | À écrire, facilité par Auth + RLS | À écrire |

## Recommandation : option B, avec une précaution de portabilité

Pour un développeur solo avec un budget modeste, le plus gros risque n'est pas l'appel à OpenRouter (simple dans toutes les options), mais l'authentification à trois méthodes, les sessions, la suppression de compte et l'exploitation d'un serveur. L'option B les délègue à un composant éprouvé, tout en gardant une base PostgreSQL standard et du TypeScript, ce qui limite le verrouillage et prépare le client web.

Précaution : écrire le proxy IA et le contrat avec Hono + Zod dans un module indépendant de Supabase, pour pouvoir le déplacer sur un conteneur (option A) si les limites des fonctions ou le coût posent problème. Rédiger le contrat OpenAPI dans `docs/api/` avant le code.

Points à vérifier avant de s'engager : limites actuelles des Edge Functions (durée, mémoire), conditions de l'offre gratuite et de l'offre payante, région UE et contrat de traitement des données (DPA), service d'e-mails utilisé par l'auth. Si l'un de ces points est bloquant, l'option A est le repli naturel.

## Questions à trancher par l'utilisateur

1. **Priorité : rapidité et peu d'exploitation (option B), ou maîtrise totale et portabilité maximale (option A) ?** Accepte-t-on un fournisseur unique pour l'authentification et la base ?
2. **Budget mensuel maximal avant les premiers revenus**, et acceptation d'un coût fixe (environ 25 USD/mois pour B, à vérifier) dès la mise en production ?
3. **Exigence de localisation des données** : région UE obligatoire pour toutes les données et sous-traitants (recommandé vu les données de famille), et public mineur à partir de 13 ou 15 ans (impacte le consentement et le stockage serveur) ?

Note commune à toutes les options : Sign in with Apple, la validation de notifications push et StoreKit côté serveur ne pourront être testés réellement qu'avec un compte développeur Apple ; le backend sera écrit et testé avec des faux services en attendant.
