import 'package:flutter/material.dart';
import 'package:star_kids_mobile/core/figma/figma_screen.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/figma_birthday.dart';
import 'package:star_kids_mobile/features/branches/presentation/pages/figma_branch_selection.dart';
import 'package:star_kids_mobile/features/promotions/presentation/pages/figma_promotions.dart';
import 'package:star_kids_mobile/features/tickets/presentation/sheets/figma_ticket_prices.dart';

import 'local_birthday_fixture.dart';
import 'local_discovery_fixture.dart';

void main() => runApp(const LocalDiscoveryPreview());

class LocalDiscoveryPreview extends StatelessWidget {
  const LocalDiscoveryPreview({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'AuthRubik'),
        home: Builder(
          builder: (context) {
            void message(String text) {
              showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(text),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Закрыть'),
                    ),
                  ],
                ),
              );
            }

            void open(Widget Function(BuildContext) page) {
              Navigator.of(context)
                  .push<void>(MaterialPageRoute(builder: page));
            }

            return Scaffold(
              appBar: AppBar(title: const Text('Локальный просмотр')),
              body: ListView(
                children: [
                  ListTile(
                    title: const Text('Филиалы'),
                    onTap: () => open((page) => FigmaBranchSelection(
                          branches: const [branch],
                          selectedId: branch.id,
                          onBack: () => Navigator.of(page).pop(),
                          onSelect: (_) => Navigator.of(page).pop(),
                          onMap: (_) => message('Карта отключена в просмотре'),
                        )),
                  ),
                  ListTile(
                    title: const Text('Цены на посещение'),
                    onTap: () => open((page) => FigmaTicketPrices(
                          config: prices,
                          onBack: () => Navigator.of(page).pop(),
                          onConditions: () => message('Оплата на кассе'),
                        )),
                  ),
                  ListTile(
                    title: const Text('Праздники'),
                    onTap: () => open((page) {
                      void detail(BirthdayPackage package) {
                        open((context) => FigmaBirthdayDetail(
                              package: package,
                              onBack: () => Navigator.of(context).pop(),
                              onContinue: () =>
                                  message('Заявка отключена в просмотре'),
                            ));
                      }

                      void packages([String? id]) {
                        open((context) => FigmaBirthdayPackages(
                              packages: previewPackages,
                              initialId: id,
                              onBack: () => Navigator.of(context).pop(),
                              onDetails: detail,
                              onContinue: (_) =>
                                  message('Заявка отключена в просмотре'),
                            ));
                      }

                      return FigmaBirthdayOverview(
                        packages: previewPackages,
                        footer: FigmaTabBar(
                            current: 'gift',
                            onChanged: (_) => Navigator.of(page).pop()),
                        onPackages: packages,
                        onPackage: (package) => packages(package.id),
                      );
                    }),
                  ),
                  ListTile(
                    title: const Text('Акции'),
                    onTap: () => open((page) => FigmaScreen(
                          title: 'Акции',
                          footer: FigmaTabBar(
                            current: 'home',
                            onChanged: (_) => Navigator.of(page).pop(),
                          ),
                          body: ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              for (final entry in offers.asMap().entries) ...[
                                FigmaPromoCard(
                                  offer: entry.value,
                                  index: entry.key,
                                  onTap: () =>
                                      open((detail) => FigmaPromotionDetail(
                                            offer: entry.value,
                                            onBack: () =>
                                                Navigator.of(detail).pop(),
                                            onAction: () => message(
                                                'Заявка отключена в просмотре'),
                                          )),
                                ),
                                const SizedBox(height: 12),
                              ],
                            ],
                          ),
                        )),
                  ),
                ],
              ),
            );
          },
        ),
      );
}
