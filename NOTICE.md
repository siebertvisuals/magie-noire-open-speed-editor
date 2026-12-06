# Sources et attributions

Tout le code de ce dépôt est écrit de zéro. Aucun fichier, fonction ou extrait n'est copié d'un autre projet.

## Protocole du Speed Editor

Les faits d'interopérabilité suivants viennent de la description publiée par **Sylvain Munaut**, projet [smunaut/blackmagic-misc](https://github.com/smunaut/blackmagic-misc), fichier `bmd.py` (Copyright (C) 2021 Sylvain Munaut, Apache-2.0) :

- identifiants USB, codes des touches, bits des LED, modes de la molette, format des rapports d'entrée et de sortie ;
- les étapes de l'authentification et la fonction de réponse, avec ses deux tables de 8 constantes et son masque.

Ils sont réimplémentés en Swift dans `Sources/SpeedEditorKit/Auth.swift` et `Protocol.swift`.

## Vecteurs de test de l'authentification

Les 8 paires défi → réponse de `Tests/SpeedEditorKitTests/AuthTests.swift` viennent du projet **FreeWheel** ([brinkercode/freewheel](https://github.com/brinkercode/freewheel), v1.1.4, `crates/freewheel-core/src/auth_vectors.txt`, licence MIT, Copyright (c) 2026 brinkercode). Ce sont des données de contrôle ; aucun code de FreeWheel n'est utilisé.

## Comportements de type TourBox

Les comportements imités (menus, panneau flottant, carte des touches) sont décrits d'après la documentation publique de TourBox ; voir `TOURBOX-ANALYSE.md`. Aucun code, visuel ni nom de TourBox n'est repris.
