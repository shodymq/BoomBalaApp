import 'package:flutter/material.dart';

import '../../../../core/design_system/widgets/sk_card.dart';
import '../../data/v1_fixture_data_source.dart';
import '../widgets/v1_state_view.dart';
import 'v1_page_scaffold.dart';

class V1ProfilePage extends StatefulWidget {
  const V1ProfilePage({super.key, required this.source});

  final V1FixtureDataSource source;

  @override
  State<V1ProfilePage> createState() => _V1ProfilePageState();
}

class _V1ProfilePageState extends State<V1ProfilePage> {
  late Future<V1ProfileFixture?> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = widget.source.loadProfile();
  }

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Профиль',
      body: FutureBuilder<V1ProfileFixture?>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const V1StateView.loading();
          }
          if (snapshot.hasError) {
            return V1StateView.error(onRetry: () => setState(_reload));
          }
          final profile = snapshot.data;
          if (profile == null) {
            return const V1StateView.empty(message: 'Профиль пока не заполнен');
          }
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              SkCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(profile.name,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 12),
                    Text(profile.phone),
                    const SizedBox(height: 8),
                    Text(profile.branchLabel),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text('Здесь будут ваши данные и настройки семьи.'),
            ],
          );
        },
      ),
    );
  }
}
