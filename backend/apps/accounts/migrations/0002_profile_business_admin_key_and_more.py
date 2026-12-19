from django.conf import settings
from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ("accounts", "0001_initial"),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.SeparateDatabaseAndState(
            database_operations=[
                migrations.AddField(
                    model_name="profile",
                    name="business_admin_key",
                    field=models.PositiveSmallIntegerField(
                        blank=True,
                        null=True,
                        unique=False,
                    ),
                ),
                migrations.RunSQL(
                    sql=(
                        "CREATE UNIQUE INDEX "
                        "accounts_profile_business_admin_key_uniq "
                        "ON accounts_profile (business_admin_key)"
                    ),
                    reverse_sql=(
                        "DROP INDEX "
                        "accounts_profile_business_admin_key_uniq "
                        "ON accounts_profile"
                    ),
                ),
                migrations.AddConstraint(
                    model_name="profile",
                    constraint=models.CheckConstraint(
                        condition=(
                            models.Q(role="admin", business_admin_key=1)
                            | (
                                ~models.Q(role="admin")
                                & models.Q(business_admin_key__isnull=True)
                            )
                        ),
                        name="profile_business_admin_key_matches_role",
                    ),
                ),
            ],
            state_operations=[
                migrations.AddField(
                    model_name="profile",
                    name="business_admin_key",
                    field=models.PositiveSmallIntegerField(
                        blank=True,
                        null=True,
                        unique=True,
                    ),
                ),
                migrations.AddConstraint(
                    model_name="profile",
                    constraint=models.CheckConstraint(
                        condition=(
                            models.Q(role="admin", business_admin_key=1)
                            | (
                                ~models.Q(role="admin")
                                & models.Q(business_admin_key__isnull=True)
                            )
                        ),
                        name="profile_business_admin_key_matches_role",
                    ),
                ),
            ],
        ),
    ]