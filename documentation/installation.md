# Installation under Windows

## Backend

```powershell
cd C:\Users\DELL\Desktop\MadaBank\backend
python -m venv .venv
.venv\Scripts\Activate.ps1
python -m pip install -r requirements.txt
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
Select-String '^DB_ENGINE=' .env
python manage.py migrate
python manage.py setup_demo
python manage.py runserver 0.0.0.0:8000
```

Check `.env` before running migrations. The example targets MariaDB; configure
`DB_ENGINE=mysql`, `DB_NAME=madabank`, `DB_USER=madabank_app`,
`DB_PASSWORD`, `DB_HOST=127.0.0.1`, and `DB_PORT=3306` with valid local values.
`DB_PASSWORD` must not remain the example placeholder. SQLite is available only
when explicitly selected with `DB_ENGINE=sqlite` for local development or
isolated tests. Django raises a configuration error if `DB_ENGINE` is absent or
unsupported, or if a required MariaDB setting is empty; it does not silently
fall back to SQLite. `migrate` changes the selected database schema. Never
point a local test run at a database containing data you need to preserve.

All financial operations in this project are simulations; they do not connect
to real banks or move real money. New users receive 500,000 MGA in fictitious
funds in a separate demo wallet. The dashboard identifies the demo balance, and
the funds cannot be withdrawn.

`setup_demo` seeds only the institution catalogue; it does not create user
accounts. Create a client through the app registration screen. To create the
single business administrator, set `MADABANK_ADMIN_USERNAME`,
`MADABANK_ADMIN_EMAIL`, and `MADABANK_ADMIN_PASSWORD` in the process environment
or `backend/.env`, then run:

```powershell
python manage.py create_business_admin
```

The password is never stored in source code. The admin command creates a
non-superuser staff account with explicit permissions. Keep a separate Django
superuser account for technical maintenance.

To clean selected demo accounts, first inspect the report and database target
shown by the command. The command creates a data backup before asking for the
exact database confirmation:

```powershell
python manage.py reset_demo_data --user-id 123 --user-id 124
```

It protects superusers and technical staff accounts. Check the selected IDs and
the backup file before entering the confirmation phrase. The fixture backup
contains sensitive account data and password hashes; store it securely.

## Flutter

```powershell
cd C:\Users\DELL\Desktop\MadaBank\frontend
flutter pub get
flutter run
```

The API defaults to `10.0.2.2:8000` on the Android emulator and `127.0.0.1:8000` on desktop/iOS. Override it at build/run time with `--dart-define=MADABANK_API_URL=http://<host>:8000` for a physical device or a different backend host. The backend must allow the Flutter web origin in `CORS_ALLOWED_ORIGINS` when running in a browser.

To launch in a browser locally:

```powershell
flutter run -d chrome --web-port=49887 --dart-define=MADABANK_API_URL=http://127.0.0.1:8000
```

Keep the backend running in its own terminal. For a production Web build, run
`flutter build web --release`; serve the generated `frontend/build/web` directory.
Configure the backend CORS origin to match the browser URL.

Authentication tokens are stored with the platform secure-storage facility; the theme preference remains local to the app.

## MadaBank AI

MadaBank AI is called by Django only. Set `GEMINI_API_KEY` in the ignored
`backend/.env` file to enable it; leave it empty to keep the assistant
unavailable. Never add the key to Flutter, a source file, a build argument, or
logs. `GEMINI_MODEL`, `GEMINI_TIMEOUT_SECONDS`, and
`GEMINI_MAX_OUTPUT_TOKENS` control the backend request; `AI_CHAT_RATE` defaults
to `10/hour`. The assistant uses
[`madabank_ai_knowledge.md`](./madabank_ai_knowledge.md) as its product guide,
and does not access personal financial data or execute operations. The Flutter
screen includes conversation history, message editing/deletion, regeneration,
continuation of explicitly truncated replies, reporting, and Markdown rendering.

Apply the additive AI schema migration with `python manage.py migrate` only
after taking the normal database backup. This migration adds AI conversation
titles and message state fields; it does not alter account or financial tables.

## Password recovery delivery

Configure these values in `backend/.env` to enable password reset by email.
The host, sender address and frontend URL are required. If SMTP authentication
is used, set both the username and password. Never commit `.env` or disclose
the SMTP password:

```dotenv
EMAIL_BACKEND=django.core.mail.backends.smtp.EmailBackend
EMAIL_HOST=
EMAIL_PORT=587
EMAIL_HOST_USER=
EMAIL_HOST_PASSWORD=
EMAIL_USE_TLS=True
EMAIL_USE_SSL=False
DEFAULT_FROM_EMAIL=
SERVER_EMAIL=
FRONTEND_PASSWORD_RESET_URL=https://your-frontend.example/#/password-reset
FRONTEND_PASSWORD_RESET_APP_URL=madabank://password-reset
PASSWORD_RESET_TIMEOUT=3600
```

Use either `EMAIL_USE_TLS=True` (typically port 587) or `EMAIL_USE_SSL=True`
(typically port 465), never both. Missing SMTP settings cause the recovery API
to return HTTP 503 with the missing setting names; it does not claim that an
email was sent. A successful request response is deliberately generic and does
not confirm that an account exists or that the mail provider delivered a
message. Delivery failures are logged by error type only.

For production, also set `DJANGO_DEBUG=False` and configure the production
`DJANGO_ALLOWED_HOSTS`; reset-link generation requires an HTTPS frontend URL
when debug mode is disabled.

For local Flutter Web, start Chrome on the same fixed port configured in
`FRONTEND_PASSWORD_RESET_URL`, for example:

```powershell
flutter run -d chrome --web-port=49887
```

For Web deployment, keep the `#/password-reset?uid=...&token=...` hash route.
The browser does not send the fragment to the web server, so this URL requests
the app at `/`; the host must serve `index.html` and the Flutter assets there,
but does not need a path-based SPA rewrite for this reset route. Keep
`capture_initial_route.js` available beside `index.html` and do not redirect
requests in a way that strips URL fragments. No Web-server deployment
configuration is present in this repository; configure the host accordingly.
The email also contains a `madabank://password-reset?...` app link for Android
and iOS installations registered with this URI scheme. Use the HTTPS URL as the
primary link so desktop users can reset their password in Flutter Web.

SMS recovery is intentionally disabled until a provider is integrated and
tested. Keep these values disabled/empty; the API returns HTTP 503 and never
pretends to send a code or link:

```dotenv
SMS_ENABLED=False
SMS_PROVIDER=
SMS_API_KEY=
SMS_SENDER=
```

The phone canonicalization and provider protocol remain available for future
integration. No provider is registered for password recovery at this time.

Password reset uses Django's `default_token_generator` and requires no schema
migration. Successful reset invalidates the link and revokes existing refresh
tokens. The application never applies migrations automatically.
