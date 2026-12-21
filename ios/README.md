# ios/

- `Core/` : Swift Package `CaptureCore` (modèle SwiftData, logique, view model, tests). Sans interface.
- `AppSources/` : sources SwiftUI de l'app et `Localizable.xcstrings` (fr / en).

Non compilé, non testé (pas de Mac).

## Brancher dans Xcode

1. Xcode > File > New > Project > iOS App (SwiftUI), cible minimale iOS 17. Enregistrer le projet dans `ios/`.
2. Supprimer `ContentView.swift` et le fichier `@main` générés.
3. Glisser le contenu de `AppSources/` dans le projet (ne pas copier si possible, cocher la cible de l'app).
4. File > Add Package Dependencies > Add Local... > choisir `ios/Core`, ajouter le produit `CaptureCore` à la cible de l'app.
5. Vérifier que le String Catalog a bien `fr` et `en` dans Project > Info > Localizations.
6. Tests : `cd ios/Core && swift test` sur Mac, ou schéma `CaptureCore` dans Xcode (Cmd+U).

## À configurer dans Xcode

- **Data Protection** : Signing & Capabilities > + Capability > Data Protection, puis choisir `NSFileProtectionComplete` (données illisibles tant que l'appareil est verrouillé) ou `CompleteUntilFirstUserAuthentication` / `CompleteUnlessOpen` si l'app doit écrire en arrière-plan (futurs App Intents, synchronisation). Noter le choix dans `docs/decisions.md`. Nécessite un compte développeur pour les profils de signature.
- **Sauvegardes** : décision à prendre sur l'exclusion du stockage des sauvegardes iCloud / iTunes (`isExcludedFromBackup`). Par défaut les notes sont sauvegardées (avantage : récupération sur un nouvel appareil ; inconvénient : copie hors de l'appareil). À trancher avec la future synchronisation.
- Limite de note : 5 000 caractères (`NoteText.maxLength`), refus sans troncature.
