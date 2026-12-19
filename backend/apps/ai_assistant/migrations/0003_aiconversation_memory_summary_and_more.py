
import django.db.models.deletion
from django.db import migrations, models


def add_missing_fields(apps, schema_editor):
    Conversation = apps.get_model("ai_assistant", "AIConversation")
    Message = apps.get_model("ai_assistant", "AIMessage")
    table = Conversation._meta.db_table

    with schema_editor.connection.cursor() as cursor:
        columns = {
            column.name
            for column in schema_editor.connection.introspection.get_table_description(
                cursor, table
            )
        }

    fields = {
        "memory_summary": models.TextField(
            blank=True,
            default="",
        ),
        "memory_summary_through": models.ForeignKey(
            to=Message,
            on_delete=django.db.models.deletion.SET_NULL,
            null=True,
            blank=True,
            related_name="+",
        ),
    }

    for field_name, field in fields.items():
        if field_name not in columns:
            field.contribute_to_class(Conversation, field_name)
            schema_editor.add_field(Conversation, field)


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
