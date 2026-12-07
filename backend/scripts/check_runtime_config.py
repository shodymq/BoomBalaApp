"""Preflight: would this environment start? Runs the same validation as app startup.

    python -m scripts.check_runtime_config

Reads the environment/.env exactly as the API does, prints OK or the first
problem (never a secret value), exits 0 or 1. Touches no database, Redis or
network and sends nothing. Run it against the target environment *before*
restarting the service on a release that adds required settings (for example
PRIVACY_CONSENT_ACCEPTED_VERSIONS).
"""

import sys

from app.core.config.settings import get_settings
from app.core.config.validation import ProductionConfigurationError, validate_runtime_configuration


def main() -> int:
    try:
        settings = get_settings()
        status = validate_runtime_configuration(settings)
    except ProductionConfigurationError as exc:
        print(f'CONFIG FAILED: {exc}')
        return 1
    except Exception as exc:  # settings construction errors (pydantic) carry field names, not values
        print(f'CONFIG FAILED: {type(exc).__name__}')
        return 1
    print(f'CONFIG OK: environment={status.environment}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
