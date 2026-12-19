
import django.db.models.deletion
from django.db import migrations, models


def add_missing_fields(apps, schema_editor):
    connection = schema_editor.connection

    with connection.cursor() as cursor:
        cursor.execute("""
            SELECT COLUMN_NAME
            FROM INFORMATION_SCHEMA.COLUMNS
            WHERE TABLE_SCHEMA = DATABASE()
              AND TABLE_NAME = 'ai_assistant_aiconversation'
        """)
        columns = {row[0] for row in cursor.fetchall()}

        # 1. Créer la colonne si elle manque.
        if "memory_summary" not in columns:
            cursor.execute("""
                ALTER TABLE ai_assistant_aiconversation
                ADD COLUMN memory_summary LONGTEXT NOT NULL
            """)

        if "memory_summary_through_id" not in columns:
            cursor.execute("""
                ALTER TABLE ai_assistant_aiconversation
                ADD COLUMN memory_summary_through_id BIGINT NULL
            """)

        # 2. Créer l'index séparément.
        cursor.execute("""
            SELECT INDEX_NAME
            FROM INFORMATION_SCHEMA.STATISTICS
            WHERE TABLE_SCHEMA = DATABASE()
              AND TABLE_NAME = 'ai_assistant_aiconversation'
        """)
        indexes = {row[0] for row in cursor.fetchall()}

        index_name = "idx_aiconv_mem_summary_through"

        if index_name not in indexes:
            cursor.execute("""
                CREATE INDEX idx_aiconv_mem_summary_through
                ON ai_assistant_aiconversation
                (memory_summary_through_id)
            """)

        # 3. Créer la clé étrangère si elle manque.
        cursor.execute("""
            SELECT CONSTRAINT_NAME
            FROM INFORMATION_SCHEMA.KEY_COLUMN_USAGE
            WHERE TABLE_SCHEMA = DATABASE()
              AND TABLE_NAME = 'ai_assistant_aiconversation'
              AND COLUMN_NAME = 'memory_summary_through_id'
              AND REFERENCED_TABLE_NAME = 'ai_assistant_aimessage'
        """)
        foreign_keys = cursor.fetchall()

        if not foreign_keys:
            cursor.execute("""
                ALTER TABLE ai_assistant_aiconversation
                ADD CONSTRAINT fk_aiconv_mem_summary_through
                FOREIGN KEY (memory_summary_through_id)
                REFERENCES ai_assistant_aimessage (id)
            """)


class Migration(migrations.Migration):

    dependencies = [
        (
            "ai_assistant",
            "0002_alter_aiconversation_options_alter_aimessage_options_and_more",
        ),
    ]

    operations = [
        migrations.SeparateDatabaseAndState(
            database_operations=[
                migrations.RunPython(
                    add_missing_fields,
                    reverse_code=migrations.RunPython.noop,
                ),
            ],
            state_operations=[
                migrations.AddField(
                    model_name="aiconversation",
                    name="memory_summary",
                    field=models.TextField(blank=True, default=""),
                ),
                migrations.AddField(
                    model_name="aiconversation",
                    name="memory_summary_through",
                    field=models.ForeignKey(
                        blank=True,
                        null=True,
                        on_delete=django.db.models.deletion.SET_NULL,
                        related_name="+",
                        to="ai_assistant.aimessage",
                    ),
                ),
            ],
        ),
    ]
