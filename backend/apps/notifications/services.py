from django.utils import timezone


def mask_account_number(account_number):
    value = str(account_number or "").strip()
    if len(value) <= 4:
        return "*" * max(0, len(value) - 1) + value[-1:] if value else ""
    return "*" * (len(value) - 4) + value[-4:]


def money(amount, currency="MGA"):
    return f"{amount:,.2f}".replace(",", " ") + f" {currency}"


def transaction_details(transaction, extra=None):
    details = {
        "status": transaction.status,
        "reference": transaction.reference,
        "amount": str(transaction.amount),
        "fee": str(transaction.fee),
        "currency": transaction.currency,
        "date": timezone.localtime(transaction.created_at).isoformat(),
    }
    if extra:
        details.update(extra)
    return details


def create_transaction_notification(*, recipient, transaction, category, title, message, details):
    from .models import Notification

    notification, _ = Notification.objects.get_or_create(
        recipient=recipient,
        transaction=transaction,
        defaults={
            "title": title,
            "message": message,
            "category": category,
            "details": details,
            "reference": transaction.reference,
        },
    )
    return notification
