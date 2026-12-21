# HUSK

Application d'organisation du quotidien : transformer tâches, rendez-vous et idées en un planning visuel, mieux percevoir le temps, démarrer plus facilement et construire des routines, sans que l'organisation devienne une source de pression.

Le nom définitif de l'application n'est pas encore choisi.

## Plateformes

Développées une par une :

1. **iOS** (Swift, SwiftUI, iOS 17+) : en cours, dans [ios/](ios/).
2. Android : à venir.
3. Web : à venir.

Un backend commun (Supabase) est prévu.

## Structure du dépôt

```
ios/Core/         package Swift testable (modèle et logique)
ios/AppSources/   vues SwiftUI et textes
.github/          workflow de compilation et de tests (macOS hébergé)
```

## Démarrage (iOS)

Voir [ios/README.md](ios/README.md) pour créer le projet Xcode et brancher le package.

Les tests du package se lancent sur un Mac avec :

```
cd ios/Core
swift test
```

Ils tournent aussi automatiquement sur GitHub Actions (workflow « iOS Core »).

## Documentation

La documentation de travail (vision, spécifications, décisions, contrat d'API) est conservée en local et n'est pas versionnée dans ce dépôt.
