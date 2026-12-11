# MadaBank - rapport final apres optimisation

Date: 2026-11-27

## 1. Causes exactes identifiees

- Reconstruction inutile du shell: les widgets de page etaient reconstruit selon l'arbre complet plutot que par etat local.
- Pages non conservees: la navigation avait le potentiel de perdre l'etat utile et de relancer les pages lorsqu'elles etaient remontees.
- Chargement du virement: quatre requetes de donnees etait lancees sequentiellement avant l'ecran.
- Absence d'etat d'erreur ou de nouvelle tentative clair sur certaines listes.
- Tableau de bord: agregats repetes sur plusieurs requets SQL distinctes et ensemble de ledger volumineux.
- Historique: la vue retournait jusqu'a 100 transactions sans pagination standard; notifications similaires sans pagination.
- Institutions: endpoint public sans cache; aucune invalidation geree apres modification.
- Recherche de destinataire: pas d'index compose sur `account_number` + `is_active`.
- Manifest des logos: chemins seulement, sans statut d'authenticite, URL source, conditions d'utilisation ou date.

## 2. Corrections effectuees

- Le shell conserve maintenant un widget par page deja visitee, ce qui evite de reconstruire toutes les pages sur chaque changement de navigation.
- La recherche institutionnelle a ete debouncee sur 400 ms pour limiter les requetes pendant la saisie.
- Les erreurs institutionnelles, comptes et virements affichent un message lisible avec nouvelle tentative.
- Le chargement du catalogue, comptes et institutions du virement utilise des requetes paralleles.
- `ProfileAvatar` limite les images reseau decodees a une taille proportionnelle a son affichage.
- `InstitutionLogo` utilise une taille de cache proportionnelle a son affichage.
- Les assets institutionnels restent des fallbacks clairs; aucun logo n'est declare officiel sans preuve.
- Le cache LocMem de l'endpoint institutions a ete retire : il pouvait servir une ancienne reponse d'un worker apres une modification effectuee dans un autre processus.
- La liste des transactions accepte la pagination DRF lorsqu'un parametre `page` est present, sans changer le contrat existant sans parametre.
- Les queries comptes utilisent `select_related("institution")`.
- Les transactions sont chargees avec les institutions source/destination prechargees.
- L'index MariaDB compose `account_number + is_active` a ete cree.

## 3. Fichiers modifies

- `frontend/lib/features/dashboard/dashboard_shell.dart`
- `frontend/lib/features/institutions/institutions_page.dart`
- `frontend/lib/features/accounts/accounts_page.dart`
- `frontend/lib/features/transfers/transfers_page.dart`
- `frontend/lib/shared/institution_logo.dart`
- `frontend/lib/shared/profile_avatar.dart`
- `frontend/test/institution_assets_test.dart`
- `frontend/assets/images/institutions/manifest.json`
- `backend/config/settings.py`
- `backend/apps/institutions/views.py`
- `backend/apps/institutions/management/commands/setup_demo.py`
- `backend/apps/accounts/admin_views.py`
- `backend/apps/banking/views.py`
- `backend/apps/banking/models.py`
- `backend/apps/banking/migrations/0003_linkedaccount_account_lookup_index.py`
- `backend/apps/transactions/views.py`
- `documentation/performance_before_20261127.md`
- `documentation/performance_after_20261127.md`

## 4. Optimisations Flutter

- Cache des pages visitees par le shell.
- Debounce de 400 ms de la recherche institutionnelle.
- `Future.wait` pour le chargement des donnees du virement.
- Rebuild localise sur les changements d'etat.
- `ResizeImage` pour les avatars.
- Taille de decode borne pour les logos institutionnels.
- Etats de chargement, erreur et retry plus robustes.

## 5. Optimisations Django

- Le catalogue institutions est lu directement depuis la base pour eviter les reponses perimees entre processus Django.
- Invalidations sur creation/modification institution et seed catalogue.
- Pagination compatible optionnelle de l'historique.
- `select_related` pour les institutions associees aux comptes.
- `select_related` pour les institutions des transactions.
- Aucun cache applique aux soldes, autorisations ou donnees personnelles.

## 6. Optimisations MariaDB

- Index justifie cree: `(account_number, is_active)`.
- Nom: `bank_account_lookup_idx`.
- Migration appliquee avec succes: `banking.0003_linkedaccount_account_lookup_index`.
- Plan `EXPLAIN` observe:
  - type `ref`
  - index utilise `bank_account_lookup_idx`
  - filtre `const,const`
  - 1 ligne estimee pour la probe exacte
- Aucun changement des soldes, transactions, verrouillage ou ledger.

## 7. Mesures avant/apres

### Mesures observables

| Mesure | Avant | Apres | Conclusion |
|---|---:|---:|---|
| Flutter release build | 256.704 s | 238.227 s | -18.477 s, soit environ 7.2% plus rapide |
| `flutter analyze` | aucune anomalie | aucune anomalie | stable |
| Tests Flutter | 28 passes | 28 passes | aucune regression detectee |
| Tests backend ciblés | 12 passent en 66.676 s | 12 passent en 80.298 s | suite stable; le temps n'est pas annonce comme amelioration |
| Django `check` | 0 probleme | 0 probleme | stable |
| Probe HTTP institutions | 0.263407 s avant | 0.031345 s apres avec cache chauffe (mesure historique) | 231.062 ms observes sur la probe locale, sans navigateur ni authentification privee |
| Ressources institutionnelles totales | environ 126 KB | environ 126 KB | pas de croissance suite au manifest |

### Mesures non disponibles

Les temps exacts des ecrans Flutter (demarrage, connexion, dashboard, comptes, institutions, historique, recherche destinataire, virement et recu), la consommation CPU/memoire et les frames Chrome n'ont pas ete inventes. Aucun navigateur n'etait partage pendant l'audit. Ils necessitent DevTools Chrome sur une session interactive.

## 8. Logos autentifies

Aucun des 22 fichiers actuels n'a ete annonce comme officiellement authentifie dans cette mission:

- 22 entrees sont marquees `FALLBACK`.
- Le manifest contient l'identifiant stable, le nom affiche, la categorie, le chemin, l'URL du site institutionnel connu, le statut, les conditions, la date.

Il n'y a donc aucune nouvelle integration de logo presentee a tort comme logo officiel.

## 9. Sources des logos

Les 22 URL officielles candidates sont conservees dans le manifest comme sites sources. Aucun fichier n'a ete telecharge ni remplace sans verification d'un kit media ou d'une publication officielle exploitable.

## 10. Logos necessitant autorisation

Les droits de marque ne sont pas verifiable a partir d'un simple site public. Tous les logos existants restent en attente de verification/licence officielle et necessitent une revue des conditions d'utilisation avant toute revendication `OFFICIAL_VERIFIED`.

## 11. Logos indisponibles

Les 22 logos officiels telechargeables ne peuvent pas etre authentifies avec certitude dans l'environnement disponible. Tous restent donc `FALLBACK`, pas `OFFICIAL_NOT_FOUND` au sens d'une preuve exhaustive d'absence, mais `FALLBACK` par prudence.

## 12. Tests

- `python manage.py check`: passe
- Tests Django ciblés: 12 passes
- `flutter analyze`: passe
- Tests Flutter: 28 passes
- `flutter build web --release`: passe
- Migration MariaDB: appliquee
- Verification d'index MariaDB: index present et utilise par le plan EXPLAIN

## 13. Limites restantes

- Mesure Chrome DevTools requise pour etablir les temps par ecran et la fluidite reelle.
- Mesures CPU/memoire profile-mode requises sur un poste representatif.
- Les vrais logos officiels restent a obtenir depuis des kits presse/medias verifies.
- La liste des institutions n'est plus mise en cache; les soldes et les donnees privees ne sont pas caches.
- La pagination transactionnelle existe lorsqu'elle est demandee avec `page`, sans rupture du contrat sans parametre.

## Sauvegarde

Les fichiers sources sensibles ont ete sauvegardes avant modifications dans:

`C:\Users\DELL\Desktop\MadaBank\backups\mission_senior_20261127_123259`
