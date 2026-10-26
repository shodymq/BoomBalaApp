import 'package:flutter/material.dart';

import '../../../../core/design_system/widgets/sk_card.dart';
import '../../../../core/design_system/widgets/star_kids_promo_card.dart';
import '../../../../core/design_system/widgets/star_kids_section_header.dart';
import '../../data/v1_fixture_data_source.dart';
import '../widgets/v1_state_view.dart';
import 'v1_page_scaffold.dart';

class V1HomePage extends StatefulWidget {
  const V1HomePage({super.key, required this.source});

  final V1FixtureDataSource source;

  @override
  State<V1HomePage> createState() => _V1HomePageState();
}

class _V1HomePageState extends State<V1HomePage> {
  late Future<V1HomeFixture> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = widget.source.loadHome();
  }

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Boom Bala',
      body: FutureBuilder<V1HomeFixture>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const V1StateView.loading();
          }
          if (snapshot.hasError) {
            return V1StateView.error(onRetry: () => setState(_reload));
          }

          final data = snapshot.data;
          if (data == null ||
              (data.events.isEmpty &&
                  data.promotions.isEmpty &&
                  data.upcomingRequest == null)) {
            return const V1StateView.empty(
              message: 'Актуальных мероприятий и заявок пока нет',
            );
          }

          return _HomeContent(data: data);
        },
      ),
    );
  }
}

class _HomeContent extends StatelessWidget {
  const _HomeContent({required this.data});

  final V1HomeFixture data;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text(
          'Семейные планы на сегодня',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
            'Мероприятия, акции и ваши ближайшие заявки — в одном месте.'),
        if (data.upcomingRequest != null) ...[
          const SizedBox(height: 20),
          _UpcomingRequestCard(request: data.upcomingRequest!),
        ],
        if (data.events.isNotEmpty) ...[
          const SizedBox(height: 28),
          const StarKidsSectionHeader(title: 'Актуальные мероприятия'),
          const SizedBox(height: 12),
          ...data.events.map(
            (event) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: StarKidsPromoCard(
                title: event.title,
                description: event.description,
                imagePath: event.imagePath,
                badgeLabel: event.badgeLabel,
                actionLabel: 'Смотреть акции',
                onTap: () => Navigator.of(context).pushNamed('/promotions'),
              ),
            ),
          ),
        ],
        if (data.promotions.isNotEmpty) ...[
          const SizedBox(height: 12),
          const StarKidsSectionHeader(title: 'Акции для семьи'),
          const SizedBox(height: 12),
          ...data.promotions.map(
            (promotion) => Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: StarKidsPromoCard(
                title: promotion.title,
                description: promotion.description,
                imagePath: promotion.imagePath,
                badgeLabel: promotion.badgeLabel,
                actionLabel: promotion.ctaLabel,
                onTap: () =>
                    Navigator.of(context).pushNamed('/branches/select'),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _UpcomingRequestCard extends StatelessWidget {
  const _UpcomingRequestCard({required this.request});

  final V1BirthdayRequestSummary request;

  @override
  Widget build(BuildContext context) {
    return SkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ближайшая заявка',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('${request.childName} · ${request.packageName}'),
          const SizedBox(height: 4),
          Text('${request.requestedDate} · ${request.status}'),
        ],
      ),
    );
  }
}
