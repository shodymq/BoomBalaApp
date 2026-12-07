"""Preflight: would this environment start? Runs the same validation as app startup.

    python -m scripts.check_runtime_config

Reads the environment/.env exactly as the API does, prints OK or the problems
(never a secret value) plus warnings for features that will answer a
controlled error until configured, and exits 0 (would start) or 1 (would not).
Touches no database, Redis or network and sends nothing. Run it against the
target environment *before* restarting the service on a new release.
"""

import sys

from app.core.config import validation
from app.core.config.settings import get_settings


def main() -> int:
    try:
        settings = get_settings()
        status = validation.validate_runtime_configuration(settings)
    except validation.ProductionConfigurationError as exc:
        print(f'CONFIG FAILED: {exc}')
        return 1
    except Exception as exc:  # settings construction errors (pydantic) carry field names, not values
        print(f'CONFIG FAILED: {type(exc).__name__}')
        return 1
    warnings = getattr(validation, 'runtime_configuration_warnings', None)
    for warning in warnings(settings) if warnings else []:
        print(f'WARNING: {warning}')
    print(f'CONFIG OK: environment={status.environment}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
