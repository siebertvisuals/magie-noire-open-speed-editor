# TourBox → Speed Editor : analyse du comportement et adaptation

Statut : 2026-12-06. Ce document **remplace les sections 5 et 6 de `SPEC.md`** (contrôle de Lightroom et modèle d'interaction) ; le reste de la spec tient.

## 0. Règle « salle blanche »

On imite des **comportements**, jamais du code, des visuels ou des noms.

- **Sources autorisées** : la documentation publique de TourBox (manuel, tutoriels, pages produit), des tests, des avis. Pas de décompilation de TourBox Console, pas de capture de son trafic, pas de reprise de ses icônes, gabarits, textes ou noms de fonctions (« TourMenu », « Dynamic Panel », « HoverAdjust » restent les leurs : on a nos propres noms ci-dessous).
- **Pas de code tiers** non plus : ni FreeWheel (pourtant MIT), ni MIDI2LR (GPL), ni bmse-midi. On les a lus pour comprendre ; on réécrit tout.
- **Protocole du Speed Editor** : l'algorithme d'authentification est une donnée d'interopérabilité ; on l'implémente nous-mêmes à partir de sa description, et on le valide contre des vecteurs de test que **nous** capturons sur l'appareil (ceux de FreeWheel peuvent servir de contrôle, avec mention de la source).
- Je ne suis pas juriste : si l'app doit un jour être distribuée ou vendue, un avis rapide sur ce point vaut le coup.

## 1. Ce que fait TourBox (d'après sa doc publique)

| Fonction | Comportement observé | Source |
|---|---|---|
| **Menu contextuel par touche** | Chaque touche peut ouvrir son propre menu (raccourcis, fonctions intégrées, macros, séparateurs). La molette *scroll* parcourt les entrées, un clic sur le *knob* (ou la souris) exécute. Une autre touche ferme. Modèle, taille du texte et position d'apparition réglables. | [TourMenu](https://www.tourboxtech.com/manual/tourmenu), [tutoriel](https://www.tourboxtech.com/en/news/how-to-use-tourmenu-in-tourbox.html) |
| **Réglage du curseur sélectionné** | Le *knob* modifie le curseur Lightroom actif ; un appui sur le *knob* le réinitialise. Avec le menu : touche → choisir un curseur à la molette → régler au knob → appui = valeur d'origine. | [4 astuces Lightroom](https://www.tourboxtech.com/en/news/how-to-use-tourbox-in-lightroom.html) |
| **Réglage au survol** | Pointer un curseur avec la souris sans cliquer, puis tourner le knob. | idem |
| **HUD** | Affichage permanent des commandes assignées (au moins au D-pad), couleur, taille, opacité réglables ; change avec le préréglage actif. Un « guide » montre la carte complète de l'appareil. | [HUD et guide](https://www.tourboxtech.com/manual/hud-guide-and-notice), [tutoriel HUD](https://www.tourboxtech.com/en/news/how-to-use-hud-in-tourbox.html) |
| **Types d'action** | Raccourci, action souris, fonction intégrée (logiciel, système, console), macro (raccourcis, souris, délais, texte, ouvrir fichier/URL), menu. | [Personnaliser les touches](https://www.tourboxtech.com/manual/how-to-customize-buttons), [actions](https://www.tourboxtech.com/en/news/how-to-create-custom-actions.html) |
| **Types d'appui** | Simple ; **double-clic** sur toute touche ; **combinaisons de deux touches** au plus ; mode « up » (la touche tenue devient un modificateur) ; mode « rep » (répétition tant que tenue). | idem, [raccourcis](https://www.tourboxtech.com/en/news/how-to-customize-shortcuts.html) |
| **Rotatifs** | Trois (knob, scroll, dial) + molette ; trois vitesses (standard, lent 1, lent 2). | [Personnaliser les touches](https://www.tourboxtech.com/manual/how-to-customize-buttons) |
| **Préréglages** | Bascule automatique selon l'app au premier plan, préréglage « Global » pour le reste, plusieurs préréglages par app cyclés par une touche, notification à l'écran au changement. | [Préréglages](https://www.tourboxtech.com/manual/how-to-switch-among-presets), [tutoriel](https://www.tourboxtech.com/en/news/how-to-switch-tourbox-presets.html) |
| **Panneau flottant (Dynamic Panel)** | Panneau de curseurs **qui apparaît sous la souris** au-dessus de la photo, pour éditer en plein écran sans les panneaux Lightroom. Composé librement (ajouter, trier, grouper). **Change avec le module** : Bibliothèque → tri, Développement → réglages, Masques → panneau dédié. Valeurs identiques à Lightroom, saisie numérique. | [Lightroom Classic](https://tourboxtech.com/photo-editing/tourbox-for-lightroom-classic/), [V2](https://www.tourboxtech.com/en/news/tourbox-dynamic-panel-v2.html) |
| **Panneaux spéciaux (V2)** | Courbe des tonalités (4 modes, ajout/déplacement de points au knob, réglage fin au dial) ; Recadrage (angle, format avec sous-menu, rotation, ratio, mode composition) ; Étalonnage (survol d'une roue, knob = teinte, scroll = saturation, appui = reset) ; Mélangeur couleur ; **Préréglages** avec aperçu en direct en les faisant défiler. | idem |
| **« Swing »** | Aller-retour du knob autour d'une valeur pour le réglage fin. | [Lightroom Classic](https://tourboxtech.com/photo-editing/tourbox-for-lightroom-classic/) |
| **Intégration Lightroom** | Exige Lightroom Classic 14.1+. En cas de souci, TourBox fait cocher « Enable external controllers » dans les préférences de Lightroom : leurs fonctions passent donc par l'interface officielle des contrôleurs externes (SDK Lightroom), pas par des raccourcis clavier. *Déduction, pas un fait documenté.* | [V2](https://www.tourboxtech.com/en/news/tourbox-dynamic-panel-v2.html), résultat de recherche TourBox |

Non trouvé dans la doc : l'appui long, le délai de masquage du HUD, la disposition exacte du menu (liste/roue), le nombre maximum d'entrées. On fixera nos propres valeurs.

## 2. La différence matérielle qui change tout

| | TourBox Elite | Speed Editor |
|---|---|---|
| Rotatifs | 3 + molette, dont le knob **cliquable** | **1 seule molette**, non cliquable, 3 modes matériels |
| Touches | ~11-14 | **~40**, plusieurs avec **LED** |
| Combinaisons | 2 touches | l'appareil signale plusieurs touches enfoncées à la fois : combinaisons possibles |
| Retour | haptique (modèles récents) | LED des touches et des modes molette |

Conséquences :
1. On n'a pas de « choisir avec le scroll, régler avec le knob » en parallèle. Il faut un **mode** : soit la molette sélectionne (touche tenue), soit elle règle.
2. On a **beaucoup plus de touches** : moins besoin de menus imbriqués. Des touches peuvent viser directement un curseur ou un groupe.
3. Le « clic du knob » (reset, valider) doit devenir une **touche dédiée** ou un double-appui.
4. Les **LED** sont un vrai plus : elles affichent l'état (groupe, mode, précis) sans regarder l'écran.

## 3. Comportements adaptés au Speed Editor

Noms à nous : **Menu rapide**, **Panneau flottant**, **Carte des touches**, **Profils**.

### 3.1 La molette : trois rôles, choisis par les touches SHTL / JOG / SCRL
- **Réglage** (LED SHTL) : règle le curseur actif dans Lightroom. Accélération selon la vitesse de rotation (remplace les trois vitesses de TourBox par une courbe continue, plus naturelle sur une molette lourde).
- **Navigation** (LED JOG) : photo précédente/suivante à chaque cran.
- **Défilement** (LED SCRL) : molette de souris (défilement générique, hors Lightroom aussi).

### 3.2 Choisir puis régler (équivalent menu + knob)
- **Maintenir une touche de groupe** (ex. TRIM IN = Lumière) : le Panneau flottant s'ouvre sur ce groupe, la molette **parcourt** les curseurs, LED allumée.
- **Relâcher** : le curseur en surbrillance devient actif, la molette repasse en réglage.
- **Appui court** sur la même touche : rouvre le dernier curseur utilisé de ce groupe sans parcourir.
- Variante sans tenir (comme le menu TourBox) : appui court = ouvre, molette = choisit, deuxième appui = valide, ESC = ferme. Réglable par touche.

### 3.3 Les gestes du knob, sans knob
| TourBox | Speed Editor |
|---|---|
| Appui knob = réinitialiser | touche **RESET** dédiée (ex. CUT) ; double-appui sur la touche de groupe = reset du curseur actif |
| Dial = réglage fin | **ROLL tenu** = pas fin (÷4) ; ou molette tournée lentement (courbe d'accélération) |
| Swing | naturel : la courbe d'accélération donne des pas minimaux à faible vitesse |
| Valeur d'origine (« restaurer à l'ouverture du menu ») | **ESC** pendant le réglage = retour à la valeur d'avant la session de réglage |

### 3.4 Types d'appui (repris de TourBox, étendus)
Simple · double · **long** (> 400 ms, réglable) · **combinaison** (touche tenue + autre touche, deux au plus en v1) · **touche + molette** (une touche tenue change ce que fait la molette, par ex. CAM 1 tenue + molette = parcourir les préréglages) · **répétition** tant que tenue (navigation).

### 3.5 Actions
Raccourci clavier · action Lightroom (via notre plugin, voir §4) · macro (suite de raccourcis, délais, texte) · ouvrir app/fichier/URL · menu rapide · changer de profil · action système (volume, luminosité).

### 3.6 Panneau flottant (équivalent Dynamic Panel)
- Apparaît **près de la souris** ou à une position fixe (réglage), ne prend pas le focus de Lightroom.
- **Suit le module Lightroom** : Bibliothèque → tri (étoiles, drapeaux, couleurs) ; Développement → groupes de curseurs ; Masques → curseurs du masque. Le plugin dit à l'app quel module est actif.
- Valeurs **lues dans Lightroom** (pas seulement nos estimations) : l'affichage reste juste quand on touche à la souris.
- Composable : groupes et curseurs définis dans la config.
- Masquage automatique après N secondes d'inactivité (défaut 2 s), réglable, ou épinglé.

### 3.7 Carte des touches (équivalent HUD + guide)
- Touche dédiée (ex. FULL VIEW) : affiche un plan du Speed Editor avec les actions du profil courant, à l'écran le temps qu'elle est tenue.
- Notification brève au changement de profil (désactivable).

### 3.8 Profils (équivalent préréglages)
- Profil par app au premier plan, profil « Global » sinon.
- Plusieurs profils par app, cyclés par une touche ; la LED SOURCE/TIMELINE ou une LED dédiée indique lequel.
- Se met en retrait quand DaVinci Resolve est ouvert.

### 3.9 Plus tard (phase 2+)
Préréglages Lightroom avec aperçu en direct · courbe des tonalités · recadrage · étalonnage · réglage au survol (difficile : Lightroom n'expose pas le curseur sous la souris ; à étudier).

## 4. Piloter Lightroom : notre propre plugin (remplace MIDI2LR)

Puisqu'on écrit tout nous-mêmes et que TourBox passe vraisemblablement par l'interface officielle :

- **Un plugin Lua Lightroom Classic** (`SpeedToolbox.lrplugin`), écrit de zéro avec le SDK Adobe :
  - `LrDevelopController` : lire/écrire/incrémenter un curseur, le réinitialiser, connaître sa plage, afficher un panneau, choisir un outil.
  - `LrApplicationView` : savoir quel module est actif (pour le Panneau flottant).
  - `LrSocket` : canal local vers l'app (127.0.0.1 uniquement).
- **L'app Swift** parle au plugin par ce socket local : `nudge exposure +1`, `reset contrast`, `get exposure` ; le plugin renvoie valeurs et changements de module.
- **Raccourcis clavier** restent pour ce que le SDK ne couvre pas.
- Avantages : plus de MIDI virtuel, pas de dépendance GPL, valeurs réelles affichées dans l'overlay.
- Risque : la latence du SDK Lightroom sur la molette. À mesurer dès le premier prototype ; si elle gêne, on regroupe les crans (envoyer « +3 » plutôt que trois « +1 »).

## 5. Ce que ça change dans les jalons

| # | Contenu |
|---|---|
| **M0** | HID + auth (écrits de zéro), carte réelle des touches, LED, molette, faux appareil pour les tests |
| **M1** | Plugin Lua + socket local : la molette règle l'Exposition, valeur relue |
| **M2** | Panneau flottant : groupes, choisir/régler, reset, précis, ESC = valeur d'origine, suivi du module |
| **M3** | Types d'appui (double, long, combinaisons, touche + molette), profils par app, Carte des touches, menus rapides |
| **M4** | Config visuelle, macros, préréglages avec aperçu, panneaux spéciaux |
