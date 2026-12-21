# Spec : Capture rapide

Plateforme : iOS (iPhone), v1. Pilier 5 de [docs/vision.md](../vision.md).

## Objectif
Noter une pensée, une tâche ou une idée en moins de 5 secondes, sans l'organiser sur le moment, pour ne plus avoir à la garder en tête.

## Comportement attendu

### Capturer
- Un bouton « + » est visible en permanence sur l'écran principal.
- Il ouvre un champ de saisie, clavier déjà affiché et focus actif.
- Valider (touche retour ou bouton) enregistre la note et vide le champ pour permettre d'enchaîner une autre note. Un retour visuel discret confirme l'ajout.
- Aucun champ obligatoire : ni titre, ni date, ni catégorie, ni priorité. Seul le texte compte.
- Une note vide (ou faite uniquement d'espaces) n'est pas enregistrée, sans message d'erreur.
- Le texte est conservé tel quel, y compris les retours à la ligne et les emojis.

### Consulter la liste « À trier »
- Les notes apparaissent du plus récent au plus ancien, avec le texte et l'heure ou la date relative de capture.
- Un état vide bienveillant s'affiche quand il n'y a aucune note (ex. « Rien dans ta tête pour l'instant »).

### Organiser une note (plus tard, depuis la liste)
- Modifier le texte.
- Supprimer (balayage), avec possibilité d'annuler juste après.
- Transformer en tâche : crée une tâche avec ce texte et retire la note de la liste. Le détail de la tâche (date, durée, étapes) relève des specs « planning du jour » et « décomposition en étapes ».

### Hors ligne et persistance
- Fonctionne sans réseau, aucune connexion requise.
- Les notes sont stockées sur l'appareil (SwiftData) et conservées après fermeture de l'app ou redémarrage.

## Modèle de données
`Note` : identifiant, texte, date de création, date de dernière modification, état (à trier / transformée en tâche).

## Critères d'acceptation
- [ ] Depuis l'écran principal, ajouter une note prend un seul geste d'ouverture puis la saisie, sans écran intermédiaire.
- [ ] Le clavier est affiché à l'ouverture de la saisie.
- [ ] Une note vide n'est pas créée.
- [ ] On peut enchaîner plusieurs ajouts sans rouvrir la saisie.
- [ ] Les notes survivent à un redémarrage de l'app.
- [ ] Tout fonctionne en mode avion.
- [ ] Une note peut être modifiée, supprimée (avec annulation) et transformée en tâche.
- [ ] La liste et le bouton « + » sont utilisables avec VoiceOver et Dynamic Type au plus grand réglage.
- [ ] Textes en français et en anglais, via le String Catalog.
- [ ] Les animations respectent « Réduire les animations ».

## Tests attendus (logique, sans interface)
- Création : texte valide, texte vide, espaces seuls, retours à la ligne.
- Tri par date de création décroissante.
- Suppression puis annulation.
- Transformation en tâche : la note quitte la liste « À trier ».

## Données et vie privée
Les notes sont du texte libre, potentiellement très personnel.
- **Au repos** : stockage local protégé par la protection des données iOS (NSFileProtectionComplete ou CompleteUnlessOpen, à choisir à la création du projet Xcode). Décision à prendre sur l'exclusion du stockage des sauvegardes iCloud.
- **Aucune sortie de l'appareil** en v1 : pas de réseau, pas d'analyse. Le jour où les notes iront vers le backend ou l'IA, un **consentement explicite** est exigé, avec un point de contrôle unique dans le code qui refuse tout envoi sans consentement enregistré.
- **Journaux** : jamais de texte de note dans les logs, les erreurs affichées ou les rapports de plantage.
- **Longueur** : une note est limitée à 5 000 caractères, sans troncature silencieuse (message bienveillant à la saisie).
- **Suppression** : après suppression, le texte peut subsister dans les pages libérées de la base tant qu'elles ne sont pas réutilisées ; cela ne vaut pas effacement sécurisé. L'effacement complet est couvert par la suppression de compte et des données.
- **Aperçu de l'app** : floutage de la liste au passage en arrière-plan à envisager (v2).

## Lien avec l'objectif guidé
Une note de la liste « À trier » pourra être « développée » avec le parcours de questions décrit dans [objectif-guide.md](objectif-guide.md). Une pensée trop vague pour ce parcours est enregistrée ici comme simple note.

## Hors périmètre
Dictée vocale, widget, raccourci Siri, partage depuis d'autres apps, pièces jointes, catégories ou étiquettes, rappel, synchronisation entre appareils. Prévus plus tard.

## Questions ouvertes
- La capture doit-elle aussi être accessible depuis l'écran verrouillé ou un bouton Action (plus tard) ?
- Faut-il une limite de longueur par note ?
- Que devient la note après transformation : supprimée, ou conservée en archive ?

## Notes techniques
- Code dans `ios/`. Séparer le modèle `Note`, la logique (création, validation, tri) et les vues pour tester la logique sans interface.
- Environnement sans Mac : le code ne pourra être compilé ni testé ici ; à signaler dans le rapport de l'agent.
