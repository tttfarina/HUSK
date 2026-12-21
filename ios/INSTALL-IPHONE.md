# Installer l'app sur votre iPhone depuis Windows

Non vérifié : cette procédure n'a jamais été exécutée. Les outils et les règles d'Apple évoluent, vérifiez leurs documentations avant de vous y fier.

## Principe
GitHub compile l'app sur un Mac hébergé et produit un fichier `HUSK.ipa` **non signé**. Vous le signez avec votre Apple ID gratuit et l'installez par USB depuis Windows.

## 1. Récupérer l'IPA
1. GitHub > onglet **Actions** > workflow **iOS IPA** > **Run workflow** (branche `dev`).
2. Quand l'exécution est verte, ouvrez-la et téléchargez l'artefact **HUSK-ipa** (un zip contenant `HUSK.ipa`). Il est conservé 7 jours.
3. Si l'exécution échoue, copiez le message de l'étape rouge et donnez-le à Claude.

## 2. Préparer Windows
- Installez **iTunes** (version du site d'Apple, pas celle du Microsoft Store si l'outil de signature la refuse) ou **Apple Devices**, pour que Windows reconnaisse l'iPhone.
- Installez **Sideloadly** (ou AltStore). Branchez l'iPhone en USB et acceptez « Faire confiance à cet ordinateur ».

## 3. Signer et installer
1. Ouvrez Sideloadly, glissez `HUSK.ipa`, saisissez votre Apple ID (conseil : un Apple ID dédié aux tests).
2. Cliquez sur **Start**. L'outil signe l'app avec un certificat gratuit et l'installe.
3. Sur l'iPhone : Réglages > Général > VPN et gestion de l'appareil > faites confiance à votre Apple ID.
4. Activez le **mode développeur** si iOS le demande (Réglages > Confidentialité et sécurité > Mode développeur), puis redémarrez.

## Limites du compte gratuit
- L'app **expire au bout de 7 jours** : il faut la réinstaller. Vos notes locales peuvent être perdues si l'app est désinstallée.
- Nombre d'apps et d'identifiants limité par semaine.
- Pas de notifications push, de Sign in with Apple, d'abonnements réels : ces fonctions demandent un compte développeur payant.
- Pour distribuer plus largement ou sans expiration : programme développeur Apple (TestFlight).
