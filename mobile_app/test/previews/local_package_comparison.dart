import 'package:flutter/material.dart';
import 'package:star_kids_mobile/core/figma/figma_screen.dart';
import 'package:star_kids_mobile/core/l10n/app_l10n.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/figma_birthday.dart';

import 'local_birthday_fixture.dart';

class LocalPackageComparison extends StatefulWidget {
  const LocalPackageComparison({
    super.key,
    required this.packages,
    required this.onBack,
    required this.onDetails,
    required this.onContinue,
    this.initialId,
  });

  final List<BirthdayPackage> packages;
  final String? initialId;
  final VoidCallback onBack;
  final ValueChanged<BirthdayPackage> onDetails;
  final ValueChanged<BirthdayPackage>? onContinue;

  @override
  State<LocalPackageComparison> createState() => _LocalPackageComparisonState();
}

class _LocalPackageComparisonState extends State<LocalPackageComparison> {
  bool _weekend = false;

  String _price(BirthdayPackage package) {
    final prices = previewPackagePrices[package.id];
    if (prices == null) return package.priceLabel;
    return previewTenge(_weekend ? prices.weekend : prices.weekday);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return FigmaBirthdayPackages(
      packages: widget.packages,
      initialId: widget.initialId,
      onBack: widget.onBack,
      onDetails: widget.onDetails,
      onContinue: widget.onContinue,
      displayPrice: _price,
      priceNote: _weekend
          ? l10n.t('Цены для выходных. Торт не входит.',
              'Демалыс күндерінің бағасы. Торт кірмейді.')
          : l10n.t('Цены для будних дней. Торт не входит.',
              'Жұмыс күндерінің бағасы. Торт кірмейді.'),
      headerBottom: Row(
        children: [
          for (final weekend in [false, true]) ...[
            if (weekend) const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                button: true,
                selected: _weekend == weekend,
                child: GestureDetector(
                  onTap: () => setState(() => _weekend = weekend),
                  child: Container(
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _weekend == weekend ? null : figmaSurface(context),
                      gradient: _weekend == weekend
                          ? const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xff6a35c8), Color(0xff481b94)],
                            )
                          : null,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Color(
                              _weekend == weekend ? 0x4d481b94 : 0x14481b94),
                          offset: Offset(0, _weekend == weekend ? 6 : 4),
                          blurRadius: _weekend == weekend ? 14 : 12,
                          spreadRadius: -2,
                        ),
                      ],
                    ),
                    child: Text(
                      weekend
                          ? l10n.t('Выходные', 'Демалыс күндері')
                          : l10n.t('Будни', 'Жұмыс күндері'),
                      style: figmaText(
                          14,
                          20,
                          _weekend == weekend
                              ? Colors.white
                              : figmaColor(context, figmaInk),
                          nunito: true),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
