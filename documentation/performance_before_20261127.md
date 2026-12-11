# MadaBank - rapport initial avant optimisation

Date: 2026-11-27

## Environment observe

- Systeme: Windows
- Frontend: Flutter Web
- Backend: Django REST Framework
- Base active: MariaDB `madabank`
- Version MariaDB observee: 13.1.2-MariaDB
- Hote configure: 127.0.0.1
- Les mesures CLI sont executables mais ne remplacent pas les mesures Chrome DevTools.
- Aucun navigateur n'etait partage avec l'assistant au debut de l'audit. Les temps manuels par ecran restent donc a mesurer dans DevTools sur un navigateur interactif.

## Sauvegarde

Une copie des fichiers modifies potentiellement a ete creee dans:

`C:\Users\DELL\Desktop\MadaBank\backups\mission_senior_20261127_123259`

## Mesures reproducibles observees

- `manage.py check`: 0 probleme
- Backend cible: 12 tests en 66.676 secondes
- `flutter analyze`: aucune anomalie
- `flutter test`: 28 tests passes
- Ressources institutionnelles: 22 fichiers PNG, taille totale approximative de 126 KB
- Plus grand fichier institutionnel observe: environ 7.1 KB
- MariaDB active: `madabank`, moteur `mysql`, version 13.1.2-MariaDB

## Problemes structures identifies

- Le shell client construit toute la liste des pages a chaque reconstruction, meme si une seule page est affichee.
- Les pages institutions, comptes et virement peuvent etre chargees a nouveau lors des changements d'arborescence ou d'etat local.
- La page virement fait un appel comptes puis quatre appels d'institutions categoriees de facon sequentielle: banques, microfinances et mobile money sont effectivement trois appels, apres le compte.
- Les institutions du catalogue sont renvoyees sans pagination; les listes sont courtes actuellement, mais l'API ne sera pas adaptee a une croissance volumineuse.
- La recherche institutionnelle est declenchee sur validation, pas pendant chaque frappe, mais ne montre pas encore d'etat d'erreur reutilisable.
- Le tableau de bord effectue plusieurs queries repetitives sur les ledger entries et les transactions.
- Le tableau de bord calcule des totaux, plusieurs agregats, une boucle de periode et des sous-requetes sur plusieurs ensembles distincts; plusieurs de ces operations peuvent etre combinees ou bornees.
- L'historique des transactions limite a 100 en memoire cote serveur mais n'utilise pas la pagination DRF standard.
- Les notifications limitent les items en Python avec `[:100]` sans pagination.
- `DashboardView` interroge plusieurs fois le queryset de comptes pour chaque agregat ou comptage.
- Les indexes actuels couvrent les couples owner/is_active, institution/owner et owner/created_at, mais l'historique par destination/source merite une verification SQL EXPLAIN avant toute decision d'index supplementaire.
- Les assets institutionnels sont de petits PNG, mais leur caractere officiel n'est pas etabli dans le manifest actuel: celui-ci contient seulement des chemins, sans identite de verification ni URL source.
- Les fichiers actuels sont utilises comme fallbacks generes ou de remplacement; ils ne doivent pas etre annonces comme logos officiels verifies.

## Mesures non disponibles sans preuve

- Temps de demarrage Flutter Web Release
- Temps de connexion
- Temps des endpoints par ecran
- Memoire/CPU Chrome
- Fluidite frame-level Chrome DevTools

Ces mesures ne sont pas inventees; elles doivent etre prises dans Chrome DevTools apres demarrage de l'application.
