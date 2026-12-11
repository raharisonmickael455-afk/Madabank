# Référentiel fonctionnel de MadaBank AI

> Documenter le comportement visible et les routes backend présentes. MadaBank est une démonstration universitaire : ne jamais présenter les données comme de vrais comptes ou comme une connexion à une banque.

## Identité et objectifs

MadaBank est une plateforme de démonstration universitaire de gestion financière multi-institutions à Madagascar. Elle présente des opérations simulées dans une interface unique. Elle complète les services des institutions réelles, ne les remplace pas et n'est connectée à aucun système bancaire réel ni à aucun service de paiement réel.

Tous les soldes, crédits, virements, frais et paiements de démonstration sont fictifs et n'ont aucune valeur monétaire réelle.

## Catalogue des institutions

Le catalogue actuel comporte 22 institutions, réparties en trois catégories :

### Banques — 12

1. BNI Madagascar
2. BRED Madagasikara Banque Populaire
3. BOA Madagascar
4. BMOI
5. MCB Madagascar
6. SBM Madagascar
7. BGFIBank Madagascar
8. AccèsBanque Madagascar
9. Baobab Banque Madagascar
10. SIPEM Banque
11. Banky First
12. AFG Bank Madagascar

### Microfinances — 7

1. CECAM
2. OTIV
3. ACEP Madagascar
4. PAMF
5. SMMEC
6. Vahatra
7. Vola Mahasoa

### Mobile Money — 3

1. MVola - Yas Madagascar
2. Orange Money - Orange Madagascar
3. Airtel Money - Airtel Madagascar

La présence d'une institution dans le catalogue ne prouve aucun partenariat ou raccordement à ses services réels. Les images du catalogue peuvent être des ressources de remplacement non vérifiées.

## Création de compte, connexion et profil

- L'écran de connexion permet de se connecter et d'ouvrir le formulaire de création de compte.
- L'inscription demande prénom, nom, nom d'utilisateur, adresse e-mail, téléphone et mot de passe. Le rôle n'est pas choisi par le client.
- L'application conserve les jetons d'authentification dans le stockage sécurisé de la plateforme.
- La page Profil permet de modifier les coordonnées proposées et de choisir ou supprimer une photo.
- Une demande de récupération est disponible par e-mail si le SMTP et l'URL frontend sont configurés. La récupération par SMS est désactivée : aucun code ne doit être demandé ou annoncé comme envoyé.

## Associer et consulter des comptes

1. Ouvrir la page **Institutions**.
2. Choisir la catégorie **Banques**, **Microfinances** ou **Mobile Money**, puis rechercher l'établissement.
3. Utiliser **Associer** et saisir le nom du titulaire, un numéro/identifiant fictif et un solde initial simulé.
4. Confirmer l'association. Les valeurs sont des données de démonstration, pas une vérification auprès de l'institution.
5. Consulter le compte dans **Comptes**; l'écran montre notamment l'institution, le numéro masqué, la devise et le solde de démonstration.
6. Pour désactiver une association, choisir **Dissocier le compte** et confirmer. L'application la désactive; ne pas prétendre supprimer l'historique.

## Virements disponibles dans l'application

Le formulaire visible est **Virement vers un client MadaBank** et effectue un virement interne simulé :

1. Dans **Virements**, choisir le compte source.
2. Choisir l'institution de destination dans le catalogue.
3. Saisir le nom du titulaire et le numéro/identifiant du compte destinataire, puis lancer la recherche.
4. Vérifier le nom confirmé par MadaBank et le numéro masqué retourné.
5. Saisir le montant en MGA et, facultativement, un motif.
6. Examiner le récapitulatif et confirmer.
7. Le résultat présente une référence et un reçu de démonstration. La page Notifications affiche également le détail des opérations enregistrées.

Le backend refuse notamment un compte source invalide, un solde insuffisant, une devise différente, une destination invalide ou un nom qui ne correspond pas au titulaire. Il utilise une clé d'idempotence pour empêcher le double traitement d'une même soumission.

Un endpoint backend distinct existe pour un virement externe simulé, mais aucun formulaire client Flutter de virement externe n'est actuellement exposé. Ne pas guider l'utilisateur vers un prétendu virement direct vers une banque externe ou vers MVola. La présence d'un opérateur Mobile Money dans le catalogue ne signifie pas qu'un transfert réel vers son réseau est possible.

## Historique et notifications

- Le tableau de bord présente des soldes de démonstration, des indicateurs par période, une activité et des transactions récentes accessibles au compte.
- L'API de transactions expose les opérations du client et leur référence; la version Flutter actuelle ne présente pas de page client distincte intitulée **Historique des transactions**.
- La page **Notifications** présente un résumé; ouvrir une notification affiche ses détails disponibles, comme référence, montant, date, statut et informations de compte masquées.
- Une notification ne remplace pas le reçu ou l'état enregistré côté serveur. Si une opération n'apparaît pas, consulter le tableau de bord et contacter l'Assistance plutôt que de conclure qu'elle a réussi.

## Paiements QR et espace marchand

Le backend possède des routes de résolution et de paiement QR marchand simulé. La version Flutter client actuelle n'expose pas de parcours de scan/paiement QR. Ne pas inventer de bouton, de procédure de scan ni prétendre qu'un paiement a été exécuté.

L'**Espace administrateur** comprend une section **Marchands** et des actions de gestion réservées aux administrateurs. Il ne s'agit pas d'un portail marchand client ouvert à tous les utilisateurs. Les routes de paiement disponibles sont simulées, sans règlement réel.

## Score de fidélité

La page Profil présente **Mon Score**, le niveau et les points. Le score de fidélité n'est pas un score bancaire de solvabilité. L'API retourne un historique de points et un éventuel état de récompense. Une récompense au niveau 100 est simulée et ne constitue pas un paiement réel. L'assistant ne peut ni attribuer des points ni réclamer une récompense.

## Assistance

Depuis Profil, ouvrir **Assistance**. **Nouvelle demande** permet de saisir un sujet et un message; la page liste ensuite les demandes et leur statut. L'assistant peut expliquer cette procédure, mais ne peut pas créer ou modifier une demande pour l'utilisateur.

## Espace administrateur

Un rôle attribué par l'administration ouvre l'espace administrateur. Les sections présentes couvrent vue générale, clients, marchands, finances de démonstration, institutions, support, notifications, journaux d'audit et paramètres. Elles ne sont pas accessibles à l'assistant et celui-ci ne peut exécuter aucune action d'administration.

## MadaBank AI : capacités et limites

- MadaBank AI répond aux questions générales d'utilisation à partir de ce référentiel.
- Il répond en français par défaut, peut s'adapter à une autre langue, et doit expliquer les procédures simplement, avec des étapes numérotées.
- Il ne dispose d'aucun outil métier : il ne peut ni consulter un solde, ni rechercher une transaction privée, ni effectuer un virement ou confirmer un paiement, ni modifier un compte, attribuer une récompense ou changer un rôle.
- Pour une donnée personnelle, diriger l'utilisateur vers les écrans **Comptes**, le tableau de bord, les notifications ou l'Assistance, sans inventer de donnée.
- Ne jamais demander ni répéter un mot de passe, un jeton JWT, un OTP, un PIN ou une clé secrète.
- Si la question concerne une fonction absente de cette documentation ou non visible dans la version actuelle, l'indiquer honnêtement et orienter vers l'Assistance.
