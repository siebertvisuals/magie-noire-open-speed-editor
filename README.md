# Speed Toolbox

Faire du Speed Editor de Blackmagic un contrôleur façon TourBox pour Lightroom Classic, sur macOS. Voir [SPEC.md](SPEC.md) et [TOURBOX-ANALYSE.md](TOURBOX-ANALYSE.md).

## État : jalon M0

- `SpeedEditorKit` : protocole HID, authentification, session (touches → appuis/relâchements, LED, mode molette), transport IOKit, faux appareil pour les tests.
- `se-probe` : sonde en ligne de commande qui journalise touches, molette et batterie, et allume les LED des touches tenues.

## Jalon M1 : Lightroom Classic

- `lightroom/SpeedToolbox.lrplugin` : plugin Lua (SDK Adobe) qui écoute sur 127.0.0.1:58761 (commandes) et 58762 (événements) et agit sur les réglages du module Développement.
- `LightroomKit` : protocole texte et connexion au plugin (reconnexion automatique).
- `WheelStepper` (dans `SpeedEditorKit`) : molette → pas entiers, 64 par tour par défaut, avec hystérésis.
- `se-lightroom` : démo. Molette = régler, ROLL tenu = précis, TRIM IN = réglage suivant, CUT = réinitialiser.

Installer le plugin : dans Lightroom Classic, **Fichier › Gestionnaire de modules externes › Ajouter**, puis choisir le dossier `lightroom/SpeedToolbox.lrplugin`. Trace du plugin : `~/Library/Logs/Adobe/Lightroom/LrClassicLogs/SpeedToolbox-trace.txt`. Le menu **Fichier › Modules externes supplémentaires › Speed Toolbox : état** affiche l'état du serveur.

```bash
swift run se-lightroom
```

Vérifié le 2026-12-06 sur Lightroom Classic 16.0 : la molette règle l'exposition, aller-retour de 2 à 39 ms.

**Piège du SDK sur ce Lightroom :** `require` échoue pour tout module du plugin (« Could not load toolkit script », même pour une simple table). Le plugin n'en utilise donc aucun : tout le serveur est dans `Init.lua`, et l'état partagé avec `Status.lua` et `Shutdown.lua` passe par `LrPrefs`. `LrLogger` n'écrit rien non plus : la trace se fait avec `io.open`.

## Jalon M2 : Panneau flottant

- `ToolboxCore` : catalogue des groupes (Lumière, Couleur, Présence, Détail) et logique du panneau, testée sans matériel.
- `speed-toolbox` : l'app. Icône dans la barre de menus (appareil, batterie, plugin, module) et panneau non activant au-dessus de Lightroom, même en plein écran.
- Tenir TRIM IN / TRIM OUT / SLIP SRC / SLIP DEST = choisir un curseur à la molette, relâcher = valider ; appui court = dernier curseur du groupe. Molette = régler, ROLL tenu = précis, CUT = réinitialiser, ESC = valeur d'avant le réglage (ou annuler le choix). Masquage après 2 s.
- Vérifié le 2026-12-06 dans Lightroom.
- Reste : actions Bibliothèque (étoiles, drapeaux, couleurs), panneau limité à Lightroom au premier plan (M3, profils), pas de température pour les JPEG.

```bash
swift run speed-toolbox
```

## Jalon M3 : types d'appui, profils, carte des touches, menus rapides

- `Engine` (dans `ToolboxCore`) : profil actif, appui simple / double / long, combinaisons (touche tenue + autre touche), touche tenue + molette, rôles de la molette (SHTL réglage, JOG navigation, SCRL défilement, LED assorties), Menu rapide, Carte des touches.
- Profils par app : « Lightroom Classic » quand Lightroom est au premier plan, « Global » sinon ; TRANS DUR passe au profil suivant pour la même app ; notification au changement.
- Configuration : `~/Library/Application Support/SpeedToolbox/config.json`, écrite au premier lancement, rechargée depuis le menu de l'icône. Actions en texte : `lr:rating 3`, `key:⇧⌘C | Copier les réglages`, `menu:lightroom`, `wheelhold:navigate`… (liste dans `Sources/ToolboxCore/Action.swift`).
- Raccourcis clavier traduits dans la disposition active (AZERTY compris) ; raccourcis et défilement demandent l'autorisation « Accessibilité » de macOS.
- Plugin : commande `do` (notes, marquage, libellés, photo suivante/précédente, module, réglages auto, outils, tout réinitialiser).
- Quand DaVinci Resolve est ouvert, l'app lui laisse l'appareil.
- Vérifié le 2026-12-06 dans Lightroom. Branché en USB, l'USB passe avant le Bluetooth.

## Commandes

```bash
swift test
```

```bash
swift run se-probe
```

`swift run se-probe --seconds 30` s'arrête seul. À la sortie (Ctrl-C), la sonde liste les touches jamais pressées et les codes inconnus : c'est la carte réelle des touches.

DaVinci Resolve doit être fermé : un seul logiciel peut tenir l'appareil.

## Observations sur l'appareil

- 2026-12-06, USB : authentification acceptée, délai annoncé de 600 s.
- Les 43 touches répondent avec les codes attendus, aucun code inconnu. Jusqu'à 6 touches tenues ensemble sont signalées (combinaisons possibles).
- Batterie : un rapport spontané (7 %, en charge) arrive aussi en USB, sans qu'on le demande.
- Molette en mode relatif : les valeurs vont par multiples de 360 au ralenti, un rapport toutes les ~20 ms, et jusqu'à ~170 000 par rapport quand on la lance ; la molette a de l'inertie et décroît seule. Il faudra une échelle et une zone morte.
- Test guidé (`--wheel-test`) du 2026-12-06 :
  - au repos 10 s : un seul pas de -360 ; en tapant sur les touches sans toucher la molette : aucun rapport. **Pas de dérive** : les -360 du premier test venaient de la main qui frôlait la molette ;
  - un tour lent à droite : somme +1 474 806 en 315 rapports ; un tour à gauche : -1 466 547. **Un tour ≈ 1,47 million d'unités ≈ 4 096 pas de 360** ;
  - en tournant lentement dans un sens, des pas isolés dans l'autre sens (-360 ×66 sur un tour à droite) : il faudra une hystérésis (ne changer de sens qu'après 2 pas ou plus) ;
  - le lancer (inertie) n'a pas été refait : le premier test l'avait capté, la molette ralentit seule en ~0,8 s.
- Juste après le passage en mode relatif, le premier rapport est une valeur résiduelle (26 646, puis -720) : à ignorer.
- Appui sur la molette (2026-12-06, sonde en mode relatif puis absolu, 3 appuis chacun) : **aucun rapport de touche ni rapport inconnu**. Seuls de petits décalages de position (16 à 160 sur ~4096 par demi-tour) apparaissent en mode absolu, vraisemblablement l'appui qui fait bouger la molette. Le clic n'est donc pas exploitable ; les rôles « valider » et « réinitialiser » restent sur des touches. `se-probe --jog-mode 0|1|2|3` permet de refaire l'essai.

## App installable

`scripts/make-app.sh` fabrique `build/SpeedToolbox.app` (icône dans la barre de menus, pas d'icône dans le Dock) ;
`scripts/make-app.sh --install` la copie aussi dans `~/Applications`. Une fois lancée, le menu propose
« Lancer à l'ouverture de session ».

Signature : sans identité de signature, la signature est « ad hoc » et macOS redemande l'autorisation
Accessibilité après chaque nouvelle compilation. Pour la garder, créer une fois un certificat de signature
de code nommé « Speed Toolbox Local » (Trousseau d'accès › Assistant de certification › Créer un certificat,
type « Signature de code ») : le script l'utilise automatiquement.
