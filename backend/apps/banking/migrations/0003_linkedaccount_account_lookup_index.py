from django.db import migrations, models


class Migration(migrations.Migration):
    dependencies = [
        ("banking", "0002_demowallet"),
    ]

    operations = [
        migrations.AddIndex(
            model_name="linkedaccount",
            index=models.Index(
                fields=["account_number", "is_active"],
                name="bank_account_lookup_idx",
            ),
        ),
    ]
