import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../app/config/app_environment.dart';
import '../../../app/di/service_registry.dart';
import '../../../app/router/nested_navigation.dart';
import '../../../core/design_system/sk_design_tokens.dart';
import '../../../core/design_system/sk_theme.dart';
import '../../../core/design_system/widgets/glass_app_bar.dart';
import '../../../core/design_system/widgets/glass_card.dart';
import '../../../core/design_system/widgets/primary_button.dart';
import '../../../core/l10n/app_l10n.dart';
import '../../auth/data/apple_clerk_session_token_requester.dart';
import '../../auth/domain/phone_auth.dart';
import '../../auth/presentation/widgets/phone_otp_panel.dart';
import '../../auth/data/google_clerk_session_token_requester.dart';
import '../../auth/presentation/controllers/mobile_auth_controller.dart';
import '../../auth/data/google_sign_in_gateway.dart';
import '../../security/domain/account_security.dart';
import '../../security/presentation/widgets/password_reauth_sheet.dart';
import '../domain/account_deletion_repository.dart';

typedef SessionTokenRequest = Future<String> Function(BuildContext context);

/// In-app account deletion. Steps: read what happens, tick the confirmation,
/// then re-confirm identity with a NEW sign-in at the provider. Only that
/// fresh sign-in makes the server erase anything.
/// Apple re-authentication (and with it Apple token revocation) is offered
/// only on iOS builds where Sign in with Apple is enabled. Test builds keep it
/// off, so the revocation flow stays closed until it is cleared for use.
bool appleReauthAvailable({
  required TargetPlatform platform,
  required bool appleSignInEnabled,
}) =>
    appleSignInEnabled && platform == TargetPlatform.iOS;

class AccountDeletionPage extends StatefulWidget {
  const AccountDeletionPage({
    super.key,
    this.repository,
    this.requestGoogleToken,
    this.requestAppleToken,
    this.takeAppleAuthorizationCode,
    this.appleAvailable,
    this.phoneAccountRepository,
    this.hasPhoneIdentity,
    this.hasProviderIdentity,
    this.requestPasswordProof,
    this.passwordAvailable,
    this.authController,
    this.passwordFlowWired,
  });

  final AccountDeletionRepository? repository;
  final SessionTokenRequest? requestGoogleToken;
  final SessionTokenRequest? requestAppleToken;

  /// Tests only; defaults to the native Apple requester's code.
  final String? Function()? takeAppleAuthorizationCode;
  final bool? appleAvailable;
  final PhoneAccountRepository? phoneAccountRepository;

  /// Test overrides; by default read from the signed-in session.
  final bool? hasPhoneIdentity;
  final bool? hasProviderIdentity;

  /// Auth V2: asks for the password and returns a one-time proof (purpose
  /// `account_deletion`), or null when cancelled. Defaults to the shared sheet.
  final Future<ReauthProof?> Function(BuildContext context)?
      requestPasswordProof;

  /// Test override; by default from the signed-in session's capabilities.
  final bool? passwordAvailable;

  /// Tests only: the auth controller and whether the V2 password flow is
  /// wired (flag on and repositories present). Default to the real wiring.
  final MobileAuthController? authController;
  final bool? passwordFlowWired;

  @override
  State<AccountDeletionPage> createState() => _AccountDeletionPageState();
}

enum _Phase { form, working, done }

/// The server's V2 switches are global and are not persisted, so after a cold
/// start (session restored from storage, sign-in screen never shown) they are
/// still the fail-closed default until read again.
enum _ConfigState { ready, loading, failed }

class _AccountDeletionPageState extends State<AccountDeletionPage> {
  final _google = NativeGoogleClerkSessionTokenRequester();
  final _apple = NativeAppleClerkSessionTokenRequester();
  var _understood = false;
  var _phase = _Phase.form;
  String? _error;
  List<AccountDeletionBlocker> _blockers = const [];
  var _identityPending = false;
  var _scheduled = false;
  var _appleUnconfirmed = false;
  List<AccountDeletionBlocker> _scheduledFor = const [];
  var _config = _ConfigState.ready;

  @override
  void initState() {
    super.initState();
    if (_needsConfigLoad) _loadConfig();
  }

  /// A password account whose V2 switches were not read in this process.
  /// Without the read it would be offered only Google/Apple, which it cannot
  /// use (FL-UX-01).
  MobileAuthController get _auth =>
      widget.authController ?? ServiceRegistry.mobileAuthController;

  bool get _passwordFlowWired =>
      widget.passwordFlowWired ??
      (AppEnvironment.phonePasswordV2Enabled &&
          ServiceRegistry.accountSecurityRepository != null);

  bool get _needsConfigLoad {
    if (widget.passwordAvailable != null) return false;
    if (!_passwordFlowWired) return false;
    final auth = _auth;
    final state = auth.session?.authState;
    return state != null &&
        state.hasPassword &&
        state.canDeleteWithPassword &&
        !auth.phoneV2Config.passwordReauthEnabled;
  }

  Future<void> _loadConfig() async {
    setState(() => _config = _ConfigState.loading);
    final auth = _auth;
    await auth.loadPhoneV2Config();
    if (!mounted) return;
    setState(() {
      _config = auth.phonePasswordError != null
          ? _ConfigState.failed
          : _ConfigState.ready;
    });
  }

  AccountDeletionRepository get _repo =>
      widget.repository ?? ServiceRegistry.accountDeletionRepository;

  PhoneAccountRepository get _phoneAccount =>
      widget.phoneAccountRepository ?? ServiceRegistry.phoneAccountRepository;

  bool get _hasPhone {
    final override = widget.hasPhoneIdentity;
    if (override != null) return override;
    if (!AppEnvironment.whatsappOtpEnabled) return false;
    final session = _auth.session;
    return (session?.phone ?? session?.user?.phone)?.isNotEmpty == true;
  }

  /// A Google/Apple identity can re-confirm. A phone-only account (no e-mail)
  /// cannot, so it must use the WhatsApp code instead.
  bool get _hasProvider {
    final override = widget.hasProviderIdentity;
    if (override != null) return override;
    final session = _auth.session;
    final email = session?.email ?? session?.user?.email;
    return email?.isNotEmpty == true || (!_hasPhone && !_hasPassword);
  }

  /// Third branch: the account has a V2 password and the server says it can
  /// confirm deletion with it. Never requires a verified phone.
  bool get _hasPassword {
    final override = widget.passwordAvailable;
    if (override != null) return override;
    if (!_passwordFlowWired) return false;
    final state = _auth.session?.authState;
    // Password confirmation needs the server's password re-auth switch too.
    return state != null &&
        state.hasPassword &&
        state.canDeleteWithPassword &&
        _auth.phoneV2Config.passwordReauthEnabled;
  }

  Future<void> _runPassword() async {
    if (!_understood || _phase == _Phase.working) return;
    final l = AppL10n.of(context);
    final request = widget.requestPasswordProof ??
        (ctx) => showPasswordReauthSheet(
              ctx,
              repository: ServiceRegistry.accountSecurityRepository!,
              purpose: ReauthPurpose.accountDeletion,
              title: l.t('Подтвердите удаление', 'Жоюды растаңыз'),
              explanation: l.t(
                'Введите пароль, чтобы подтвердить, что это вы. Это последний шаг.',
                'Бұл сіз екеніңізді растау үшін құпиясөзді енгізіңіз. Бұл соңғы қадам.',
              ),
            );
    final proof = await request(context);
    if (proof == null || !mounted) return;
    setState(() {
      _phase = _Phase.working;
      _error = null;
      _blockers = const [];
    });
    try {
      final outcome = await _repo.deleteAccountWithPassword(proof);
      if (!mounted) return;
      setState(() {
        _phase = _Phase.done;
        _identityPending = outcome.identityDeletionPending;
        _scheduled = outcome.scheduled;
        _scheduledFor = outcome.blockers;
        _appleUnconfirmed = outcome.appleRevocationUnconfirmed;
      });
    } on AccountDeletionException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.form;
        _error = e.message;
        _blockers = e.blockers;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.form;
        _error = 'Не удалось подтвердить личность. Попробуйте снова.';
      });
    }
  }

  Future<void> _runPhone() async {
    if (!_understood || _phase == _Phase.working) return;
    final l = AppL10n.of(context);
    setState(() => _error = null);
    await showPhoneOtpSheet(
      context,
      title: l.t('Подтверждение кодом', 'Кодпен растау'),
      askPhone: false,
      submitLabel: l.t('Удалить аккаунт', 'Аккаунтты жою'),
      requestCode: (_, locale) =>
          _phoneAccount.requestReauthCode(locale: locale),
      verifyCode: (challenge, code) async {
        try {
          final outcome = await _repo.deleteAccountWithPhoneCode(
            verificationId: challenge.verificationId,
            code: code,
          );
          if (!mounted) return;
          setState(() {
            _phase = _Phase.done;
            _identityPending = outcome.identityDeletionPending;
            _scheduled = outcome.scheduled;
            _scheduledFor = outcome.blockers;
            _appleUnconfirmed = outcome.appleRevocationUnconfirmed;
          });
        } on AccountDeletionException catch (e) {
          if (e.reauthenticationFailed) {
            throw const PhoneAuthException('reauthentication_failed');
          }
          if (!mounted) return;
          setState(() {
            _error = e.message;
            _blockers = e.blockers;
          });
        }
      },
    );
  }

  bool get _showApple =>
      widget.appleAvailable ??
      appleReauthAvailable(
        platform: defaultTargetPlatform,
        appleSignInEnabled: AppEnvironment.appleSignInEnabled,
      );

  Future<void> _run(
    SessionTokenRequest request, {
    String? Function()? takeAppleCode,
  }) async {
    if (!_understood || _phase == _Phase.working) return;
    setState(() {
      _phase = _Phase.working;
      _error = null;
      _blockers = const [];
    });
    try {
      final token = (await request(context)).trim();
      if (token.isEmpty) {
        throw const AccountDeletionException(
          'Не удалось подтвердить личность. Попробуйте снова.',
          reauthenticationFailed: true,
        );
      }
      final outcome = await _repo.deleteAccount(
        token,
        appleAuthorizationCode: takeAppleCode?.call(),
      );
      if (!mounted) return;
      setState(() {
        _phase = _Phase.done;
        _identityPending = outcome.identityDeletionPending;
        _scheduled = outcome.scheduled;
        _scheduledFor = outcome.blockers;
        _appleUnconfirmed = outcome.appleRevocationUnconfirmed;
      });
    } on AccountDeletionException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.form;
        _error = e.message;
        _blockers = e.blockers;
      });
    } on GoogleAuthCancelledException {
      if (mounted) setState(() => _phase = _Phase.form);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.form;
        if (e.code != AuthorizationErrorCode.canceled) {
          _error = 'Не удалось подтвердить личность через Apple.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.form;
        _error = 'Не удалось подтвердить личность. Попробуйте снова.';
      });
    }
  }

  String _blockerText(AppL10n l, AccountDeletionBlocker b) => switch (b) {
        AccountDeletionBlocker.validTicket => l.t(
            'Есть действующий билет. Используйте его или обратитесь в центр.',
            'Жарамды билет бар. Оны пайдаланыңыз немесе орталыққа хабарласыңыз.',
          ),
        AccountDeletionBlocker.activePass => l.t(
            'Есть действующий абонемент.',
            'Жарамды абонемент бар.',
          ),
        AccountDeletionBlocker.paymentInProgress => l.t(
            'Есть незавершённый платёж.',
            'Аяқталмаған төлем бар.',
          ),
        AccountDeletionBlocker.visitInProgress => l.t(
            'Сейчас идёт посещение.',
            'Қазір қонақ болу жүріп жатыр.',
          ),
        AccountDeletionBlocker.confirmedBirthday => l.t(
            'Есть подтверждённый день рождения. Обратитесь к менеджеру.',
            'Расталған туған күн бар. Менеджерге хабарласыңыз.',
          ),
      };

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: GlassAppBar(
        leading: const NestedBackButton(),
        title: Text(
          l.t('Удаление аккаунта', 'Аккаунтты жою'),
          style: text.titleLarge,
        ),
      ),
      body: SafeArea(
        child: _phase == _Phase.done ? _done(l, text) : _form(l, text),
      ),
    );
  }

  Widget _done(AppL10n l, TextTheme text) {
    return Padding(
      padding: const EdgeInsets.all(SKSpacing.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _scheduled
                ? l.t('Удаление запланировано', 'Жою жоспарланды')
                : l.t('Аккаунт удалён', 'Аккаунт жойылды'),
            key: const ValueKey('deletion-done'),
            style: text.headlineMedium,
          ),
          const SizedBox(height: SKSpacing.x3),
          Text(
            _scheduled
                ? l.t(
                    'Мы приняли запрос. Пока есть незавершённые обязательства, аккаунт остаётся доступным, чтобы вы могли ими воспользоваться; новые заявки и покупки не принимаются. Аккаунт будет удалён автоматически, когда они закончатся. Лишние данные (push-токены) уже удалены.',
                    'Сұраныс қабылданды. Аяқталмаған міндеттемелер болғанша аккаунт қолжетімді болады; жаңа өтінімдер мен сатып алулар қабылданбайды. Олар аяқталғанда аккаунт автоматты түрде жойылады. Артық деректер (push-токендер) жойылды.',
                  )
                : l.t(
                    'Ваши персональные данные удалены, все сессии завершены. Данные об оплатах и посещениях сохраняются без вашего имени и контактов.',
                    'Жеке деректеріңіз жойылды, барлық сессиялар аяқталды. Төлемдер мен келулер туралы деректер атыңызсыз және байланыс деректеріңізсіз сақталады.',
                  ),
            style: text.bodyLarge,
          ),
          if (_scheduled)
            for (final b in _scheduledFor)
              Padding(
                padding: const EdgeInsets.only(top: SKSpacing.x1),
                child: Text('• ${_blockerText(l, b)}', style: text.bodyMedium),
              ),
          if (_appleUnconfirmed) ...[
            const SizedBox(height: SKSpacing.x3),
            Text(
              l.t(
                'Мы не смогли подтвердить отзыв доступа «Вход через Apple». Чтобы убрать его самостоятельно: Настройки iPhone → Apple ID → Пароль и безопасность → Вход через Apple → Boom Bala → Прекратить использование.',
                '«Apple арқылы кіру» рұқсатының қайтарылғанын растай алмадық. Өзіңіз алып тастау үшін: iPhone Параметрлері → Apple ID → Құпиясөз және қауіпсіздік → Apple арқылы кіру → Boom Bala → Қолдануды тоқтату.',
              ),
              key: const ValueKey('deletion-apple-note'),
              style: text.bodyMedium,
            ),
          ],
          if (_identityPending && !_scheduled) ...[
            const SizedBox(height: SKSpacing.x3),
            Text(
              l.t(
                'Удаление входа через Google/Apple завершится автоматически; повторный вход с этим аккаунтом пока недоступен.',
                'Google/Apple арқылы кіруді жою автоматты түрде аяқталады; бұл аккаунтпен қайта кіру әзірге қолжетімсіз.',
              ),
              style: text.bodyMedium,
            ),
          ],
          const Spacer(),
          PrimaryButton(
            label: l.t('Готово', 'Дайын'),
            onPressed: () async {
              final nav = Navigator.of(context);
              if (!_scheduled) await _repo.completeLocalCleanup();
              nav.popUntil((route) => route.isFirst);
            },
          ),
        ],
      ),
    );
  }

  Widget _form(AppL10n l, TextTheme text) {
    final danger = SKTheme.of(context).colors.danger;
    final working = _phase == _Phase.working;
    return ListView(
      padding: const EdgeInsets.all(SKSpacing.x5),
      children: [
        Text(
          l.t(
            'Это действие нельзя отменить.',
            'Бұл әрекетті қайтару мүмкін емес.',
          ),
          style: text.titleLarge,
        ),
        const SizedBox(height: SKSpacing.x4),
        SolidCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('Будет удалено', 'Жойылады'), style: text.titleMedium),
              const SizedBox(height: SKSpacing.x2),
              Text(
                l.t(
                  [
                    '• имя, телефон, e-mail, фото',
                    if (AppEnvironment.familyEnabled)
                      '• дети и их даты рождения',
                    if (AppEnvironment.requestFormsEnabled)
                      '• данные в заявках на праздник и обращениях',
                    '• токены push-уведомлений, все входы на всех устройствах',
                    if (AppEnvironment.socialAuthEnabled)
                      '• вход через Google/Apple в Boom Bala',
                  ].join('\n'),
                  [
                    '• аты, телефоны, e-mail, фото',
                    if (AppEnvironment.familyEnabled)
                      '• балалар және олардың туған күндері',
                    if (AppEnvironment.requestFormsEnabled)
                      '• мерекеге өтінімдер мен өтініштердегі деректер',
                    '• push-хабарландыру токендері, барлық құрылғылардағы кірулер',
                    if (AppEnvironment.socialAuthEnabled)
                      '• Boom Bala-ға Google/Apple арқылы кіру',
                  ].join('\n'),
                ),
                style: text.bodyMedium,
              ),
              const SizedBox(height: SKSpacing.x3),
              Text(
                l.t(
                  'Сохраняется без вашего имени и контактов',
                  'Атыңызсыз және байланыс деректеріңізсіз сақталады',
                ),
                style: text.titleMedium,
              ),
              const SizedBox(height: SKSpacing.x2),
              Text(
                l.t(
                  '• записи об оплатах, билетах и посещениях (бухгалтерский и правовой учёт)'
                      '${AppEnvironment.loyaltyVisible ? '\n• история бонусов' : ''}',
                  '• төлемдер, билеттер және келулер жазбалары (бухгалтерлік және құқықтық есеп)'
                      '${AppEnvironment.loyaltyVisible ? '\n• бонустар тарихы' : ''}',
                ),
                style: text.bodyMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: SKSpacing.x4),
        CheckboxListTile(
          key: const ValueKey('deletion-understood'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _understood,
          onChanged:
              working ? null : (v) => setState(() => _understood = v ?? false),
          title: Text(
            l.t(
              'Я понимаю, что аккаунт и данные будут удалены безвозвратно.',
              'Аккаунт пен деректер қайтарымсыз жойылатынын түсінемін.',
            ),
            style: text.bodyMedium,
          ),
        ),
        const SizedBox(height: SKSpacing.x2),
        Text(
          l.t(
            'Чтобы подтвердить, что это вы, войдите ещё раз тем же способом.',
            'Бұл сіз екеніңізді растау үшін сол әдіспен қайта кіріңіз.',
          ),
          style: text.bodyMedium,
        ),
        const SizedBox(height: SKSpacing.x3),
        if (_error != null) ...[
          Text(
            _error!,
            key: const ValueKey('deletion-error'),
            style: text.bodyMedium?.copyWith(color: danger),
          ),
          for (final b in _blockers)
            Padding(
              padding: const EdgeInsets.only(top: SKSpacing.x1),
              child: Text('• ${_blockerText(l, b)}', style: text.bodyMedium),
            ),
          const SizedBox(height: SKSpacing.x3),
        ],
        if (_config == _ConfigState.loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: SKSpacing.x4),
            child: Center(
              child: CircularProgressIndicator(
                key: ValueKey('deletion-config-loading'),
              ),
            ),
          )
        else if (_config == _ConfigState.failed) ...[
          Text(
            l.t(
              'Не удалось проверить способ подтверждения. Проверьте соединение и повторите.',
              'Растау әдісін тексеру мүмкін болмады. Байланысты тексеріп, қайталаңыз.',
            ),
            key: const ValueKey('deletion-config-error'),
            style: text.bodyMedium?.copyWith(color: danger),
          ),
          const SizedBox(height: SKSpacing.x3),
          SecondaryButton(
            key: const ValueKey('deletion-config-retry'),
            label: l.t('Повторить', 'Қайталау'),
            fullWidth: true,
            onPressed: _loadConfig,
          ),
        ] else ...[
          if (_hasPassword) ...[
            PrimaryButton(
              key: const ValueKey('deletion-password'),
              label: l.t('Подтвердить паролем', 'Құпиясөзбен растау'),
              onPressed: (_understood && !working) ? _runPassword : null,
            ),
            if (_hasPhone || _hasProvider) const SizedBox(height: SKSpacing.x3),
          ],
          if (_hasPhone) ...[
            PrimaryButton(
              key: const ValueKey('deletion-phone'),
              label: l.t(
                'Подтвердить кодом WhatsApp',
                'WhatsApp коды арқылы растау',
              ),
              onPressed: (_understood && !working) ? _runPhone : null,
            ),
            if (_hasProvider) const SizedBox(height: SKSpacing.x3),
          ],
          if (_hasProvider)
            PrimaryButton(
              key: const ValueKey('deletion-google'),
              label: l.t('Подтвердить через Google', 'Google арқылы растау'),
              onPressed: (_understood && !working)
                  ? () => _run(
                        widget.requestGoogleToken ??
                            (ctx) => _google.request(ctx),
                      )
                  : null,
            ),
          if (_hasProvider && _showApple) ...[
            const SizedBox(height: SKSpacing.x3),
            SecondaryButton(
              key: const ValueKey('deletion-apple'),
              label: l.t('Подтвердить через Apple', 'Apple арқылы растау'),
              fullWidth: true,
              onPressed: (_understood && !working)
                  ? () => _run(
                        widget.requestAppleToken ??
                            (ctx) => _apple.request(ctx),
                        takeAppleCode: widget.takeAppleAuthorizationCode ??
                            _apple.takeAuthorizationCode,
                      )
                  : null,
            ),
          ],
        ],
        if (working)
          const Padding(
            padding: EdgeInsets.only(top: SKSpacing.x4),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }
}
