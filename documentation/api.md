# API summary

All protected endpoints require `Authorization: Bearer <access token>`.
Client endpoints require the server-side `client` profile role. Admin endpoints
require the server-side `admin` role; Flutter reads `/api/auth/me/` only to
choose the initial screen, and Django checks every protected request.

- `POST /api/auth/token/` - obtain JWT
- `POST /api/auth/token/refresh/` - refresh JWT
- `POST /api/auth/register/` - register
- `POST /api/auth/password-reset/request/` - request an email reset link (SMS disabled)
- `POST /api/auth/password-reset/confirm/` - validate a reset token and set a new password
- `GET/PATCH /api/auth/me/`
- `POST /api/auth/password/`
- `GET/POST /api/institutions/`
- `POST /api/institutions/link/`
- `GET /api/accounts/dashboard/?period=7d|30d|3m|year`
- `GET /api/accounts/`
- `GET/DELETE /api/accounts/<id>/`
- `POST /api/accounts/transfer/internal/`
- `GET/POST /api/transactions/`
- `POST /api/transactions/transfer/external/`
- `GET/POST/PATCH/DELETE /api/beneficiaries/<id>/`
- `GET/POST/PATCH /api/merchants/`
- `GET /api/qr/resolve/<code>/`
- `POST /api/qr/pay/`
- `GET /api/loyalty/`
- `POST /api/loyalty/reward/`
- `GET /api/notifications/`
- `GET/POST /api/support/`
- `GET/POST /api/ai/conversations/`
- `GET/DELETE /api/ai/conversations/<id>/`
- `GET/POST /api/ai/chat/`
- `POST /api/ai/reset/`
- `PATCH /api/ai/conversations/<id>/messages/<message_id>/edit/`
- `POST /api/ai/conversations/<id>/messages/<message_id>/regenerate/`
- `POST /api/ai/conversations/<id>/messages/<message_id>/continue/`
- `POST /api/ai/conversations/<id>/messages/<message_id>/report/`
- `DELETE /api/ai/conversations/<id>/messages/<message_id>/`
- `GET /api/admin/dashboard/`
- `GET /api/admin/clients/` and `GET/PATCH /api/admin/clients/<id>/`
- `GET/POST /api/admin/merchants/` and `GET/PATCH /api/admin/merchants/<id>/`
- `GET /api/admin/finance/` and `POST /api/admin/adjustments/`
- `GET/POST /api/admin/institutions/` and `PATCH /api/admin/institutions/<id>/`
- `GET/PATCH /api/admin/support/`
- `GET/POST /api/admin/notifications/`
- `GET /api/admin/audit/` and `GET /api/admin/settings/`

All account movements are demonstrations. No real bank or Mobile Money credentials are collected or transmitted.

The dashboard endpoint defaults to `period=7d`. It returns demo and linked
account balances, account/institution counts, recent transactions, and
incoming/outgoing totals with daily activity points. Transaction totals and
chart points are aggregated from the user's ledger entries for the selected
period; unsupported period values return HTTP 400. Recent activity is limited
to the latest eight transactions.

## Password recovery

Request an email link with:

```json
{"method": "email", "email": "user@example.com"}
```

Phone/SMS recovery is disabled until a provider is integrated and verified;
the API does not send or simulate SMS messages.

`POST /api/auth/password-reset/confirm/` accepts `uid`, `token`,
`new_password`, and `confirm_password`. Django's password validators are applied
before saving. Links expire according to `PASSWORD_RESET_TIMEOUT` (one hour by
default), and a successful reset invalidates the link and existing JWTs. Request
responses do not disclose whether an account exists. Rate limits apply to both
the contact identifier and source IP; production deployments should use a
shared Django cache for consistent limits across backend workers.

Reset links use `FRONTEND_PASSWORD_RESET_URL`. Configure it as an HTTPS URL in production
(for example, `https://your-frontend.example/#/password-reset`). For local
Flutter Web, use the configured stable development port and set
`http://localhost:49887/#/password-reset`.

## MadaBank AI

All AI endpoints require an authenticated client. The chat-generation,
edit/regenerate and continuation endpoints share the configurable
`AI_CHAT_RATE` throttle (default `10/hour`). A chat request accepts
`{"message": "...", "conversation_id": 123}`; omit the ID to start a new
conversation. The response includes the persisted user and assistant messages,
an `is_truncated` flag, and an error status when Gemini is unavailable.

Conversation lists are scoped to the authenticated owner. Message edits
regenerate the answer and remove later messages in that branch; deleting a
message removes it and later messages. Continuation is allowed only for the
latest truncated answer. Reports are recorded against the owned assistant
message. Gemini is called only from Django using `GEMINI_API_KEY` from
`backend/.env`; never include that key in Flutter configuration. The assistant
has no financial tools and cannot read personal balances or perform transfers.
