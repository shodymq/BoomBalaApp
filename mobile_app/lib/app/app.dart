import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'di/service_registry.dart';
import 'account_state_coordinator.dart';
import 'root_navigator_keys.dart';
import 'router/app_router.dart';
import 'router/app_routes.dart';
import 'router/notification_navigation_coordinator.dart';
import 'theme/app_theme.dart';
import '../core/design_system/sk_color_scheme.dart';
import '../core/design_system/sk_theme.dart';
import '../core/design_system/widgets/sk_splash_view.dart';
import '../features/auth/presentation/controllers/mobile_auth_controller.dart';
import '../features/auth/domain/mobile_auth_session.dart';
import '../features/auth/presentation/pages/social_auth_gate_page.dart';
import '../features/onboarding/presentation/controllers/onboarding_controller.dart';
import '../features/onboarding/presentation/pages/onboarding_page.dart';
import '../features/tickets/domain/ticket_purchase.dart';
import '../features/tickets/presentation/controllers/payment_return_coordinator.dart';
import '../features/tickets/presentation/models/tickets_page_args.dart';

final String _requestedLaunchRoute =
    WidgetsBinding.instance.platformDispatcher.defaultRouteName;
const String _configuredLaunchRoute = String.fromEnvironment(
  'STARKIDS_INITIAL_ROUTE',
  defaultValue: '',
);

class StarKidsApp extends StatefulWidget {
  const StarKidsApp({super.key});

  static final navigatorKey = GlobalKey<NavigatorState>();
  static final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  State<StarKidsApp> createState() => _StarKidsAppState();
}

class _StarKidsAppState extends State<StarKidsApp> {
  StreamSubscription<PaymentReturnEvent>? _paymentReturnSubscription;
  late final AccountStateCoordinator _accountStateCoordinator;
  // One navigator per shell (sign-in, onboarding, app); see RootNavigatorKeys.
  final _navigatorKeys = RootNavigatorKeys(app: StarKidsApp.navigatorKey);

  @override
  void initState() {
    super.initState();
    _accountStateCoordinator = AccountStateCoordinator(
      authListenable: ServiceRegistry.mobileAuthController,
      readIdentity: () =>
          _accountIdentity(ServiceRegistry.mobileAuthController.session),
      profileController: ServiceRegistry.profileController,
      childrenController: ServiceRegistry.childrenController,
      loyaltyController: ServiceRegistry.loyaltyController,
      clearAccountStorage: ServiceRegistry.localStorage.clearAccountScopedData,
    );
    _paymentReturnSubscription = ServiceRegistry.paymentReturnCoordinator.events
        .listen(_handlePaymentReturn);
    unawaited(ServiceRegistry.paymentReturnCoordinator.start());
  }

  @override
  void dispose() {
    _accountStateCoordinator.dispose();
    unawaited(_paymentReturnSubscription?.cancel());
    super.dispose();
  }

  String? _accountIdentity(MobileAuthSession? session) {
    return session?.user?.id ?? session?.email ?? session?.phone;
  }

  void _handlePaymentReturn(PaymentReturnEvent event) {
    if (!mounted ||
        ServiceRegistry.paymentReturnCoordinator.hasCheckoutListener) {
      return;
    }

    final navigator = StarKidsApp.navigatorKey.currentState;
    if (event.isPaid) {
      navigator?.pushNamedAndRemoveUntil(
        AppRoutes.tickets,
        (route) => false,
        arguments: TicketsPageArgs(
          initialSection: event.checkoutKind == PaymentCheckoutKind.pass
              ? TicketsSection.passes
              : TicketsSection.tickets,
        ),
      );
      return;
    }

    final messenger = StarKidsApp.scaffoldMessengerKey.currentState;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          event.errorMessage ??
              switch (event.status?.status) {
                TicketPaymentStatusValue.failed ||
                TicketPaymentStatusValue.canceled ||
                TicketPaymentStatusValue.expired =>
                  event.status?.failureReason ??
                      'Оплата не прошла. Можно попробовать еще раз.',
                _ =>
                  'Платеж еще обрабатывается. Повторите проверку чуть позже.',
              },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Capture this before the temporary unauthenticated bootstrap shell can
    // consume and reset Flutter's platform-provided launch route.
    final requestedLaunchRoute = _configuredLaunchRoute.isNotEmpty
        ? _configuredLaunchRoute
        : _requestedLaunchRoute;
    return AnimatedBuilder(
      animation: Listenable.merge([
        ServiceRegistry.mobileAuthController,
        ServiceRegistry.appSettingsController,
        ServiceRegistry.onboardingController,
      ]),
      builder: (context, _) {
        final authController = ServiceRegistry.mobileAuthController;
        final settings = ServiceRegistry.appSettingsController;
        final onboarding = ServiceRegistry.onboardingController;
        final gateView = authGateViewFor(authController);
        final isBootstrapping = gateView == AuthGateView.restoring;
        final isAuthenticated = gateView == AuthGateView.app;
        final onboardingActive = isAuthenticated && onboarding.blocksApp;
        debugPrint(
          '[APP] rendering '
          '${isAuthenticated
              ? 'home'
              : isBootstrapping
              ? 'loading'
              : 'auth'}',
        );

        return MaterialApp(
          key: ValueKey(
            isAuthenticated
                ? 'authenticated-app-$onboardingActive'
                : 'auth-gate',
          ),
          title: 'Boom Bala',
          // Do not reuse the authenticated navigator's route stack for the
          // unauthenticated shell (or vice versa). MaterialApp rebuilds when
          // auth changes, but a shared navigator key can preserve the old
          // auth/loading route and leave it visible after a successful OTP.
          navigatorKey: _navigatorKeys.forState(
            authenticated: isAuthenticated,
            onboardingRequired: onboardingActive,
          ),
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: settings.themeMode,
          scaffoldMessengerKey: StarKidsApp.scaffoldMessengerKey,
          builder: (ctx, child) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              final navigator = StarKidsApp.navigatorKey.currentState;
              if (navigator != null) {
                NotificationNavigationCoordinator.instance.attach(
                  navigator: navigator,
                  authenticated: isAuthenticated && !onboardingActive,
                  scaffoldMessenger:
                      StarKidsApp.scaffoldMessengerKey.currentState,
                );
              }
            });
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            // Default status-bar icons follow the theme; full-bleed violet pages
            // (auth, onboarding welcome) override this with their own region.
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: isDark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
              child: SKTheme(
                dark: isDark,
                colors: isDark ? SKColorScheme.dark() : SKColorScheme.light(),
                child: child!,
              ),
            );
          },
          locale: Locale(settings.locale),
          supportedLocales: const [Locale('ru'), Locale('kk')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: !isAuthenticated
              ? isBootstrapping
                    ? const _AuthGateLoadingPage()
                    : const SocialAuthGatePage()
              : onboardingActive
              ? _onboardingGatePage(onboarding)
              : null,
          initialRoute: isAuthenticated && !onboardingActive
              ? _authenticatedInitialRoute(requestedLaunchRoute)
              : null,
          onGenerateRoute: isAuthenticated ? AppRouter.onGenerateRoute : null,
        );
      },
    );
  }

  Widget _onboardingGatePage(OnboardingController onboarding) {
    switch (onboarding.status) {
      case OnboardingStatus.required:
      case OnboardingStatus.submitting:
        return const OnboardingPage();
      case OnboardingStatus.error:
        return const OnboardingLoadErrorPage();
      case OnboardingStatus.idle:
      case OnboardingStatus.loading:
      case OnboardingStatus.complete:
        return const _AuthGateLoadingPage();
    }
  }

  String _authenticatedInitialRoute(String requestedRoute) {
    const authenticatedRoutes = {
      AppRoutes.home,
      AppRoutes.birthdays,
      AppRoutes.promotions,
      AppRoutes.tickets,
      AppRoutes.profile,
      AppRoutes.menu,
      AppRoutes.contacts,
      AppRoutes.branchDetails,
      AppRoutes.requests,
      AppRoutes.notifications,
      AppRoutes.myRequests,
      AppRoutes.customerQr,
    };
    return authenticatedRoutes.contains(requestedRoute)
        ? requestedRoute
        : AppRoutes.home;
  }
}

/// What the root shows for a given auth state.
enum AuthGateView { restoring, signIn, app }

/// F-01: the splash covers only the startup session restore. A sign-in that is
/// in progress, cancelled or failed keeps the sign-in screen (which shows its
/// own progress and errors), so no auth outcome can strand the user on the
/// splash.
AuthGateView authGateViewFor(MobileAuthController controller) {
  if (controller.isAuthenticated) {
    return AuthGateView.app;
  }
  return controller.isRestoringSession
      ? AuthGateView.restoring
      : AuthGateView.signIn;
}

/// The profile read that decides onboarding/consent failed: no way into the
/// app, only retry or sign out (FL-UX-02).
@visibleForTesting
class OnboardingLoadErrorPage extends StatelessWidget {
  const OnboardingLoadErrorPage({super.key});

  @override
  Widget build(BuildContext context) {
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  kk
                      ? 'Профильді жүктеу мүмкін болмады. Байланысты тексеріп, қайталаңыз.'
                      : 'Не удалось загрузить профиль. Проверьте соединение и повторите.',
                  key: const ValueKey('onboarding-load-error'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                key: const ValueKey('onboarding-load-retry'),
                onPressed: ServiceRegistry.onboardingController.retry,
                child: Text(kk ? 'Қайталау' : 'Повторить'),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const ValueKey('onboarding-load-logout'),
                onPressed: ServiceRegistry.mobileAuthController.logout,
                child: Text(kk ? 'Аккаунттан шығу' : 'Выйти из аккаунта'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AuthGateLoadingPage extends StatelessWidget {
  const _AuthGateLoadingPage();

  @override
  Widget build(BuildContext context) {
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    return SkSplashView(
      slowHint: kk ? kSecureStorageSlowHintKk : kSecureStorageSlowHintRu,
    );
  }
}

/// Shown after ~8 s of session restore (FL-P1-03: a cold Keystore can take
/// that long). The wait is bounded by the 28 s restore timeout.
const kSecureStorageSlowHintRu = 'Проверяем защищённое хранилище…';
const kSecureStorageSlowHintKk = 'Қорғалған сақтағышты тексеріп жатырмыз…';
