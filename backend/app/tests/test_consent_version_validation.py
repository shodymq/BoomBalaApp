"""Consent version validation (privacy audit P1, Phase 2).

The server, not only the Flutter build, decides which privacy-consent
versions are acceptable. No version string is invented here: the accepted list
comes from PRIVACY_CONSENT_ACCEPTED_VERSIONS, set by the owner after legal
approval.
"""

from __future__ import annotations

import unittest
from types import SimpleNamespace
from unittest import mock

from app.core.config.settings import Settings
from app.core.config.validation import ProductionConfigurationError, validate_runtime_configuration
from app.core.exceptions.http import DomainHTTPException
from app.modules.mobile_onboarding.schemas import OnboardingCompleteRequest
from app.modules.mobile_onboarding.service import MobileOnboardingService
from app.tests.test_production_guards import production_settings


def _payload(version: str) -> OnboardingCompleteRequest:
    return OnboardingCompleteRequest(
        firstName='Алия', children=[], privacyConsentAccepted=True, privacyConsentVersion=version
    )


class _NoDbSession:
    def scalar(self, *_a, **_k):
        raise AssertionError('validation must happen before any database work')


class ConsentVersionValidationTests(unittest.TestCase):
    def _complete(self, settings: Settings, version: str) -> None:
        service = MobileOnboardingService(session=_NoDbSession(), settings=settings)
        service.complete(user=SimpleNamespace(id='u1'), payload=_payload(version))

    def _assert_rejected(self, settings: Settings, version: str) -> None:
        with self.assertRaises(DomainHTTPException) as ctx:
            self._complete(settings, version)
        self.assertEqual(ctx.exception.status_code, 422)
        self.assertEqual(ctx.exception.code, 'consent_version_not_accepted')

    def test_version_outside_accepted_list_is_rejected(self) -> None:
        settings = Settings(app_env='test', privacy_consent_accepted_versions='2026-12-legal-a')
        for version in ('v1-pending-legal', '2026-12-legal-b', 'anything'):
            with self.subTest(version=version):
                self._assert_rejected(settings, version)

    def test_accepted_version_passes_validation(self) -> None:
        settings = Settings(app_env='test', privacy_consent_accepted_versions='2026-12-legal-a')
        with self.assertRaises(AssertionError):  # reached the database step
            self._complete(settings, '2026-12-legal-a')

    def test_placeholder_versions_are_rejected_in_production(self) -> None:
        settings = production_settings(privacy_consent_accepted_versions='')
        for version in ('v1-pending-legal', 'placeholder', 'TODO', 'draft-1'):
            with self.subTest(version=version):
                self._assert_rejected(settings, version)

    def test_production_requires_an_accepted_version_list(self) -> None:
        with self.assertRaises(ProductionConfigurationError):
            validate_runtime_configuration(production_settings(privacy_consent_accepted_versions=''))
        with self.assertRaises(ProductionConfigurationError):
            validate_runtime_configuration(
                production_settings(privacy_consent_accepted_versions='v1-pending-legal')
            )
        validate_runtime_configuration(
            production_settings(privacy_consent_accepted_versions='2026-12-legal-a')
        )

    def test_development_without_list_keeps_local_placeholder_flow(self) -> None:
        with self.assertRaises(AssertionError):
            self._complete(Settings(app_env='development'), 'v1-pending-legal')


if __name__ == '__main__':
    unittest.main()


class AdminLoginLogPrivacyTests(unittest.TestCase):
    """Phase 2 'PII in logs': admin login logs carry a hash, never the email."""

    def test_failed_admin_login_does_not_log_email(self) -> None:
        from app.modules.admin_auth.schemas import AdminLoginRequest
        from app.modules.admin_auth.service import AdminAuthService
        from app.modules.auth_security.dependencies import AuthRequestContext

        repo = mock.Mock()
        repo.find_by_email.return_value = None
        protection = mock.Mock()
        service = AdminAuthService(
            user_repository=repo,
            session_repository=mock.Mock(),
            auth_protection_service=protection,
            settings=Settings(app_env='test'),
        )
        with mock.patch.object(AdminAuthService, '_ensure_bootstrap_admin'), \
                self.assertLogs('app.modules.admin_auth.service', level='WARNING') as logs, \
                self.assertRaises(DomainHTTPException):
            service.login(
                AdminLoginRequest(email='Manager.Private@Example.com', password='wrong-password'),
                context=AuthRequestContext(ip_address='203.0.113.5'),
            )
        joined = '\n'.join(logs.output).lower()
        self.assertNotIn('manager.private@example.com', joined)
        self.assertIn('identifier=', joined)
