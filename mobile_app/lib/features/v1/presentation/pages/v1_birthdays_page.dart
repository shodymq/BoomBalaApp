import 'package:flutter/material.dart';

import '../../../../core/design_system/widgets/star_kids_birthday_package_card.dart';
import '../../../birthdays/domain/birthday_package.dart';
import '../../data/v1_data_source.dart';
import '../widgets/v1_state_view.dart';
import 'v1_navigation_arguments.dart';
import 'v1_page_scaffold.dart';

class V1BirthdaysPage extends StatefulWidget {
  const V1BirthdaysPage({super.key, required this.source});

  final V1DataSource source;

  @override
  State<V1BirthdaysPage> createState() => _V1BirthdaysPageState();
}

class _V1BirthdaysPageState extends State<V1BirthdaysPage> {
  late Future<List<BirthdayPackage>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = widget.source.loadBirthdayPackages();
  }

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Праздники',
      body: FutureBuilder<List<BirthdayPackage>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const V1StateView.loading();
          }
          if (snapshot.hasError) {
            return V1StateView.error(onRetry: () => setState(_reload));
          }
          final packages = snapshot.data ?? const <BirthdayPackage>[];
          if (packages.isEmpty) {
            return const V1StateView.empty(message: 'Пакеты пока не добавлены');
          }
          return ListView.separated(
            padding: const EdgeInsets.all(20),
            itemCount: packages.length,
            separatorBuilder: (_, __) => const SizedBox(height: 16),
            itemBuilder: (context, index) {
              final package = packages[index];
              return StarKidsBirthdayPackageCard(
                title: package.name,
                priceLabel: package.priceLabel,
                guestLabel: package.guestLabel,
                description: package.description,
                highlights: package.highlights,
                imagePath: package.imagePath,
                isFeatured: package.isFeatured,
                onTap: () => Navigator.of(context).pushNamed(
                  '/requests',
                  arguments: V1BirthdayRequestArguments(package),
                ),
                // The request goes to the branch the parent chose; the branch screen is one tap away on Home.
                onActionTap: () => Navigator.of(context).pushNamed(
                  '/requests',
                  arguments: V1BirthdayRequestArguments(package),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
