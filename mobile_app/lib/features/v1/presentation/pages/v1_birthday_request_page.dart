import 'package:flutter/material.dart';

import '../../../../core/design_system/widgets/sk_card.dart';
import '../../../birthdays/domain/birthday_package.dart';
import 'v1_page_scaffold.dart';

class V1BirthdayRequestPage extends StatelessWidget {
  const V1BirthdayRequestPage({super.key, required this.package});

  final BirthdayPackage? package;

  @override
  Widget build(BuildContext context) {
    final selectedPackage = package;
    return V1PageScaffold(
      title: 'Заявка на праздник',
      body: selectedPackage == null
          ? const Center(child: Text('Пакет не выбран'))
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SkCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedPackage.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text(selectedPackage.priceLabel),
                      const SizedBox(height: 12),
                      Text(selectedPackage.description),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Это локальный черновик заявки. Отправка в production API появится после согласования контракта.',
                ),
              ],
            ),
    );
  }
}
