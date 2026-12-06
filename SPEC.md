# Speed Toolbox — spec v0 (brouillon)

Contrôler **Lightroom Classic** avec un Blackmagic **DaVinci Speed Editor**, façon TourBox : un overlay plein écran qui s'affiche sur une touche, et une molette qui règle la valeur choisie.

Statut : brouillon du 2026-12-06. **Les sections 5, 6 et 11 sont remplacées par `TOURBOX-ANALYSE.md`** (plugin Lightroom maison au lieu de MIDI2LR, comportements calqués sur TourBox, tout écrit de zéro). Les choix marqués **[reco]** sont des recommandations à valider, les **[?]** sont des questions ouvertes (section 10).

---

## 1. Objectifs

1. Éditer des photos dans Lightroom Classic sans toucher souris/clavier pour les gestes répétitifs : curseurs Develop, notation, tri, navigation, undo.
2. Un **overlay** discret, utilisable en plein écran, qui montre l'outil actif et sa valeur.
3. Tout est **remappable** (fichier JSON lisible, plus tard une UI).
4. 100 % local : aucun compte, aucune télémétrie, aucun appel réseau.

Hors périmètre v1 : Windows/Linux, autres logiciels que Lightroom Classic (prévu dans l'architecture, pas dans le calendrier), Lightroom CC (le cloud), Bluetooth.

## 2. Matériel : ce que le Speed Editor offre

- ~40 touches (dont plusieurs avec LED), **une seule molette** (jog) avec 3 modes matériels (jog, shuttle, scroll), pas de potentiomètres ni d'encodeurs supplémentaires.
- Conséquence : on ne peut pas régler plusieurs curseurs en parallèle comme avec une TourBox. Le modèle est **« je choisis un paramètre, la molette le règle »**.
- Le protocole HID exige une **authentification** (challenge/réponse) et un renouvellement périodique. Références : `smunaut/blackmagic-misc` (`bmd.py`) et `crates/freewheel-core/src/auth.rs` de FreeWheel (avec vecteurs de test dans `auth_vectors.txt`).
- Un seul logiciel peut tenir l'appareil à la fois : **incompatible avec DaVinci Resolve ouvert** (à détecter et se mettre en retrait, comme FreeWheel).

## 3. Architecture

```
Speed Editor ──HID──> [Couche HID + auth] ──événements──> [Moteur : modes, profils, état]
                                                              │            │
                                              ┌───────────────┘            └───────────────┐
                                              v                                            v
                                     [Sorties Lightroom]                           [Overlay (UI)]
                                      • MIDI virtuel → MIDI2LR                      • panneau/radial
                                      • raccourcis clavier (CGEvent)                • HUD de valeur
                                              │
                                              v
                                       Lightroom Classic
                                              ^
                       LED du Speed Editor <──┘ (retour d'état, côté moteur)
```

Principes :
- **Sorties abstraites** (`Output` : `setParam`, `nudgeParam`, `sendShortcut`). v1 = MIDI2LR + raccourcis. Un plugin Lua maison pourra remplacer MIDI2LR plus tard sans toucher au moteur.
- **Moteur pur et testable** : entrées = événements de touches/molette ; sorties = commandes + mises à jour d'overlay/LED. Pas d'UI ni de HID dedans, donc testable avec un faux appareil (idée reprise de `simulator.rs` de FreeWheel et de `dummy_speed_editor.py` de bmse-midi).

## 4. Pile technique **[reco]**

**Swift natif, app de barre de menus** (SwiftUI + AppKit), macOS 14+.

Pourquoi : cible macOS uniquement ; l'overlay demande des `NSPanel` non activants au-dessus des apps plein écran, ce qui est plus direct en natif ; CoreMIDI (port virtuel), CGEvent et IOKit HID sont des API Apple. Alternative : Rust/Tauri (comme FreeWheel), plus portable mais l'overlay et CoreMIDI demandent du pont natif. À reconsidérer seulement si le portage Windows devient un objectif.

HID : IOKit HID Manager directement (ou `hidapi`). Auth : port Swift de `bmd.py`, validé contre les vecteurs de test de FreeWheel.

## 5. Contrôle de Lightroom Classic

| Voie | Pour | Contre | Usage |
|---|---|---|---|
| **MIDI vers MIDI2LR** (port CoreMIDI virtuel créé par notre app) **[reco v1]** | Réglage direct des curseurs Develop (exposition, contraste, HSL, etc.), valeurs absolues ou relatives, pas de Lua à écrire | Dépendance à un plugin tiers (GPL) à installer par l'utilisateur ; latence à mesurer sur la molette | Curseurs, outils, modules |
| **Raccourcis clavier** (CGEvent) | Aucun prérequis | Pas de valeur continue, dépend des raccourcis Lightroom | Notation, drapeaux, navigation, undo, copier/coller de réglages |
| **Plugin Lua maison** (LrDevelopController, socket local) | Contrôle total, pas de dépendance | Plus de travail, SDK Lightroom à apprendre | Plus tard, si MIDI2LR limite |

Le profil MIDI2LR (`.xml`) sera **généré** par notre app à partir de notre table de paramètres, pour éviter le mapping manuel (bmse-midi a un `generate_profiles.py` qui fait déjà cela : à lire comme référence).

## 6. Modèle d'interaction

### 6.1 Concepts
- **Paramètre actif** : celui que la molette règle (ex. Exposition).
- **Groupe/page** : ensemble de paramètres (Lumière, Couleur, Détail, Recadrage…), façon page TourBox.
- **Overlay** : affichage du groupe courant et du paramètre actif.

### 6.2 Gestes **[reco]**
- **Maintenir une touche « outil »** : l'overlay s'affiche, la molette parcourt les paramètres du groupe ; **relâcher** valide le paramètre actif.
- **Molette seule (sans touche maintenue)** : règle le paramètre actif ; le HUD de valeur apparaît 1 s puis s'efface.
- **Touche Shift (modificateur)** : réglage fin ; une autre touche : pas large.
- **Double-clic molette / touche dédiée** : remise à zéro du paramètre (équivalent du double-clic sur le curseur).
- **Touches directes** : notation 1-5, drapeaux, image précédente/suivante, annuler, avant/après, copier/coller les réglages, auto, etc.

### 6.3 Mapping initial des touches **[à affiner au premier test matériel]**
Le Speed Editor a des groupes de touches par fonction (source, trim, edit, timeline…) dont les noms ne correspondent pas à la photo. On les réassigne par **position**, pas par nom. Le premier livrable (M0) inclut une carte des touches avec leurs identifiants réels.

### 6.4 Retour LED
Touche du groupe actif allumée ; LED du mode molette ; indication du mode précis/normal.

## 7. Overlay

- Fenêtre `NSPanel` non activante (ne prend pas le focus de Lightroom), niveau au-dessus du plein écran (`canJoinAllSpaces`, `fullScreenAuxiliary`), transparente aux clics.
- **Deux éléments** : le panneau de groupe (liste/grille de paramètres, le courant en surbrillance) et le HUD de valeur (nom, valeur, mini-barre).
- Position configurable (bord d'écran, près du curseur, ou fixe), multi-écran : écran de la fenêtre Lightroom.
- Thème sombre neutre (ne doit pas fausser la perception des couleurs pendant la retouche : fond gris neutre, pas de couleurs vives).
- Désactivable (mode « sans overlay » : LED uniquement).

## 8. Configuration

- Un fichier JSON versionné dans `~/Library/Application Support/SpeedToolbox/` (schéma publié, validation stricte comme FreeWheel).
- Contenu : profils, groupes, paramètres (nom, identifiant MIDI2LR, plage, pas normal/fin, courbe), touches → actions, options d'overlay.
- Profil **par application au premier plan** (NSWorkspace) : Lightroom actif = profil photo ; autre appli = rien (ou raccourcis génériques).
- UI de configuration : **pas en v1** (édition JSON + rechargement à chaud) ; UI visuelle en M4.

## 9. Permissions, sécurité, distribution

- macOS : **Input Monitoring** (HID), **Accessibilité** (raccourcis CGEvent). Pas d'accès réseau, pas de mise à jour automatique en v1.
- Distribution v1 : compilation locale / usage personnel, non notarisé. Notarisation seulement si partage.
- Aucun secret, aucun compte. Journaux locaux sans valeurs privées.

## 10. Questions ouvertes **[?]**

1. **Swift natif ou Rust/Tauri ?** (reco Swift ; dites-moi si le portage Windows compte.)
2. **MIDI2LR est-il déjà installé** sur votre Lightroom ? Sinon, on l'installe au début de M1.
3. **Quels réglages utilisez-vous le plus** dans Develop ? Cela décide des groupes et du mapping initial (top 10-15 paramètres, plus vos gestes de tri).
4. **Overlay : radial ou panneau ?** Une roue façon TourBox est jolie mais la molette unique favorise un panneau/liste. Je propose le panneau en M2 et on essaie le radial après.
5. **Bluetooth ou USB-C ?** v1 en USB ; Bluetooth ajoute de la complexité (reconnexion, authentification).
6. Prévoyez-vous de **partager l'app** un jour ? (conditionne notarisation, licence, nom, et attention aux marques : « DaVinci » et « Blackmagic » ne doivent pas figurer dans le nom du produit.)

## 11. Jalons

| # | Contenu | Critère de réussite |
|---|---|---|
| **M0** | HID + auth + carte des touches, LED, molette, faux appareil pour tests | Toutes les touches et la molette lisibles dans un journal ; LED pilotables ; tests sans matériel |
| **M1** | Sortie MIDI virtuelle + profil MIDI2LR généré | Molette règle l'Exposition dans Lightroom ; 5-10 paramètres + touches directes |
| **M2** | Overlay (panneau + HUD), gestes maintenir/relâcher, shift fin, reset | Utilisable en plein écran sur Lightroom sans voler le focus |
| **M3** | Config JSON complète, profils par appli, rechargement à chaud, retour LED | Remapper une touche sans recompiler |
| **M4** | UI de config, options d'overlay, polish, éventuel overlay radial | À décider après usage réel |

## 12. Risques

- **Auth HID** : le renouvellement périodique peut couper l'appareil si mal géré → tests longs durée (> 30 min) en M0.
- **Latence molette via MIDI2LR** : à mesurer en M1 ; plan B = plugin Lua + socket.
- **Overlay et plein écran macOS** : comportement des Spaces à vérifier tôt (prototype d'overlay dès M0/M1).
- **Résolution de la molette** : une seule molette pour tous les réglages ; il faudra des courbes d'accélération par paramètre.
- **Dépendance à un protocole non officiel** : Blackmagic peut le changer (peu probable, mais possible).
