import '../../../core/l10n/app_l10n.dart';

/// Neutral, localised text for a failed security step. Never reveals which
/// part was wrong, never names the account's methods. Kazakh strings need
/// native review before store release.
String securityErrorText(AppL10n l, String code, {int? secondsLeft}) {
  switch (code) {
    case 'rate_limited':
      return secondsLeft == null || secondsLeft <= 0
          ? l.t(
              'Слишком много попыток. Повторите позже.',
              'Әрекет тым көп. Кейінірек қайталаңыз.',
            )
          : l.t(
              'Слишком много попыток. Повторите через $secondsLeft сек.',
              'Әрекет тым көп. $secondsLeft сек кейін қайталаңыз.',
            );
    case 'network':
      return l.t(
        'Нет соединения. Результат неизвестен — проверьте состояние и повторите вручную.',
        'Байланыс жоқ. Нәтиже белгісіз — жағдайды тексеріп, қолмен қайталаңыз.',
      );
    case 'invalid_credentials':
      return l.t(
        'Пароль не подошёл. Проверьте и попробуйте снова.',
        'Құпиясөз сәйкес келмеді. Тексеріп, қайталаңыз.',
      );
    case 'validation_error':
      return l.t(
        'Проверьте введённые данные.',
        'Енгізген деректерді тексеріңіз.',
      );
    case 'challenge_expired':
      return l.t(
        'Код устарел. Запросите новый.',
        'Кодтың мерзімі өтті. Жаңасын сұраңыз.',
      );
    case 'invalid_or_expired_proof':
    case 'reauth_required':
      return l.t('Подтвердите пароль ещё раз.', 'Құпиясөзді қайта растаңыз.');
    case 'operation_conflict':
      return l.t(
        'Не удалось завершить действие. Проверьте состояние аккаунта и повторите.',
        'Әрекетті аяқтау мүмкін болмады. Аккаунт күйін тексеріп, қайталаңыз.',
      );
    case 'session_storage':
      return l.t(
        'Не удалось безопасно сохранить вход на устройстве. Попробуйте снова.',
        'Кіруді құрылғыда қауіпсіз сақтау мүмкін болмады. Қайталап көріңіз.',
      );
    case 'unauthorized':
    case 'session_displaced':
    case 'not_signed_in':
      return l.t(
        'Вход завершён. Войдите снова.',
        'Кіру аяқталды. Қайта кіріңіз.',
      );
    case 'identity_belongs_to_other_account':
      return l.t(
        'Этот способ входа уже открывает другой аккаунт Boom Bala. Аккаунты не объединяются.',
        'Бұл кіру тәсілі басқа Boom Bala аккаунтын ашады. Аккаунттар біріктірілмейді.',
      );
    case 'last_sign_in_method':
      return l.t(
        'Это последний способ входа. Сначала добавьте другой, иначе вы потеряете доступ.',
        'Бұл соңғы кіру тәсілі. Алдымен басқасын қосыңыз, әйтпесе қолжетімділікті жоғалтасыз.',
      );
    case 'sign_in_method_removal_pending':
      return l.t(
        'Отвязка уже выполняется. Подождите и проверьте список.',
        'Ажырату орындалып жатыр. Күтіп, тізімді тексеріңіз.',
      );
    case 'reauthentication_failed':
      return l.t('Подтвердите вход заново.', 'Кіруді қайта растаңыз.');
    case 'phone_claim_required':
    case 'phone_conflict':
      return l.t(
        'Этот номер нельзя подтвердить для текущего аккаунта.',
        'Бұл нөмірді ағымдағы аккаунт үшін растау мүмкін емес.',
      );
    case 'phone_verification_required':
      return l.t(
        'Сначала подтвердите номер телефона.',
        'Алдымен телефон нөмірін растаңыз.',
      );
    case 'independent_recovery_required':
      return l.t(
        'Нужно дополнительное подтверждение, что это ваш аккаунт.',
        'Бұл сіздің аккаунтыңыз екенін қосымша растау қажет.',
      );
    case 'capability_unavailable':
    case 'feature_unavailable':
      return l.t(
        'Сейчас это действие недоступно.',
        'Қазір бұл әрекет қолжетімсіз.',
      );
    case 'auth_temporarily_unavailable':
    case 'bad_response':
    default:
      return l.t(
        'Сервис временно недоступен. Попробуйте позже.',
        'Қызмет уақытша қолжетімсіз. Кейінірек қайталаңыз.',
      );
  }
}

/// Honest line shown when the answer to a recovery-code rotation was lost.
String rotationLostText(AppL10n l) => l.t(
      'Ответ не получен: предыдущий набор кодов мог быть отозван. Проверьте состояние и выпустите новый набор.',
      'Жауап алынбады: алдыңғы код жинағы жойылған болуы мүмкін. Күйді тексеріп, жаңа жинақ шығарыңыз.',
    );
