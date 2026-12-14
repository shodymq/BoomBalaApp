import '../../../../core/l10n/app_l10n.dart';
import '../../domain/phone_password_auth.dart';

/// Which screen an error came from. Wrong password, unknown number and
/// social-only accounts are deliberately NOT told apart anywhere.
enum PhoneV2Context { login, register, resume }

/// Neutral, localised text for a failed step. Kazakh strings need native
/// review before store release.
String phoneV2ErrorText(
  AppL10n l,
  PhonePasswordException e,
  PhoneV2Context context, {
  int? secondsLeft,
}) {
  switch (e.code) {
    case 'rate_limited':
      final n = secondsLeft ?? e.retryAfterSeconds;
      return n == null
          ? l.t(
              'Слишком много попыток. Повторите позже.',
              'Әрекет тым көп. Кейінірек қайталаңыз.',
            )
          : l.t(
              'Слишком много попыток. Повторите через $n сек.',
              'Әрекет тым көп. $n сек кейін қайталаңыз.',
            );
    case 'network':
      return l.t(
        'Нет соединения. Введённые данные сохранены.',
        'Байланыс жоқ. Енгізілген деректер сақталды.',
      );
    case 'credential_unavailable':
      if (context == PhoneV2Context.register) {
        return l.t(
          'Не удалось создать аккаунт. Попробуйте войти или восстановить пароль.',
          'Аккаунт құру мүмкін болмады. Кіріп көріңіз немесе құпиясөзді қалпына келтіріңіз.',
        );
      }
      return _wrong(l, context);
    case 'invalid_credentials':
    case 'validation_error':
      return _wrong(l, context);
    case 'session_displaced':
      return l.t(
        'Номер подтвердил другой аккаунт, и этот вход завершён. Войдите по ключу аккаунта и паролю.',
        'Нөмірді басқа аккаунт растады, бұл кіру аяқталды. Аккаунт кілті мен құпиясөз арқылы кіріңіз.',
      );
    case 'reauthentication_required':
    case 'operation_conflict':
      return l.t(
        'Войдите снова, чтобы продолжить.',
        'Жалғастыру үшін қайта кіріңіз.',
      );
    case 'session_storage':
      return l.t(
        'Не удалось безопасно сохранить вход на устройстве. Попробуйте снова.',
        'Кіруді құрылғыда қауіпсіз сақтау мүмкін болмады. Қайталап көріңіз.',
      );
    case 'auth_temporarily_unavailable':
    case 'feature_unavailable':
    case 'bad_response':
    default:
      return l.t(
        'Сервис временно недоступен. Попробуйте позже.',
        'Қызмет уақытша қолжетімсіз. Кейінірек қайталаңыз.',
      );
  }
}

String _wrong(AppL10n l, PhoneV2Context context) {
  switch (context) {
    case PhoneV2Context.resume:
      return l.t(
        'Неверный ключ аккаунта или пароль.',
        'Аккаунт кілті немесе құпиясөз қате.',
      );
    case PhoneV2Context.register:
      return l.t(
        'Проверьте номер и пароль.',
        'Нөмір мен құпиясөзді тексеріңіз.',
      );
    case PhoneV2Context.login:
      return l.t('Неверный номер или пароль.', 'Нөмір немесе құпиясөз қате.');
  }
}
