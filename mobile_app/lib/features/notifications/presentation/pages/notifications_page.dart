import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/router/nested_navigation.dart';
import '../../../../core/figma/figma_failure_state.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../news/domain/news_item.dart';
import '../../../news/presentation/widgets/news_image_resolver.dart';
import '../../../news/domain/news_repository.dart';
import '../../../news/presentation/models/news_details_page_args.dart';
import '../../domain/app_notification.dart';
import '../../domain/notification_destination.dart';
import '../controllers/notification_history_controller.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, this.controller});

  final NotificationHistoryController? controller;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late final NotificationHistoryController _controller;
  late final bool _ownsController;
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ??
        NotificationHistoryController(
          repository: ServiceRegistry.notificationHistoryRepository,
          pageSize: 10,
        );
    _scrollController = ScrollController()..addListener(_handleScroll);
    unawaited(_controller.bootstrap());
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    return FigmaScreen(
      title: l.t('Уведомления', 'Хабарландырулар'),
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? figmaDarkBackground
          : figmaBackground,
      onBack: () => popNestedOrHome(context),
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final items = _controller.items;
          if (_controller.isLoading && items.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (items.isEmpty) {
            final error =
                _controller.errorMessage != null || _controller.isOffline;
            if (error) {
              return FigmaFailureState(
                offline: _controller.isOffline,
                onRetry: _controller.forceRefresh,
                onSupport: () =>
                    Navigator.of(context).pushNamed(AppRoutes.contacts),
              );
            }
            return FigmaScreenEmptyNotifications(
              onAction: () =>
                  Navigator.of(context).pushReplacementNamed(AppRoutes.home),
            );
          }
          return RefreshIndicator(
            onRefresh: _controller.forceRefresh,
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              children: [
                if (_controller.isOffline || _controller.errorMessage != null)
                  FigmaRow(
                      title: _controller.isOffline
                          ? l.t('Нет соединения', 'Байланыс жоқ')
                          : _controller.errorMessage!,
                      onTap: _controller.forceRefresh),
                for (final item in items)
                  _NotificationCard(
                      item: item,
                      onTap: item.destination == null
                          ? null
                          : () => _openNotification(item)),
                if (_controller.isLoadingMore)
                  const Center(child: CircularProgressIndicator()),
              ],
            ),
          );
        },
      ),
    );
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) {
      return;
    }

    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 320) {
      unawaited(_controller.loadMore());
    }
  }

  void _openNotification(AppNotification item) {
    final destination = item.destination;
    if (destination == null) {
      return;
    }
    final newsId = item.newsId?.trim() ?? '';
    final destinationId = destination.entityId?.trim() ?? newsId;
    if (destination.type == NotificationDestinationType.newsDetail &&
        destinationId.isNotEmpty) {
      unawaited(
        ServiceRegistry.newsRepository.trackNewsEvent(
          newsId: destinationId,
          eventType: NewsEventType.click,
        ),
      );
    }
    Navigator.of(context).pushNamed(
      destination.routeName,
      arguments: destination.type == NotificationDestinationType.newsDetail
          ? NewsDetailsPageArgs(
              newsId: destinationId,
              initialItem: NewsItem(
                id: destinationId,
                title: item.title,
                imageUrl: item.imageUrl ?? '',
                description: item.description,
                createdAt: item.createdAt,
              ),
            )
          : destination.arguments,
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.item, this.onTap});

  final AppNotification item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final date = item.createdAt.toLocal();
    final dateLabel =
        '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
    final typeLabel = switch (item.type) {
      NotificationType.news => l.t('Новость', 'Жаңалық'),
      NotificationType.promo => l.t('Промо', 'Акция'),
      NotificationType.system =>
        l.t('Системное уведомление', 'Жүйелік хабарландыру'),
    };
    final imageUrl = resolveNewsImageUrl(item.imageUrl ?? '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: figmaSurface(context),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (imageUrl.isNotEmpty)
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.network(imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dateLabel,
                        style: figmaText(
                            13, 18, figmaColor(context, figmaMuted),
                            nunito: true)),
                    Text(typeLabel,
                        style: figmaText(
                            13, 18, figmaColor(context, figmaMuted),
                            nunito: true)),
                    const SizedBox(height: 8),
                    Text(item.title,
                        style: figmaText(18, 24, figmaColor(context, figmaInk),
                            nunito: true)),
                    if (item.description?.trim().isNotEmpty ?? false) ...[
                      const SizedBox(height: 8),
                      Text(item.description!.trim(),
                          style: figmaText(
                              15, 21, figmaColor(context, figmaMuted),
                              nunito: true)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FigmaScreenEmptyNotifications extends StatelessWidget {
  const FigmaScreenEmptyNotifications({super.key, required this.onAction});

  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            child: Column(
              children: [
                Image.asset('assets/images/figma_notifications.png',
                    height: 240, excludeFromSemantics: true),
                const SizedBox(height: 20),
                Text(l.t('Пока ничего нового', 'Әзірге жаңалық жоқ'),
                    textAlign: TextAlign.center,
                    style: figmaText(28, 34,
                        figmaIsDark(context) ? figmaDarkHeading : figmaPurple)),
                const SizedBox(height: 20),
                Text(
                    l.t('Здесь появятся новости и напоминания.',
                        'Жаңалықтар мен еске салулар осында шығады.'),
                    textAlign: TextAlign.center,
                    style: figmaText(16, 22, figmaColor(context, figmaMuted),
                        weight: 400)),
              ],
            ),
          ),
        ),
        FigmaFooter(
            floating: true,
            label: l.t('На главную', 'Басты бетке'),
            purple: true,
            onPressed: onAction),
      ],
    );
  }
}
