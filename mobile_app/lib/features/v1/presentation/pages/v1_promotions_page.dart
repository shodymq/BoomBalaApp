import 'package:flutter/material.dart';

import '../../../../core/design_system/widgets/star_kids_promo_card.dart';
import '../../../promotions/domain/promotion_offer.dart';
import '../../data/v1_fixture_data_source.dart';
import '../widgets/v1_state_view.dart';
import 'v1_page_scaffold.dart';

class V1PromotionsPage extends StatefulWidget {
  const V1PromotionsPage({super.key, required this.source});

  final V1FixtureDataSource source;

  @override
  State<V1PromotionsPage> createState() => _V1PromotionsPageState();
}

class _V1PromotionsPageState extends State<V1PromotionsPage> {
  late Future<List<PromotionOffer>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    _future = widget.source.loadPromotions();
  }

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Акции',
      body: FutureBuilder<List<PromotionOffer>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const V1StateView.loading();
          }
          if (snapshot.hasError) {
            return V1StateView.error(onRetry: () => setState(_reload));
          }
          final promotions = snapshot.data ?? const <PromotionOffer>[];
          if (promotions.isEmpty) {
            return const V1StateView.empty(message: 'Акций пока нет');
          }
          return ListView.separated(
            padding: const EdgeInsets.all(20),
            itemCount: promotions.length,
            separatorBuilder: (_, __) => const SizedBox(height: 16),
            itemBuilder: (context, index) {
              final promotion = promotions[index];
              return StarKidsPromoCard(
                title: promotion.title,
                description: promotion.description,
                imagePath: promotion.imagePath,
                badgeLabel: promotion.badgeLabel,
                actionLabel: promotion.ctaLabel,
                onTap: () =>
                    Navigator.of(context).pushNamed('/branches/select'),
              );
            },
          );
        },
      ),
    );
  }
}
