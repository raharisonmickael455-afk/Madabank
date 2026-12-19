
import django.db.models.deletion
from django.db import migrations, models


def add_missing_fields(apps, schema_editor):
    Conversation = apps.get_model("ai_assistant", "AIConversation")
    table = Conversation._meta.db_table

    with schema_editor.connection.cursor() as cursor:
        columns = {
            column.name
            for column in schema_editor.connection.introspection.get_table_description(
                cursor, table
            )
        }

    for field_name in ("memory_summary", "memory_summary_through"):
        if field_name not in columns:
            field = Conversation._meta.get_field(field_name)
            schema_editor.add_field(Conversation, field)
            columns.add(field_name)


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
