from contextlib import nullcontext

from django.core.management.base import BaseCommand, CommandError
from django.db import connection, transaction
from django.db.models import Count

from apps.institutions.models import Institution
from apps.loyalty.models import LoyaltyRule


BRED_NAME = "BRED Madagasikara Banque Populaire"
BRED_LOGO = "assets/images/institutions/banks/bred_madagasikara.png"
BRED_WEBSITE = "https://www.bred.mg/"
LEGACY_BFV_NAMES = (
    "BFV - Societe Generale Madagasikara",
    "BFV - Société Générale Madagasikara",
)


class Command(BaseCommand):
    help = "Seed the MadaBank demonstration institution catalogue."

    def add_arguments(self, parser):
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="Show planned catalogue changes without writing to the database.",
        )
        parser.add_argument(
            "--catalog-only",
            action="store_true",
            help="Do not create or alter loyalty rules.",
        )

    def _migrate_bfv_aliases(self, dry_run):
        legacy = list(
            Institution.objects.filter(name__in=LEGACY_BFV_NAMES).order_by("pk")
        )
        canonical = list(
            Institution.objects.filter(name=BRED_NAME).order_by("pk")
        )
        if not legacy:
            if len(canonical) > 1:
                raise CommandError(
                    "Plusieurs institutions BRED existent déjà; "
                    "aucune fusion automatique n'a été effectuée."
                )
            return {
                "legacy_count": 0,
                "merged_count": 0,
                "target_exists": bool(canonical),
                "related_counts": {},
                "moved_counts": {},
                "conflicts": [],
            }

        keeper = legacy[0] if legacy else canonical[0]
        duplicates = [
            institution
            for institution in [*legacy, *canonical]
            if institution.pk != keeper.pk
        ]
        related_counts = {}
        moved_counts = {}
        conflicts = []
        relations = [
            relation
            for relation in Institution._meta.related_objects
            if relation.one_to_many or relation.one_to_one
        ]
        unsupported_relations = [
            relation
            for relation in Institution._meta.related_objects
            if not (relation.one_to_many or relation.one_to_one)
        ]
        if unsupported_relations:
            names = ", ".join(
                f"{relation.related_model.__name__}.{relation.name}"
                for relation in unsupported_relations
            )
            raise CommandError(
                "Relations d'institution non prises en charge pour une fusion "
                f"sûre : {names}."
            )

        for relation in relations:
            relation_queryset = relation.related_model._default_manager.filter(
                **{f"{relation.field.name}__in": [keeper, *duplicates]}
            )
            related_count = relation_queryset.count()
            if related_count:
                related_counts[relation.related_model.__name__] = related_count
            moved_count = relation_queryset.filter(
                **{f"{relation.field.name}__in": duplicates}
            ).count()
            if moved_count:
                moved_counts[relation.related_model.__name__] = moved_count

        for relation in relations:
            model = relation.related_model
            unique_constraints = [
                constraint
                for constraint in model._meta.constraints
                if getattr(constraint, "fields", None)
                and relation.field.name in constraint.fields
            ]
            unique_together = [
                fields
                for fields in model._meta.unique_together
                if relation.field.name in fields
            ]
            for fields in [
                *(constraint.fields for constraint in unique_constraints),
                *unique_together,
            ]:
                grouping_fields = [field for field in fields if field != relation.field.name]
                relation_queryset = model._default_manager.filter(
                    **{f"{relation.field.name}__in": [keeper, *duplicates]}
                )
                matching_constraint = next(
                    (
                        constraint
                        for constraint in unique_constraints
                        if constraint.fields == fields
                    ),
                    None,
                )
                if matching_constraint is not None and matching_constraint.condition:
                    relation_queryset = relation_queryset.filter(
                        matching_constraint.condition
                    )
                duplicate_groups = relation_queryset.values(
                    *grouping_fields
                ).annotate(record_count=Count("pk")).filter(record_count__gt=1)
                if duplicate_groups.exists():
                    conflicts.append(
                        f"{model.__name__} ({', '.join(fields)})"
                    )

        if dry_run:
            return {
                "legacy_count": len(legacy),
                "merged_count": len(duplicates),
                "target_exists": True,
                "related_counts": related_counts,
                "moved_counts": moved_counts,
                "conflicts": conflicts,
            }
        if conflicts:
            raise CommandError(
                "Fusion BFV/BRED interrompue : conflits de contraintes uniques "
                f"détectés ({'; '.join(conflicts)})."
            )

        if legacy:
            keeper.name = BRED_NAME
            keeper.short_name = "BRED"
            keeper.category = Institution.Category.BANK
            keeper.website = BRED_WEBSITE
            keeper.logo = BRED_LOGO
            keeper.is_official_logo_verified = False
            keeper.save(
                update_fields=[
                    "name",
                    "short_name",
                    "category",
                    "website",
                    "logo",
                    "is_official_logo_verified",
                ]
            )

        for duplicate in duplicates:
            for relation in relations:
                relation.related_model._default_manager.filter(
                    **{relation.field.name: duplicate}
                ).update(**{relation.field.name: keeper})
            duplicate.delete()

        return {
            "legacy_count": len(legacy),
            "merged_count": len(duplicates),
            "target_exists": True,
            "related_counts": related_counts,
            "moved_counts": moved_counts,
            "conflicts": conflicts,
        }

    def handle(self, *args, **options):
        dry_run = options["dry_run"]
        catalog_only = options["catalog_only"]
        if not dry_run:
            if (
                connection.vendor != "mysql"
                or str(connection.settings_dict["NAME"]).casefold() != "madabank"
            ):
                raise CommandError(
                    "Refusing catalogue writes outside MariaDB database madabank."
                )
            connection.ensure_connection()
            with connection.cursor() as cursor:
                cursor.execute("SELECT DATABASE()")
                if str(cursor.fetchone()[0]).casefold() != "madabank":
                    raise CommandError(
                        "Refusing catalogue writes: active database is not madabank."
                    )

        institutions = [
            ("BNI Madagascar", "BNI", "bank", "Banque presente a Madagascar.", "https://www.bni.mg"),
            (
                BRED_NAME,
                "BRED",
                "bank",
                "Banque presente a Madagascar.",
                BRED_WEBSITE,
            ),
            ("BOA Madagascar", "BOA", "bank", "Banque presente a Madagascar.", "https://www.boam.mg"),
            ("BMOI", "BMOI", "bank", "Banque presente a Madagascar.", "https://www.b-moi.com"),
            ("MCB Madagascar", "MCB", "bank", "Banque presente a Madagascar.", ""),
            ("SBM Madagascar", "SBM", "bank", "Banque presente a Madagascar.", ""),
            ("BGFIBank Madagascar", "BGFI", "bank", "Banque presente a Madagascar.", ""),
            ("AccesBanque Madagascar", "Acces", "bank", "Banque presente a Madagascar.", ""),
            ("Baobab Banque Madagascar", "Baobab", "bank", "Banque presente a Madagascar.", ""),
            ("SIPEM Banque", "SIPEM", "bank", "Banque presente a Madagascar.", ""),
            ("Banky First", "Banky First", "bank", "Institution bancaire presente a Madagascar.", ""),
            ("AFG Bank Madagascar", "AFG", "bank", "Banque presente a Madagascar.", ""),
            ("CECAM", "CECAM", "microfinance", "Institution de microfinance presente a Madagascar.", ""),
            ("OTIV", "OTIV", "microfinance", "Reseau de microfinance presente a Madagascar.", ""),
            ("ACEP Madagascar", "ACEP", "microfinance", "Institution de microfinance presente a Madagascar.", ""),
            ("PAMF", "PAMF", "microfinance", "Institution de microfinance presente a Madagascar.", ""),
            ("SMMEC", "SMMEC", "microfinance", "Institution de microfinance presente a Madagascar.", ""),
            ("Vahatra", "Vahatra", "microfinance", "Institution de microfinance presente a Madagascar.", ""),
            ("Vola Mahasoa", "Vola Mahasoa", "microfinance", "Institution de microfinance presente a Madagascar.", ""),
            ("MVola - Yas Madagascar", "MVola", "mobile_money", "Service Mobile Money.", ""),
            ("Orange Money - Orange Madagascar", "Orange Money", "mobile_money", "Service Mobile Money.", ""),
            ("Airtel Money - Airtel Madagascar", "Airtel Money", "mobile_money", "Service Mobile Money.", ""),
        ]
        logo_paths = {
            "BNI Madagascar": "assets/images/institutions/banks/bni_madagascar.png",
            BRED_NAME: BRED_LOGO,
            "BOA Madagascar": "assets/images/institutions/banks/boa_madagascar.png",
            "BMOI": "assets/images/institutions/banks/bmoi.png",
            "MCB Madagascar": "assets/images/institutions/banks/mcb_madagascar.png",
            "SBM Madagascar": "assets/images/institutions/banks/sbm_madagascar.png",
            "BGFIBank Madagascar": "assets/images/institutions/banks/bgfibank_madagascar.png",
            "AccesBanque Madagascar": "assets/images/institutions/banks/accesbanque_madagascar.png",
            "AccèsBanque Madagascar": "assets/images/institutions/banks/accesbanque_madagascar.png",
            "Baobab Banque Madagascar": "assets/images/institutions/banks/baobab_banque.png",
            "SIPEM Banque": "assets/images/institutions/banks/sipem_banque.png",
            "Banky First": "assets/images/institutions/banks/banky_first.png",
            "AFG Bank Madagascar": "assets/images/institutions/banks/afg_bank_madagascar.png",
            "CECAM": "assets/images/institutions/microfinance/cecam.png",
            "OTIV": "assets/images/institutions/microfinance/otiv.png",
            "ACEP Madagascar": "assets/images/institutions/microfinance/acep_madagascar.png",
            "PAMF": "assets/images/institutions/microfinance/pamf.png",
            "SMMEC": "assets/images/institutions/microfinance/smmec.png",
            "Vahatra": "assets/images/institutions/microfinance/vahatra.png",
            "Vola Mahasoa": "assets/images/institutions/microfinance/vola_mahasoa.png",
            "MVola - Yas Madagascar": "assets/images/institutions/mobile_money/mvola_yas.png",
            "Orange Money - Orange Madagascar": "assets/images/institutions/mobile_money/orange_money.png",
            "Airtel Money - Airtel Madagascar": "assets/images/institutions/mobile_money/airtel_money.png",
        }
        counts = {
            "bank": {"create": 0, "preserve": 0},
            "microfinance": {"create": 0, "preserve": 0},
            "mobile_money": {"create": 0, "preserve": 0},
        }
        defaults_by_name = {
            name: {
                "short_name": short_name,
                "category": category,
                "description": description,
                "website": website,
                "logo": logo_paths.get(name, ""),
                "is_active": True,
                "is_official_logo_verified": False,
            }
            for name, short_name, category, description, website in institutions
        }

        transaction_scope = transaction.atomic() if not dry_run else nullcontext()
        with transaction_scope:
            migration = self._migrate_bfv_aliases(dry_run)
            for name, short_name, category, description, website in institutions:
                matches = Institution.objects.filter(name=name)
                match_count = matches.count()
                if match_count > 1:
                    raise CommandError(
                        f"Plusieurs institutions correspondent au nom configuré : {name}."
                    )
                if match_count:
                    counts[category]["preserve"] += 1
                    if not dry_run:
                        institution = matches.first()
                        update_fields = []
                        logo_path = logo_paths.get(name)
                        if logo_path and institution.logo != logo_path:
                            institution.logo = logo_path
                            update_fields.append("logo")
                        if name == BRED_NAME:
                            for field, value in (
                                ("short_name", short_name),
                                ("category", category),
                                ("website", website),
                                ("is_official_logo_verified", False),
                            ):
                                if getattr(institution, field) != value:
                                    setattr(institution, field, value)
                                    update_fields.append(field)
                        if update_fields:
                            institution.save(update_fields=update_fields)
                    continue

                if name == BRED_NAME and migration["target_exists"]:
                    counts[category]["preserve"] += 1
                    continue

                counts[category]["create"] += 1
                if not dry_run:
                    Institution.objects.get_or_create(
                        name=name,
                        defaults=defaults_by_name[name],
                    )

            if not catalog_only:
                rule_exists = LoyaltyRule.objects.filter(
                    code="link_account"
                ).exists()
                if not dry_run:
                    LoyaltyRule.objects.get_or_create(
                        code="link_account",
                        defaults={
                            "name": "Association d'un compte simule",
                            "points": 50,
                            "is_active": True,
                        },
                    )
                rule_action = "preserve" if rule_exists else "create"
            else:
                rule_action = "untouched (--catalog-only)"

        prefix = "Dry-run" if dry_run else "Catalogue"
        migration_summary = (
            f"; BFV -> BRED: alias={migration['legacy_count']}, "
            f"doublons regroupés={migration['merged_count']}, "
            f"relations={migration['related_counts']}, "
            f"relations déplacées={migration['moved_counts']}, "
            f"conflits={migration['conflicts']}"
            if migration["legacy_count"] or migration["merged_count"]
            else ""
        )
        self.stdout.write(
            self.style.SUCCESS(
                f"{prefix}: "
                + "; ".join(
                    f"{category}: create={counts[category]['create']}, "
                    f"preserve={counts[category]['preserve']}"
                    for category in ("bank", "microfinance", "mobile_money")
                )
                + migration_summary
                + f"; LoyaltyRule link_account: {rule_action}."
                + ("; aucune écriture effectuée." if dry_run else "")
            )
        )
