
from django.db import migrations, models
import django.db.models.deletion


def make_schema_tidb_safe(apps, schema_editor):
    with schema_editor.connection.cursor() as cursor:
        table = "notifications_notification"

        # Vérifier les colonnes déjà présentes
        cursor.execute("""
            SELECT COLUMN_NAME
            FROM INFORMATION_SCHEMA.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE()
              AND TABLE_NAME = %s
        """, [table])

        columns = {row[0] for row in cursor.fetchall()}

        # Ajouter uniquement les colonnes manquantes
        if "category" not in columns:
            cursor.execute("""
                ALTER TABLE notifications_notification
                ADD COLUMN category VARCHAR(30) NOT NULL DEFAULT 'general'
            """)

        if "details" not in columns:
            cursor.execute("""
                ALTER TABLE notifications_notification
                ADD COLUMN details JSON NULL
            """)
            cursor.execute("""
                UPDATE notifications_notification
                SET details = JSON_OBJECT()
                WHERE details IS NULL
            """)
            cursor.execute("""
                ALTER TABLE notifications_notification
                MODIFY COLUMN details JSON NOT NULL
            """)

        if "reference" not in columns:
            cursor.execute("""
                ALTER TABLE notifications_notification
                ADD COLUMN reference VARCHAR(100) NOT NULL DEFAULT ''
            """)

        # Actualiser les colonnes après les éventuels ajouts
        cursor.execute("""
            SELECT COLUMN_NAME
            FROM INFORMATION_SCHEMA.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE()
              AND TABLE_NAME = %s
        """, [table])
        columns = {row[0] for row in cursor.fetchall()}

        # Ajouter transaction_id séparément
        if "transaction_id" not in columns:
            cursor.execute("""
                ALTER TABLE notifications_notification
                ADD COLUMN transaction_id BIGINT NULL
            """)

        # Vérifier les index existants
        cursor.execute("""
            SELECT INDEX_NAME, COLUMN_NAME
            FROM INFORMATION_SCHEMA.STATISTICS
            WHERE TABLE_SCHEMA = DATABASE()
              AND TABLE_NAME = %s
        """, [table])

        indexes = cursor.fetchall()

        if not any(row[1] == "reference" for row in indexes):
            cursor.execute("""
                CREATE INDEX idx_notif_reference
                ON notifications_notification (reference)
            """)

        if not any(row[1] == "transaction_id" for row in indexes):
            cursor.execute("""
                CREATE INDEX idx_notif_transaction_id
                ON notifications_notification (transaction_id)
            """)

        # Ajouter la clé étrangère seulement si elle est absente
        cursor.execute("""
            SELECT CONSTRAINT_NAME
            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE
            WHERE TABLE_SCHEMA = DATABASE()
              AND TABLE_NAME = %s
              AND COLUMN_NAME = 'transaction_id'
              AND REFERENCED_TABLE_NAME = 'transactions_transaction'
        """, [table])

        if not cursor.fetchone():
            cursor.execute("""
                ALTER TABLE notifications_notification
                ADD CONSTRAINT fk_notif_transaction
                FOREIGN KEY (transaction_id)
                REFERENCES transactions_transaction (id)
            """)


class Migration(migrations.Migration):

    dependencies = [
        ("notifications", "0001_initial"),
        ("transactions", "0003_idempotencyrecord"),
    ]

    operations = [
        migrations.SeparateDatabaseAndState(
            database_operations=[
                migrations.RunPython(
                    make_schema_tidb_safe,
                    reverse_code=migrations.RunPython.noop,
                ),
            ],
            state_operations=[
                migrations.AddField(
                    model_name="notification",
                    name="category",
                    field=models.CharField(default="general", max_length=30),
                ),
                migrations.AddField(
                    model_name="notification",
                    name="details",
                    field=models.JSONField(blank=True, default=dict),
                ),
                migrations.AddField(
                    model_name="notification",
                    name="reference",
                    field=models.CharField(
                        blank=True,
                        db_index=True,
                        max_length=100,
                    ),
                ),
                migrations.AddField(
                    model_name="notification",
                    name="transaction",
                    field=models.ForeignKey(
                        blank=True,
                        null=True,
                        on_delete=django.db.models.deletion.SET_NULL,
                        related_name="notifications",
                        to="transactions.transaction",
                    ),
                ),
                migrations.AddConstraint(
                    model_name="notification",
                    constraint=models.UniqueConstraint(
                        condition=models.Q(("transaction__isnull", False)),
                        fields=("recipient", "transaction"),
                        name="unique_notification_recipient_transaction",
                    ),
                ),
            ],
        ),
    ]
