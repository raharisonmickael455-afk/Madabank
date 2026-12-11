# Database

The backend requires an explicit `DB_ENGINE`. Set `DB_ENGINE=mysql` and the
MariaDB connection variables in `.env` for the demonstration database. SQLite
is available only when explicitly selected with `DB_ENGINE=sqlite` for local
development or isolated tests. An absent or unsupported engine, or incomplete
MariaDB settings, raises a configuration error instead of falling back to
SQLite.

Main entities:

- `auth_user` and `Profile`
- `Institution`
- `LinkedAccount` and `DemoWallet`
- `Transaction`, `LedgerEntry`, and `IdempotencyRecord`
- `Beneficiary`
- `Merchant`
- `LoyaltyProfile`, `LoyaltyRule`, `PointHistory`, `LoyaltyReward`
- `Notification`
- `SupportRequest` and `SupportMessage`
- `AuditLog`

Run migrations:

```powershell
cd backend
python manage.py migrate
python manage.py setup_demo
```

`LedgerEntry` records the source, destination, amount, and currency for each
posted transaction. Application-level model operations reject edits and
deletions to ledger entries. Transfers, QR payments, demo credits, and initial
linked-account balances use ledger entries. `IdempotencyRecord` stores a
user-scoped request key for supported transfer and QR payment endpoints, so a
retry with the same key returns the existing transaction instead of posting it
again.

The demo wallet is separate from linked bank accounts. Its initial 500,000 MGA
credit is fictitious, is recorded as a demo-credit transaction and ledger entry,
and is issued once on valid client registration. Administrators do not receive
a demo wallet or bonus. All balances and payments in this project are simulated.

`reset_demo_data` deletes only the explicitly selected, non-technical user
accounts and their dependent personal/financial rows. It first writes a
`dumpdata` fixture backup, prints table counts, then requires an exact database
confirmation. Institutions, configuration, migration records, and technical
superusers are not deleted. The command does not execute migrations or remove
tables.

The profile role is either `client` or `admin`. A unique nullable
`business_admin_key` enforces at most one business admin at the database layer;
public registration and profile updates cannot assign that role. Business
administrator provisioning is handled by `create_business_admin`, while a
Django superuser remains a separate technical maintenance account.

Do not run `makemigrations` as part of routine startup. Apply reviewed project
migrations with `migrate` only after confirming which database the environment
selects. In particular, do not apply pending migrations to a MariaDB database
without an explicit backup and approval.

## One-time BFV-to-BRED catalogue correction

The current demonstration database has institution ID 2 under the legacy BFV
name and one linked account referencing it. The targeted
`migrate_bfv_to_bred` command updates that row in place, leaves its ID and all
foreign-key relations unchanged, refuses a non-MariaDB or non-`madabank`
database, and requires a non-empty backup file. It also refuses an inactive
row or an existing BRED name/short-name collision. `Institution` has no `code`
field or uniqueness constraint on `name`/`short_name`.

Do not run the migration until the database identity, ID 2, collision checks,
and backup have been reviewed. The following PowerShell sequence first creates
a full Django data fixture outside the workspace and only then runs the
targeted transaction:

```powershell
Set-Location C:\Users\DELL\Desktop\MadaBank\backend
$backupDirectory = Join-Path $env:USERPROFILE 'Documents'
New-Item -ItemType Directory -Force -Path $backupDirectory | Out-Null
$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$backup = Join-Path $backupDirectory "madabank_pre_bred_$timestamp.json"
.\.venv\Scripts\python.exe manage.py dumpdata --database default --all --natural-foreign --natural-primary --output $backup
if ($LASTEXITCODE -ne 0) { throw 'Database data export failed; migration not run.' }
if (-not (Test-Path $backup) -or (Get-Item $backup).Length -le 0) {
    throw 'Database data export is missing or empty; migration not run.'
}
.\.venv\Scripts\python.exe manage.py migrate_bfv_to_bred --institution-id 2 --backup-file $backup
```

The fixture backs up application data, not MariaDB schema or server settings.
For schema-level disaster recovery, take the organization's standard MariaDB
backup before running the targeted command. The command itself is intentionally
not run automatically.
