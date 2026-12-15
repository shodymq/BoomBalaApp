import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../account_deletion/presentation/account_deletion_page.dart';
import '../../../auth/domain/auth_state.dart';
import '../../../auth/presentation/controllers/mobile_auth_controller.dart';
import '../../../auth/presentation/phone_v2/phone_password_flow_page.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../../domain/account_security.dart';
import '../controllers/security_center_controller.dart';
import '../security_deps.dart';
import '../security_texts.dart';
import '../widgets/password_reauth_sheet.dart';
import '../widgets/security_widgets.dart';
import '../widgets/sign_in_methods_section.dart';
import 'password_change_page.dart';
import 'phone_change_page.dart';
import 'phone_verification_page.dart';
import 'recovery_codes_page.dart';

/// One page for everything about account security. Thin: every decision lives
/// in [SecurityCenterController], [SecurityDeps] and the section controllers.
/// Each section appears only when the server's capabilities (and the phoneV2
/// config) say the action exists, so with everything off it is just devices,
/// sign-out and deletion.
class SecurityCenterPage extends StatefulWidget {
  const SecurityCenterPage({super.key, required this.deps});
  final SecurityDeps deps;

  @override
  State<SecurityCenterPage> createState() => _SecurityCenterPageState();
}

class _SecurityCenterPageState extends State<SecurityCenterPage> {
  late final SecurityCenterController _c;

  SecurityDeps get _deps => widget.deps;

  @override
  void initState() {
    super.initState();
    _c = SecurityCenterController(
      repository: _deps.security,
      endLocalSession: () => _deps.auth.endSession(SessionEndReason.expired),
    )..addListener(_rebuild);
    _deps.auth.addListener(_rebuild);
    _c.load();
    _deps.auth.refreshKeyUnconfirmed();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _deps.auth.removeListener(_rebuild);
    _c.removeListener(_rebuild);
    _c.dispose();
    super.dispose();
  }

  /// Every password-confirmed operation (new key, password change, phone
  /// change, recovery codes, deletion) needs the server's re-auth switch.
  bool get _reauth => _deps.config.passwordReauthEnabled;

  AuthState? get _state => _deps.auth.session?.authState;

  Future<void> _push(Widget page) async {
    await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => page));
    if (mounted) _c.load();
  }

  Future<void> _reissueKey() async {
    final proof = await showPasswordReauthSheet(
      context,
      repository: _deps.security,
      purpose: ReauthPurpose.handleRotate,
      now: _deps.now,
      title: AppL10n.of(context).t('Новый ключ аккаунта', 'Жаңа аккаунт кілті'),
      explanation: AppL10n.of(context).t(
        'Старый ключ перестанет работать. Подтвердите пароль, и мы покажем новый ключ один раз.',
        'Ескі кілт жұмыс істемейді. Құпиясөзді растаңыз, біз жаңа кілтті бір рет көрсетеміз.',
      ),
    );
    if (proof == null || !mounted) return;
    final handle = await _deps.auth.rotateAccountKey(proof);
    if (!mounted) return;
    if (handle == null) {
      final e = _deps.auth.keyRotationError;
      final l = AppL10n.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e?.code == 'network'
                ? l.t(
                    'Ответ не получен: ключ мог измениться. Выпустите новый ключ ещё раз — прежний мог перестать работать.',
                    'Жауап алынбады: кілт өзгерген болуы мүмкін. Жаңа кілтті қайта шығарыңыз — бұрынғысы жұмыс істемеуі мүмкін.',
                  )
                : securityErrorText(l, e?.code ?? 'unknown'),
          ),
        ),
      );
      return;
    }
    _deps.auth.refreshKeyUnconfirmed();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (ctx) => AccountKeySavePage(
          handle: handle,
          secretScreen: _deps.secretScreen,
          onConfirmed: () {
            _deps.auth.acknowledgeAccountKeySaved();
            Navigator.of(ctx).pop();
          },
          onSignOut: () {
            Navigator.of(ctx).pop();
            _deps.auth.logout();
          },
        ),
      ),
    );
  }

  /// Only what the SERVER sent, and only while it is still ahead of us.
  String? _deadlineText(AppL10n l) =>
      phoneDeadlineText(l, _state, DateTime.now());

  Future<void> _showStoredKey() async {
    final handle = await _deps.auth.readStoredAccountKey();
    if (handle == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (ctx) => AccountKeySavePage(
          handle: handle,
          secretScreen: _deps.secretScreen,
          onConfirmed: () {
            _deps.auth.acknowledgeAccountKeySaved();
            Navigator.of(ctx).pop();
          },
        ),
      ),
    );
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final l = AppL10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: const ValueKey('confirm-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.t('Отмена', 'Бас тарту')),
          ),
          TextButton(
            key: const ValueKey('confirm-ok'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _revoke(DeviceSession s) async {
    final l = AppL10n.of(context);
    final ok = await _confirm(
      s.isCurrent
          ? l.t('Выйти на этом устройстве?', 'Осы құрылғыдан шығу керек пе?')
          : l.t('Завершить этот вход?', 'Осы кіруді аяқтау керек пе?'),
      s.isCurrent
          ? l.t(
              'Вы выйдете из аккаунта на этом устройстве.',
              'Осы құрылғыда аккаунттан шығасыз.',
            )
          : l.t(
              'Это устройство потеряет доступ к аккаунту.',
              'Бұл құрылғы аккаунтқа қолжетімділікті жоғалтады.',
            ),
      l.t('Выйти', 'Шығу'),
    );
    if (ok) await _c.revokeSession(s);
  }

  Future<void> _revokeOthers() async {
    final l = AppL10n.of(context);
    final ok = await _confirm(
      l.t('Выйти на других устройствах?', 'Басқа құрылғылардан шығу керек пе?'),
      l.t(
        'Все остальные входы будут завершены. Это устройство останется в аккаунте.',
        'Қалған барлық кірулер аяқталады. Бұл құрылғы аккаунтта қалады.',
      ),
      l.t('Выйти', 'Шығу'),
    );
    if (!ok || !mounted) return;
    if (_c.snapshot?.hasPassword == true) {
      final proof = await showPasswordReauthSheet(
        context,
        repository: _deps.security,
        purpose: ReauthPurpose.sessionRevoke,
        now: _deps.now,
      );
      if (proof != null) await _c.revokeOthers(proof: proof);
      return;
    }
    if (_deps.clerkStepUps.isEmpty) return;
    final token = await _deps.clerkStepUps.first.request(context);
    if (token.isNotEmpty) await _c.revokeOthers(clerkSessionToken: token);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final c = SKTheme.of(context).colors;
    final state = _state;
    final session = _deps.auth.session;
    final snapshot = _c.snapshot;
    final phoneStatus = state?.phoneStatus;
    return PhoneV2Scaffold(
      title: l.t('Безопасность аккаунта', 'Аккаунт қауіпсіздігі'),
      onBack: () => Navigator.of(context).pop(),
      children: [
        if (_deps.auth.keyUnconfirmed)
          SecuritySectionCard(
            title: l.t('Ключ аккаунта', 'Аккаунт кілті'),
            children: [
              Text(
                key: const ValueKey('sec-key-unconfirmed'),
                l.t(
                  'Вы не подтвердили сохранение ключа. Без ключа и пароля вернуться в аккаунт после выхода или переустановки нельзя.',
                  'Кілтті сақтағаныңызды растамадыңыз. Кілтсіз және құпиясөзсіз шыққаннан немесе қайта орнатқаннан кейін аккаунтқа оралу мүмкін емес.',
                ),
                style: SKTextStyles.body.copyWith(color: c.danger),
              ),
              PhoneV2PrimaryButton(
                key: const ValueKey('sec-key-show'),
                label: l.t('Показать ключ', 'Кілтті көрсету'),
                onPressed: _showStoredKey,
              ),
            ],
          ),
        if (_deadlineText(l) != null)
          SecuritySectionCard(
            title: l.t('Срок подтверждения номера', 'Нөмірді растау мерзімі'),
            children: [
              Text(
                _deadlineText(l)!,
                key: const ValueKey('sec-phone-deadline'),
                style: SKTextStyles.body.copyWith(color: c.textPrimary),
              ),
            ],
          ),
        if (phoneStatus != null &&
            (_deps.config.verificationEnabled || state.canChangePhone))
          SecuritySectionCard(
            title: l.t('Телефон', 'Телефон'),
            children: [
              SecurityNote(switch (phoneStatus) {
                PhoneStatus.verified => l.t(
                    'Номер подтверждён${session?.phone != null ? ': ${session!.phone}' : ''}.',
                    'Нөмір расталды${session?.phone != null ? ': ${session!.phone}' : ''}.',
                  ),
                PhoneStatus.unverified => l.t(
                    'Номер пока не подтверждён. Это не мешает пользоваться аккаунтом.',
                    'Нөмір әлі расталмаған. Бұл аккаунтты пайдалануға кедергі емес.',
                  ),
                _ => l.t('Номер не привязан.', 'Нөмір байланбаған.'),
              }),
              if (state.canVerifyPhone &&
                  _deps.config.verificationEnabled &&
                  phoneStatus != PhoneStatus.verified)
                PhoneV2PrimaryButton(
                  key: const ValueKey('sec-verify-phone'),
                  variant: BBButtonVariant.outline,
                  label: l.t('Подтвердить номер', 'Нөмірді растау'),
                  onPressed: () => _push(PhoneVerificationPage(deps: _deps)),
                ),
              if (state.canChangePhone &&
                  _reauth &&
                  phoneStatus == PhoneStatus.verified)
                PhoneV2PrimaryButton(
                  key: const ValueKey('sec-change-phone'),
                  variant: BBButtonVariant.outline,
                  label: l.t('Изменить номер', 'Нөмірді өзгерту'),
                  onPressed: () => _push(PhoneChangePage(deps: _deps)),
                ),
            ],
          ),
        if (state?.hasPassword == true)
          SecuritySectionCard(
            title: l.t('Пароль и ключ аккаунта', 'Құпиясөз және аккаунт кілті'),
            children: [
              if (state.canChangePassword && _reauth)
                PhoneV2PrimaryButton(
                  key: const ValueKey('sec-change-password'),
                  variant: BBButtonVariant.outline,
                  label: l.t('Сменить пароль', 'Құпиясөзді өзгерту'),
                  onPressed: () => _push(PasswordChangePage(deps: _deps)),
                ),
              if (state.canRotateAccountKey &&
                  _deps.auth.canPhonePassword &&
                  _reauth) ...[
                SecurityNote(
                  l.t(
                    'Ключ аккаунта вместе с паролем возвращает вас в этот же аккаунт. Если ключ потерян и вы вышли из аккаунта, автоматически вернуть доступ нельзя — выпустите новый ключ, пока вы в аккаунте.',
                    'Аккаунт кілті құпиясөзбен бірге сізді осы аккаунтқа қайтарады. Кілт жоғалып, аккаунттан шықсаңыз, қолжетімділікті автоматты түрде қайтару мүмкін емес — аккаунттағы кезде жаңа кілт шығарыңыз.',
                  ),
                ),
                PhoneV2PrimaryButton(
                  key: const ValueKey('sec-reissue-key'),
                  variant: BBButtonVariant.outline,
                  busy: _deps.auth.keyRotationBusy,
                  label: l.t('Выпустить новый ключ', 'Жаңа кілт шығару'),
                  onPressed: _reissueKey,
                ),
              ],
            ],
          ),
        if (snapshot != null &&
            (snapshot.signInMethods.identities.isNotEmpty ||
                _deps.clerkStepUps.isNotEmpty))
          SignInMethodsSection(
            deps: _deps,
            methods: snapshot.signInMethods,
            onChanged: _c.load,
          ),
        if (state.canRotateRecoveryCodes && _reauth && snapshot != null)
          SecuritySectionCard(
            title: l.t('Резервные коды', 'Резервтік кодтар'),
            children: [
              SecurityNote(
                l.t(
                  'Осталось кодов: ${snapshot.recoveryCodes?.remainingCount ?? 0}.',
                  'Қалған кодтар: ${snapshot.recoveryCodes?.remainingCount ?? 0}.',
                ),
              ),
              PhoneV2PrimaryButton(
                key: const ValueKey('sec-recovery-codes'),
                variant: BBButtonVariant.outline,
                label: l.t('Управлять кодами', 'Кодтарды басқару'),
                onPressed: () => _push(
                  RecoveryCodesPage(deps: _deps, info: snapshot.recoveryCodes),
                ),
              ),
            ],
          ),
        if (_c.sessionsState != SecuritySection.unavailable) _devices(l, c),
        SecuritySectionCard(
          title: l.t('Выход и удаление', 'Шығу және жою'),
          children: [
            PhoneV2LinkButton(
              key: const ValueKey('sec-logout'),
              label: l.t('Выйти из аккаунта', 'Аккаунттан шығу'),
              onPressed: () => _deps.auth.logout(),
            ),
            PhoneV2LinkButton(
              key: const ValueKey('sec-delete'),
              label: l.t('Удалить аккаунт', 'Аккаунтты жою'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const AccountDeletionPage()),
              ),
            ),
          ],
        ),
        // One honest banner only; a 404/feature_unavailable is "not offered",
        // not an error, and a sessions failure already shows its own text.
        if (_c.securityState == SecuritySection.error &&
            _c.sessionsState != SecuritySection.error)
          Padding(
            padding: const EdgeInsets.only(bottom: SK.s3),
            child: PhoneV2ErrorText(
              securityErrorText(l, _c.securityError ?? 'network'),
            ),
          ),
      ],
    );
  }

  Widget _devices(AppL10n l, dynamic c) {
    final sessions = _c.sessions;
    return SecuritySectionCard(
      title: l.t('Устройства', 'Құрылғылар'),
      children: [
        switch (_c.sessionsState) {
          SecuritySection.idle ||
          SecuritySection.loading ||
          SecuritySection.unavailable =>
            const Padding(
              padding: EdgeInsets.all(SK.s3),
              child: Center(
                child: CircularProgressIndicator(
                  key: ValueKey('sec-sessions-loading'),
                ),
              ),
            ),
          SecuritySection.error => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PhoneV2ErrorText(
                  securityErrorText(l, _c.sessionsError ?? 'network'),
                ),
                PhoneV2LinkButton(
                  key: const ValueKey('sec-sessions-retry'),
                  label: l.t('Повторить', 'Қайталау'),
                  onPressed: _c.loadSessions,
                ),
              ],
            ),
          SecuritySection.ready when sessions.isEmpty => SecurityNote(
              l.t('Нет активных входов.', 'Белсенді кірулер жоқ.'),
            ),
          SecuritySection.ready => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final s in sessions) _sessionRow(l, c, s),
                if (_state.canRevokeOtherSessions &&
                    sessions.any((s) => !s.isCurrent))
                  PhoneV2LinkButton(
                    key: const ValueKey('sec-revoke-others'),
                    label: l.t(
                      'Выйти на других устройствах',
                      'Басқа құрылғылардан шығу',
                    ),
                    onPressed: _c.acting ? null : _revokeOthers,
                  ),
              ],
            ),
        },
        if (_c.actionError != null)
          PhoneV2ErrorText(securityErrorText(l, _c.actionError!)),
      ],
    );
  }

  Widget _sessionRow(AppL10n l, dynamic c, DeviceSession s) {
    final name = s.label ?? _platformLabel(l, s.platform);
    final used = s.lastUsedAt;
    return Padding(
      key: ValueKey('sec-session-${s.id}'),
      padding: const EdgeInsets.symmetric(vertical: SK.s1),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.isCurrent
                      ? l.t('$name · это устройство', '$name · осы құрылғы')
                      : name,
                  style: SKTextStyles.body.copyWith(color: c.textPrimary),
                ),
                if (used != null)
                  Text(
                    l.t(
                      'Последний вход: ${_date(used)}',
                      'Соңғы кіру: ${_date(used)}',
                    ),
                    style: SKTextStyles.small.copyWith(color: c.textSecondary),
                  ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('sec-session-revoke-${s.id}'),
            tooltip: l.t('Завершить вход', 'Кіруді аяқтау'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: _c.acting ? null : () => _revoke(s),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
    );
  }

  static String _date(DateTime d) {
    final x = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(x.day)}.${two(x.month)}.${x.year}';
  }

  static String _platformLabel(AppL10n l, String? p) => switch (p) {
        'android' => 'Android',
        'ios' => 'iPhone',
        'web' => l.t('Браузер', 'Браузер'),
        _ => l.t('Устройство', 'Құрылғы'),
      };
}

/// Honest hint about the server-declared phone verification deadline; null
/// when the server sent none or it has already passed. No client-side timers.
String? phoneDeadlineText(AppL10n l, AuthState? state, DateTime now) {
  final d = state?.phoneVerificationDeadlineAt;
  if (d == null || state!.phoneStatus == PhoneStatus.verified) return null;
  if (!d.isAfter(now.toUtc())) return null;
  final x = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final date = '${two(x.day)}.${two(x.month)}.${x.year}';
  return l.t(
    'Подтвердите номер до $date, иначе вход по номеру и паролю перестанет работать. Вход по ключу аккаунта и паролю останется.',
    'Нөмірді $date дейін растаңыз, әйтпесе нөмір мен құпиясөз арқылы кіру тоқтайды. Аккаунт кілті мен құпиясөз арқылы кіру сақталады.',
  );
}
