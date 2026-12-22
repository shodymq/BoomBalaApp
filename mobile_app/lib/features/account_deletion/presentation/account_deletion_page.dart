import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../app/config/app_environment.dart';
import '../../../app/di/service_registry.dart';
import '../../../core/figma/figma_screen.dart';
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
  var _confirming = false;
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
    return FigmaScreen(
      title: l.t('Удаление аккаунта', 'Аккаунтты жою'),
      onBack: () {
        if (_confirming && _phase == _Phase.form) {
          setState(() => _confirming = false);
        } else {
          Navigator.of(context).maybePop();
        }
      },
      body: SafeArea(
        child: _phase == _Phase.done
            ? _done(l)
            : _confirming
                ? _form(l)
                : _intro(l),
      ),
    );
  }

  Widget _intro(AppL10n l) => LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 27, 24, 12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    children: [
                      Image.asset(
                        'assets/images/figma_account_privacy.png',
                        width: 170,
                        height: 170,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(height: 38),
                      Text(
                        l.t('Удалить аккаунт?', 'Аккаунтты жою керек пе?'),
                        textAlign: TextAlign.center,
                        style: figmaText(
                            28,
                            34,
                            figmaIsDark(context)
                                ? figmaDarkHeading
                                : figmaPurple),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        l.t(
                          'Перед удалением необходимо подтвердить личность и ознакомиться с последствиями для данных и билетов.',
                          'Жою алдында жеке басыңызды растап, деректер мен билеттерге әсерін оқып шығыңыз.',
                        ),
                        textAlign: TextAlign.center,
                        style: figmaText(
                            15, 21, figmaColor(context, figmaMuted),
                            weight: 500, nunito: true),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: Column(
                      children: [
                        _DeletionAction(
                          key: const ValueKey('deletion-intro-request'),
                          label: l.t('Запросить удаление', 'Жоюды сұрау'),
                          onPressed: () => setState(() => _confirming = true),
                        ),
                        const SizedBox(height: 16),
                        _DeletionAction(
                          label: l.t('Отмена', 'Бас тарту'),
                          onPressed: () => Navigator.of(context).maybePop(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _done(AppL10n l) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _scheduled
                ? l.t('Удаление запланировано', 'Жою жоспарланды')
                : l.t('Аккаунт удалён', 'Аккаунт жойылды'),
            key: const ValueKey('deletion-done'),
            style: figmaText(
                28, 34, figmaIsDark(context) ? figmaDarkHeading : figmaPurple),
          ),
          const SizedBox(height: 12),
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
            style:
                figmaText(18, 24, figmaColor(context, figmaInk), nunito: true),
          ),
          if (_scheduled)
            for (final b in _scheduledFor)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• ${_blockerText(l, b)}',
                    style: figmaText(15, 21, figmaColor(context, figmaMuted),
                        nunito: true)),
              ),
          if (_appleUnconfirmed) ...[
            const SizedBox(height: 12),
            Text(
              l.t(
                'Мы не смогли подтвердить отзыв доступа «Вход через Apple». Чтобы убрать его самостоятельно: Настройки iPhone → Apple ID → Пароль и безопасность → Вход через Apple → Boom Bala → Прекратить использование.',
                '«Apple арқылы кіру» рұқсатының қайтарылғанын растай алмадық. Өзіңіз алып тастау үшін: iPhone Параметрлері → Apple ID → Құпиясөз және қауіпсіздік → Apple арқылы кіру → Boom Bala → Қолдануды тоқтату.',
              ),
              key: const ValueKey('deletion-apple-note'),
              style: figmaText(15, 21, figmaColor(context, figmaMuted),
                  nunito: true),
            ),
          ],
          if (_identityPending && !_scheduled) ...[
            const SizedBox(height: 12),
            Text(
              l.t(
                'Удаление входа через Google/Apple завершится автоматически; повторный вход с этим аккаунтом пока недоступен.',
                'Google/Apple арқылы кіруді жою автоматты түрде аяқталады; бұл аккаунтпен қайта кіру әзірге қолжетімсіз.',
              ),
              style: figmaText(15, 21, figmaColor(context, figmaMuted),
                  nunito: true),
            ),
          ],
          const SizedBox(height: 24),
          _DeletionAction(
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

  Widget _form(AppL10n l) {
    const danger = Color(0xffb3261e);
    final working = _phase == _Phase.working;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          l.t(
            'Это действие нельзя отменить.',
            'Бұл әрекетті қайтару мүмкін емес.',
          ),
          style: figmaText(18, 24, figmaColor(context, figmaInk)),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: figmaSurface(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xffd9ccf5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.t('Будет удалено', 'Жойылады'),
                  style: figmaText(18, 24, figmaColor(context, figmaInk))),
              const SizedBox(height: 8),
              Text(
                l.t(
                  '• имя, телефон, e-mail, фото\n• дети и их даты рождения\n• данные в заявках на праздник и обращениях\n• токены push-уведомлений, все входы на всех устройствах'
                      '${AppEnvironment.socialAuthEnabled ? '\n• вход через Google/Apple в Boom Bala' : ''}',
                  '• аты, телефоны, e-mail, фото\n• балалар және олардың туған күндері\n• мерекеге өтінімдер мен өтініштердегі деректер\n• push-хабарландыру токендері, барлық құрылғылардағы кірулер'
                      '${AppEnvironment.socialAuthEnabled ? '\n• Boom Bala-ға Google/Apple арқылы кіру' : ''}',
                ),
                style: figmaText(15, 21, figmaColor(context, figmaMuted),
                    nunito: true),
              ),
              const SizedBox(height: 12),
              Text(
                l.t(
                  'Сохраняется без вашего имени и контактов',
                  'Атыңызсыз және байланыс деректеріңізсіз сақталады',
                ),
                style: figmaText(18, 24, figmaColor(context, figmaInk)),
              ),
              const SizedBox(height: 8),
              Text(
                l.t(
                  '• записи об оплатах, билетах и посещениях (бухгалтерский и правовой учёт)\n• история бонусов',
                  '• төлемдер, билеттер және келулер жазбалары (бухгалтерлік және құқықтық есеп)\n• бонустар тарихы',
                ),
                style: figmaText(15, 21, figmaColor(context, figmaMuted),
                    nunito: true),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        CheckboxListTile(
          key: const ValueKey('deletion-understood'),
          activeColor: figmaPurple,
          checkColor: Colors.white,
          side: const BorderSide(color: Color(0xff8a3cff), width: 2),
          checkboxShape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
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
            style: figmaText(15, 21, figmaColor(context, figmaMuted),
                nunito: true),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          l.t(
            'Чтобы подтвердить, что это вы, войдите ещё раз тем же способом.',
            'Бұл сіз екеніңізді растау үшін сол әдіспен қайта кіріңіз.',
          ),
          style:
              figmaText(15, 21, figmaColor(context, figmaMuted), nunito: true),
        ),
        const SizedBox(height: 12),
        if (_error != null) ...[
          Text(
            _error!,
            key: const ValueKey('deletion-error'),
            style: figmaText(15, 21, danger, nunito: true),
          ),
          for (final b in _blockers)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• ${_blockerText(l, b)}',
                  style: figmaText(15, 21, figmaColor(context, figmaMuted),
                      nunito: true)),
            ),
          const SizedBox(height: 12),
        ],
        if (_config == _ConfigState.loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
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
            style: figmaText(15, 21, danger, nunito: true),
          ),
          const SizedBox(height: 12),
          _DeletionAction(
            key: const ValueKey('deletion-config-retry'),
            label: l.t('Повторить', 'Қайталау'),
            onPressed: _loadConfig,
          ),
        ] else ...[
          if (_hasPassword) ...[
            _DeletionAction(
              key: const ValueKey('deletion-password'),
              label: l.t('Подтвердить паролем', 'Құпиясөзбен растау'),
              onPressed: (_understood && !working) ? _runPassword : null,
            ),
            if (_hasPhone || _hasProvider) const SizedBox(height: 12),
          ],
          if (_hasPhone) ...[
            _DeletionAction(
              key: const ValueKey('deletion-phone'),
              label: l.t(
                'Подтвердить кодом WhatsApp',
                'WhatsApp коды арқылы растау',
              ),
              onPressed: (_understood && !working) ? _runPhone : null,
            ),
            if (_hasProvider) const SizedBox(height: 12),
          ],
          if (_hasProvider)
            _DeletionAction(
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
            const SizedBox(height: 12),
            _DeletionAction(
              key: const ValueKey('deletion-apple'),
              label: l.t('Подтвердить через Apple', 'Apple арқылы растау'),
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
            padding: EdgeInsets.only(top: 16),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }
}

class _DeletionAction extends StatelessWidget {
  const _DeletionAction(
      {super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints:
            const BoxConstraints(minWidth: double.infinity, minHeight: 54),
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
            backgroundColor: figmaSurface(context),
            foregroundColor: figmaColor(context, figmaInk),
            side: const BorderSide(color: Color(0xffd9ccf5), width: 1.5),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            textStyle:
                figmaText(17, 22, figmaColor(context, figmaInk), weight: 500),
          ),
          onPressed: onPressed,
          child: Text(label),
        ),
      );
}
