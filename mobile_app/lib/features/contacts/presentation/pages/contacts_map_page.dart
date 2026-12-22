import '../../../../core/figma/figma_entries.dart';
import 'package:flutter/material.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/router/nested_navigation.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/external_link_service.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../content/domain/public_content_block.dart';
import '../../../requests/domain/request_type.dart';
import '../../../requests/presentation/models/request_page_args.dart';
import '../../domain/branch_contact_links.dart';

class ContactsMapPage extends StatelessWidget {
  const ContactsMapPage({super.key});

  Future<_ContactsScreenData> _load(String branchId) async {
    final branchFuture = ServiceRegistry.branchRepository.getBranch(branchId);
    final contactsFuture = ServiceRegistry.contactLinksRepository
        .getForBranch(branchId)
        .then<BranchContactLinks?>((value) => value)
        .catchError((_) => null);
    final contentFuture = ServiceRegistry.publicContentRepository
        .listContentBlocks(surface: 'contacts')
        .catchError((_) => const <PublicContentBlock>[]);
    final branch = await branchFuture;
    final contacts = await contactsFuture ??
        BranchContactLinks(
          branchId: branch.id,
          address: branch.address,
          phone: branch.phone,
          whatsAppPhone: branch.whatsAppPhone,
          mapUrl: '',
          routeLabel: '',
        );
    final content = await contentFuture;
    ServiceRegistry.selectedBranchController.syncSelectedBranch(branch);
    return _ContactsScreenData(branch, contacts, content);
  }

  Future<void> _openLink(
      BuildContext context, Future<bool> Function() open) async {
    final success = await open();
    if (context.mounted && !success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Не удалось открыть ссылку. Попробуйте позже.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: ServiceRegistry.selectedBranchController,
        builder: (context, _) {
          final branch =
              ServiceRegistry.selectedBranchController.selectedBranch;
          return StableFutureBuilder<_ContactsScreenData>(
            cacheKey: branch.id,
            futureFactory: () => _load(branch.id),
            builder: (context, snapshot) {
              final l = AppL10n.of(context);
              final data = snapshot.data;
              final contacts = data?.contacts;
              bool has(String? value) => value?.trim().isNotEmpty == true;
              void manager() {
                if (AppEnvironment.requestFormsEnabled && data != null) {
                  Navigator.of(context).pushNamed(AppRoutes.requests,
                      arguments: RequestPageArgs(
                        initialType: RequestType.contact,
                        initialContactContextLabel:
                            'Филиал: ${data.branch.name}',
                        initialContactMessage:
                            'Интересует филиал ${data.branch.name}. Нужна помощь по маршруту, формату визита или свободным датам.',
                      ));
                } else if (has(contacts?.whatsAppPhone)) {
                  _openLink(
                      context,
                      () => ExternalLinkService.openWhatsApp(
                          contacts!.whatsAppPhone));
                }
              }

              if (snapshot.connectionState == ConnectionState.waiting) {
                return FigmaScreen(
                    title: l.t('Поддержка', 'Қолдау'),
                    onBack: () => popNestedOrHome(context),
                    body: const Center(child: CircularProgressIndicator()));
              }
              if (data == null) {
                return FigmaScreen(
                    title: l.t('Поддержка', 'Қолдау'),
                    onBack: () => popNestedOrHome(context),
                    body: Center(
                        child: TextButton(
                            onPressed: () => Navigator.of(context)
                                .pushNamed(AppRoutes.branchSelection),
                            child: Text(
                                l.t('Сменить филиал', 'Филиалды өзгерту')))));
              }
              return FigmaContactsView(
                branch: data.branch,
                contacts: data.contacts,
                content: data.content,
                onBack: () => popNestedOrHome(context),
                onDetails: () =>
                    Navigator.of(context).pushNamed(AppRoutes.branchDetails),
                onCall: has(data.contacts.phone)
                    ? () => _openLink(
                        context,
                        () =>
                            ExternalLinkService.openPhone(data.contacts.phone))
                    : null,
                onWhatsApp: has(data.contacts.whatsAppPhone)
                    ? () => _openLink(
                        context,
                        () => ExternalLinkService.openWhatsApp(
                            data.contacts.whatsAppPhone))
                    : null,
                onMap: has(data.contacts.mapUrl)
                    ? () => _openLink(context,
                        () => ExternalLinkService.openMap(data.contacts.mapUrl))
                    : null,
                onManager: AppEnvironment.requestFormsEnabled ||
                        has(contacts?.whatsAppPhone)
                    ? manager
                    : null,
              );
            },
          );
        },
      );
}

class FigmaContactsView extends StatelessWidget {
  const FigmaContactsView({
    super.key,
    required this.branch,
    required this.contacts,
    required this.onBack,
    required this.onDetails,
    this.content = const [],
    this.onCall,
    this.onWhatsApp,
    this.onMap,
    this.onManager,
  });

  final BranchOption branch;
  final BranchContactLinks contacts;
  final List<PublicContentBlock> content;
  final VoidCallback onBack;
  final VoidCallback onDetails;
  final VoidCallback? onCall;
  final VoidCallback? onWhatsApp;
  final VoidCallback? onMap;
  final VoidCallback? onManager;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    bool has(String? value) => value?.trim().isNotEmpty == true;
    return FigmaScreen(
      title: l.t('Поддержка', 'Қолдау'),
      onBack: onBack,
      footer: onManager == null
          ? null
          : FigmaFooter(
              floating: true,
              label: l.t('Связаться с менеджером', 'Менеджермен байланысу'),
              purple: true,
              onPressed: onManager),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
        children: [
          Image.asset('assets/images/figma_profile_support.png',
              height: 180, excludeFromSemantics: true),
          const SizedBox(height: 12),
          Text(l.t('Всегда на связи', 'Әрдайым байланыстамыз'),
              style: figmaText(24, 30, figmaColor(context, figmaInk))),
          const SizedBox(height: 12),
          Text(has(contacts.address) ? contacts.address : branch.address,
              style: figmaText(15, 21, figmaColor(context, figmaMuted),
                  weight: 500, nunito: true)),
          if (has(branch.workingHours))
            Text(branch.workingHours,
                style: figmaText(15, 21, figmaColor(context, figmaMuted),
                    weight: 500, nunito: true)),
          const SizedBox(height: 36),
          if (onWhatsApp != null)
            FigmaRow(
                title: l.t('WhatsApp и звонки', 'WhatsApp және қоңыраулар'),
                subtitle: contacts.whatsAppPhone,
                onTap: onWhatsApp),
          if (onCall != null)
            FigmaRow(
                title: l.t('Звонок', 'Қоңырау'),
                subtitle: contacts.phone,
                onTap: onCall),
          FigmaRow(
              title: l.t('Информация о парке', 'Парк туралы ақпарат'),
              subtitle: l.t(
                  'Адрес и правила посещения', 'Мекенжай және келу ережелері'),
              onTap: onDetails),
          if (FigmaEntries.maybeOf(context)?.onFaq != null)
            FigmaRow(
                title: l.t('Вопросы и ответы', 'Сұрақтар мен жауаптар'),
                subtitle: l.t('Цены, правила, как добраться',
                    'Бағалар, ережелер, қалай жету'),
                onTap: FigmaEntries.maybeOf(context)!.onFaq),
          if (FigmaEntries.maybeOf(context)?.onAttractions != null)
            FigmaRow(
                title: l.t('Аттракционы', 'Аттракциондар'),
                subtitle: l.t('Ограничения по росту и возрасту',
                    'Бой мен жас шектеулері'),
                onTap: FigmaEntries.maybeOf(context)!.onAttractions),
          if (FigmaEntries.maybeOf(context)?.onMenu != null)
            FigmaRow(
                title: l.t('Меню кафе', 'Кафе мәзірі'),
                subtitle: l.t('Категории и цены', 'Санаттар мен бағалар'),
                onTap: FigmaEntries.maybeOf(context)!.onMenu),
          if (onMap != null)
            FigmaRow(
                title: l.t('Построить маршрут', 'Бағыт құру'),
                subtitle: contacts.routeLabel,
                onTap: onMap),
          for (final hint in [contacts.parkingHint, contacts.arrivalHint])
            if (has(hint))
              Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(hint!,
                      style: figmaText(16, 22, figmaColor(context, figmaMuted),
                          weight: 400))),
          for (final block in content) ...[
            Text(block.title,
                style: figmaText(20, 26, figmaColor(context, figmaInk))),
            Text(block.body,
                style: figmaText(16, 22, figmaColor(context, figmaMuted),
                    weight: 400)),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}

class _ContactsScreenData {
  const _ContactsScreenData(this.branch, this.contacts, this.content);

  final BranchOption branch;
  final BranchContactLinks contacts;
  final List<PublicContentBlock> content;
}
