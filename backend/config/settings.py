
DB_ENGINE = os.getenv("DB_ENGINE", "").strip().lower()
if DB_ENGINE == "mysql":
    required_db_settings = ("DB_NAME", "DB_USER", "DB_PASSWORD", "DB_HOST", "DB_PORT")
    missing_db_settings = [
        setting
        for setting in required_db_settings
        if not os.getenv(setting, "").strip()
    ]
    if missing_db_settings:
        raise ImproperlyConfigured(
            "DB_ENGINE=mysql requires non-empty settings: "
            + ", ".join(missing_db_settings)
        )

    DATABASES = {
        "default": {
            "ENGINE": "django.db.backends.mysql",
            "NAME": os.environ["DB_NAME"],
            "USER": os.environ["DB_USER"],
            "PASSWORD": os.environ["DB_PASSWORD"],
            "HOST": os.environ["DB_HOST"],
            "PORT": os.environ["DB_PORT"],
            "OPTIONS": {
                "charset": "utf8mb4",
                "ssl": {
                    "ca": "/etc/ssl/certs/ca-certificates.crt",
                },
            },
        }
    }

elif DB_ENGINE == "sqlite":
    DATABASES = {
        "default": {
            "ENGINE": "django.db.backends.sqlite3",
            "NAME": BASE_DIR / "db.sqlite3",
        }
    }
else:
    raise ImproperlyConfigured(
        "DB_ENGINE must be explicitly set to 'mysql' or 'sqlite'; "
        "MariaDB settings are required for the demonstration environment."
    )
