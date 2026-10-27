import '../../../core/utils/result.dart';
import '../../children/domain/child.dart';
import '../../children/domain/children_repository.dart';
import '../../news/domain/news_item.dart';
import '../../news/domain/news_repository.dart';
import '../../promotions/domain/promotion_offer.dart';
import '../../promotions/domain/promotion_repository.dart';
import '../../request_history/domain/request_history_item.dart';
import '../../request_history/domain/request_history_repository.dart';
import '../../tickets/domain/issued_ticket.dart';
import '../../tickets/domain/issued_ticket_repository.dart';
import 'v1_home_model.dart';

/// Loads every home block from the existing repositories, each on its own. A block that throws becomes a failed block; the
/// others still load. Nothing here invents a value.
class V1HomeLoader {
  const V1HomeLoader({
    required this.tickets,
    required this.requests,
    required this.children,
    required this.news,
    required this.promotions,
    required this.selectedBranchId,
  });

  final IssuedTicketRepository tickets;
  final RequestHistoryRepository requests;
  final ChildrenRepository children;
  final NewsRepository news;
  final PromotionRepository promotions;

  /// The branch the parent chose (SelectedBranchController), read at load time. Offers belong to that branch.
  final String Function() selectedBranchId;

  Future<V1HomeSnapshot> load() async {
    final results = await Future.wait<Object>([
      _block(() => tickets.listIssuedTickets()),
      _block(() async {
        final result = await requests.fetchMyRequests();
        if (result is RequestHistoryFetchSuccess) return result.items;
        if (result is RequestHistoryFetchUnauthenticated) return <RequestHistoryItem>[];
        throw StateError('requests');
      }),
      _block(() async {
        final result = await children.fetchChildren();
        if (result is Success<List<Child>>) return result.data;
        throw StateError('children');
      }),
      _block(() => news.listPromotedNews(limit: 5, offset: 0)),
      _block(() async {
        final branchId = selectedBranchId();
        if (branchId.isEmpty) return <PromotionOffer>[];
        return promotions.listPromotions(branchId);
      }),
    ]);
    return V1HomeSnapshot(
      tickets: results[0] as V1Block<List<IssuedTicket>>,
      requests: results[1] as V1Block<List<RequestHistoryItem>>,
      children: results[2] as V1Block<List<Child>>,
      news: results[3] as V1Block<List<NewsItem>>,
      promotions: results[4] as V1Block<List<PromotionOffer>>,
    );
  }

  /// Any failure of one block (network, parse, contract) is that block's failure only.
  static Future<V1Block<T>> _block<T>(Future<T> Function() load) async {
    try {
      return V1Block<T>.loaded(await load());
    } catch (_) {
      return V1Block<T>.failed();
    }
  }
}
