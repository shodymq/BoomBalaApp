import 'package:flutter/material.dart';

import '../../../../core/l10n/app_l10n.dart';

/// Separate parent / legal-guardian consent for a child's data. It is never
/// combined with the account consent and starts unchecked. The wording is a
/// working text: legal supplies and approves the final copy and the version
/// (`MOBILE_CHILD_CONSENT_VERSION`), see docs/release/LEGAL_FLOW_AUDIT.
class GuardianConsentCheckbox extends StatelessWidget {
  const GuardianConsentCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.errorText,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          key: const ValueKey('guardian-consent'),
          value: value,
          onChanged: (v) => onChanged(v ?? false),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(
            l.t(
              'Я родитель или законный представитель ребёнка и даю согласие на обработку данных ребёнка (имя, дата рождения; пол — по желанию)',
              'Мен баланың ата-анасымын немесе заңды өкілімін және баланың деректерін (аты, туған күні; жынысы — қалауым бойынша) өңдеуге келісім беремін',
            ),
          ),
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(errorText!, style: TextStyle(color: scheme.error)),
          ),
      ],
    );
  }
}
