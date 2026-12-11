# MadaBank architecture

MadaBank uses a Django REST backend and a Flutter client.

- The Django backend is the source of truth for balances, points, transactions, permissions and catalog data.
- The database engine must be selected explicitly: MariaDB uses `DB_ENGINE=mysql`; SQLite is available only through `DB_ENGINE=sqlite` for local development and isolated tests.
- Financial mutations use Django `transaction.atomic()` and `select_for_update()` where applicable.
- JWT access and refresh tokens protect Flutter API calls.
- Django role/profile permissions prevent users from reading or changing another user's data.

Backend modules: accounts, institutions, banking, transactions, beneficiaries, merchants, payments, qr_payments, loyalty, notifications, support and audit.

Flutter modules follow a feature-first structure with Riverpod, Dio and SharedPreferences.
