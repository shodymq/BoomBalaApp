import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/figma_root_navigation.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/utils/result.dart';
import '../../../passes/domain/pass.dart';
import '../../../passes/domain/pass_repository.dart';
import '../../../passes/presentation/pages/pass_detail_page.dart';
import '../../../passes/presentation/sheets/pass_purchase_flow_sheet.dart';
import '../../data/api_issued_ticket_repository.dart';
import '../../domain/issued_ticket.dart';
import '../../domain/issued_ticket_repository.dart';
import '../models/tickets_page_args.dart';
import '../ticket_sales.dart';
import 'ticket_detail_page.dart';

class TicketsPage extends StatefulWidget {
  const TicketsPage({
    super.key,
    this.repository,
    this.passRepository,
    this.branchId,
    this.onOpenPrices,
    this.initialSection = TicketsSection.tickets,
  });
  final IssuedTicketRepository? repository;
  final PassRepository? passRepository;
  final String? branchId;
  final VoidCallback? onOpenPrices;
  final TicketsSection initialSection;
  @override
  State<TicketsPage> createState() => _TicketsPageState();
}

class _TicketsPageState extends State<TicketsPage> {
  late final IssuedTicketRepository _repository =
      widget.repository ?? ServiceRegistry.issuedTicketRepository;
  late final PassRepository _passRepository =
      widget.passRepository ?? ServiceRegistry.passRepository;
  late TicketsSection _section = widget.initialSection;
  List<IssuedTicket> _tickets = const [];
  List<CustomerPass> _passes = const [];
  List<PassPlan> _plans = const [];
  bool _history = false;
  bool _ticketsLoading = true;
  bool _passesLoading = false;
  bool _passesLoaded = false;
  String? _ticketsError;
  String? _passesError;
  String? _plansError;

  @override
  void initState() {
    super.initState();
    _loadTickets();
    if (_section == TicketsSection.passes) _loadPasses();
  }

  Future<void> _loadTickets() async {
    setState(() {
      _ticketsLoading = true;
      _ticketsError = null;
    });
    try {
      final tickets = List<IssuedTicket>.of(
        await _repository.listIssuedTickets(),
      )..sort(_compareTickets);
      if (mounted) {
        setState(() {
          _tickets = tickets;
          _ticketsLoading = false;
        });
      }
    } on IssuedTicketApiException catch (error) {
      if (mounted) {
        setState(() {
          _ticketsLoading = false;
          _ticketsError = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _ticketsLoading = false;
          _ticketsError = 'Не удалось загрузить билеты. Попробуйте еще раз.';
        });
      }
    }
  }

  Future<void> _loadPasses() async {
    setState(() {
      _passesLoading = true;
      _passesError = null;
      _plansError = null;
    });
    final results = await Future.wait([
      _passRepository.listPasses(),
      _passRepository.listPlans(
        branchId: widget.branchId ??
            ServiceRegistry.selectedBranchController.selectedBranch.id,
      ),
    ]);
    if (!mounted) return;
    final passesResult = results[0] as Result<List<CustomerPass>>;
    final plansResult = results[1] as Result<List<PassPlan>>;
    if (passesResult is Failure<List<CustomerPass>>) {
      setState(() {
        _passesLoading = false;
        _passesLoaded = true;
        _passesError = passesResult.message;
      });
      return;
    }
    setState(() {
      _passes = _sortPasses((passesResult as Success<List<CustomerPass>>).data);
      if (plansResult is Success<List<PassPlan>>) {
        _plans = plansResult.data;
        _plansError = null;
      } else {
        _plans = const [];
        _plansError = (plansResult as Failure<List<PassPlan>>).message;
      }
      _passesLoading = false;
      _passesLoaded = true;
      _passesError = null;
    });
  }

  Future<void> _selectSection(TicketsSection section) async {
    if (_section == section) return;
    setState(() => _section = section);
    if (section == TicketsSection.passes && !_passesLoaded) await _loadPasses();
  }

  Future<void> _openPurchase() async {
    if (widget.onOpenPrices != null) {
      widget.onOpenPrices!();
      return;
    }
    final completed = await TicketSales.open(context);
    if (mounted && completed) await _loadTickets();
  }

  Future<void> _openPassPurchase() async {
    if (!TicketSales.online) return; // V1: no pass checkout, even if called
    final completed = await showPassPurchaseFlowSheet(
      context,
      repository: _passRepository,
    );
    if (mounted && completed) await _loadPasses();
  }

  Future<void> _openTicket(IssuedTicket ticket) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TicketDetailPage(
          ticketId: ticket.ticketId,
          initialTicket: ticket,
          repository: _repository,
        ),
      ),
    );
    if (mounted) await _loadTickets();
  }

  Future<void> _openPass(CustomerPass pass) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PassDetailPage(
          passId: pass.id,
          initialPass: pass,
          repository: _passRepository,
        ),
      ),
    );
    if (mounted) await _loadPasses();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final passes = _section == TicketsSection.passes;
    return FigmaScreen(
      titleTop: 57,
      title: passes
          ? l.t('Абонементы', 'Абонементтер')
          : _history
              ? l.t('История посещений', 'Қатысу тарихы')
              : l.t('Мои билеты', 'Менің билеттерім'),
      onBack: passes
          ? () => _selectSection(TicketsSection.tickets)
          : _history
              ? () => setState(() => _history = false)
              : null,
      footer: passes || _history
          ? null
          : const FigmaRootNavigation(current: 'ticket'),
      body: Column(
        children: [
          if (!passes && !_history)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
              child: Transform.translate(
                offset: const Offset(0, -7),
                child: Row(
                  children: [
                    Expanded(
                        child: _TicketTab(
                      label: l.t('Активные', 'Белсенді'),
                      selected: true,
                      onTap: null,
                    )),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _TicketTab(
                      label: l.t('История', 'Тарих'),
                      selected: false,
                      onTap: () => setState(() => _history = true),
                    )),
                  ],
                ),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: passes ? _loadPasses : _loadTickets,
              child: passes ? _passesBody(context) : _ticketsBody(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ticketsBody(BuildContext context) {
    final l = AppL10n.of(context);
    final visible =
        _tickets.where((ticket) => ticket.isIssued != _history).toList();
    if (_ticketsLoading && _tickets.isEmpty) return _loadingList();
    if (_ticketsError != null && _tickets.isEmpty) {
      return _stateList(_TicketState(
        title: l.t('Не удалось загрузить билеты', 'Билеттер жүктелмеді'),
        description: _ticketsError!,
        actionLabel: l.t('Повторить', 'Қайталау'),
        onAction: _loadTickets,
      ));
    }
    if (visible.isEmpty) {
      return LayoutBuilder(builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 32, 0, 9),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _TicketState(
                    art: _history
                        ? 'assets/images/figma_history_empty.png'
                        : 'assets/images/figma_ticket_empty.png',
                    title: _history
                        ? l.t('Пока нет посещений', 'Әзірге келулер жоқ')
                        : TicketSales.online
                            ? l.t('У вас пока нет билетов',
                                'Сізде әзірге билет жоқ')
                            : l.t('Пока нет билетов', 'Әзірге билеттер жоқ'),
                    description: _history
                        ? l.t('Здесь будут ваши прошлые визиты.',
                            'Мұнда бұрынғы келулеріңіз көрсетіледі.')
                        : TicketSales.online
                            ? l.t('Здесь будут ваши билеты и пропуска.',
                                'Мұнда билеттеріңіз бен рұқсаттарыңыз болады.')
                            : l.t(
                                'Здесь будут ваши билеты и пропуска.\nБилеты продаются на кассе центра.',
                                'Мұнда билеттеріңіз бен рұқсаттарыңыз болады.\nБилеттер орталықтың кассасында сатылады.'),
                  ),
                  Column(
                    children: [
                      if (!_history) ...[
                        TextButton(
                          onPressed: () =>
                              _selectSection(TicketsSection.passes),
                          child: Text(l.t('Абонементы', 'Абонементтер')),
                        ),
                        const SizedBox(height: 8),
                      ],
                      FigmaFooter(
                        floating: true,
                        purple: true,
                        bottomPadding: 0,
                        label: _history
                            ? l.t('Посмотреть парк', 'Паркті көру')
                            : TicketSales.online
                                ? TicketSales.ctaLabel(context)
                                : l.t('Посмотреть цены', 'Бағаларды көру'),
                        onPressed: _history
                            ? () => Navigator.of(context)
                                .pushReplacementNamed(AppRoutes.home)
                            : _openPurchase,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      });
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        for (final ticket in visible)
          _TicketCard(
            title: ticket.title,
            status: l.t(ticket.statusLabels.$1, ticket.statusLabels.$2),
            number: ticket.ticketNumber,
            details: [ticket.branchName, _formatTicketDate(ticket.visitDate)],
            action: l.t('Открыть билет', 'Билетті ашу'),
            onTap: () => _openTicket(ticket),
          ),
        if (!_history) ...[
          TextButton(
            onPressed: () => _selectSection(TicketsSection.passes),
            child: Text(l.t('Абонементы', 'Абонементтер')),
          ),
          if (TicketSales.online)
            FigmaFooter(
              floating: true,
              label: TicketSales.ctaLabel(context, another: true),
              onPressed: _openPurchase,
            ),
        ],
      ],
    );
  }

  Widget _passesBody(BuildContext context) {
    final l = AppL10n.of(context);
    if (_passesLoading && _passes.isEmpty) return _loadingList();
    if (_passesError != null && _passes.isEmpty) {
      return _stateList(_TicketState(
        title:
            l.t('Не удалось загрузить абонементы', 'Абонементтер жүктелмеді'),
        description: _passesError!,
        actionLabel: l.t('Повторить', 'Қайталау'),
        onAction: _loadPasses,
      ));
    }
    if (_plansError != null && _passes.isEmpty) {
      return _stateList(_TicketState(
        title: l.t('Не удалось загрузить планы', 'Жоспарлар жүктелмеді'),
        description: _plansError!,
        actionLabel: l.t('Повторить', 'Қайталау'),
        onAction: _loadPasses,
      ));
    }
    if (_passes.isEmpty) {
      return _stateList(_TicketState(
        title: l.t('Абонементов пока нет', 'Абонементтер әзірге жоқ'),
        description: !TicketSales.online
            ? l.t(
                'Абонементы оформляются в центре. Здесь появятся абонементы, выпущенные системой.',
                'Абонементтер орталықта рәсімделеді. Мұнда жүйе шығарған абонементтер көрінеді.')
            : _plans.isEmpty
                ? l.t('Для выбранного филиала сейчас нет доступных планов.',
                    'Таңдалған бөлімшеде қолжетімді жоспарлар жоқ.')
                : l.t('Оформите абонемент для ребёнка.',
                    'Балаға абонемент рәсімдеңіз.'),
        actionLabel: TicketSales.online && _plans.isNotEmpty
            ? l.t('Купить абонемент', 'Абонемент сатып алу')
            : null,
        onAction: _openPassPurchase,
      ));
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        for (final pass in _passes)
          _TicketCard(
            title: pass.planName,
            status: customerPassStatusLabel(pass.status),
            details: [
              l.t('Ребёнок: ${pass.childName}', 'Бала: ${pass.childName}'),
              l.t('Осталось: ${pass.remainingVisits} из ${pass.visitLimit}',
                  'Қалды: ${pass.remainingVisits} / ${pass.visitLimit}'),
              l.t('До ${_formatPassDate(pass.expiresAt)}',
                  'Дейін ${_formatPassDate(pass.expiresAt)}'),
            ],
            action: l.t('Открыть абонемент', 'Абонементті ашу'),
            onTap: () => _openPass(pass),
          ),
      ],
    );
  }

  Widget _loadingList() => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 180),
          Center(child: CircularProgressIndicator()),
        ],
      );

  Widget _stateList(Widget child) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        children: [const SizedBox(height: 48), child],
      );
}

class _TicketTab extends StatelessWidget {
  const _TicketTab(
      {required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: selected ? null : figmaSurface(context),
              gradient: selected
                  ? const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xff6a35c8), Color(0xff481b94)],
                    )
                  : null,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x24481b94),
                  offset: Offset(0, 4),
                  blurRadius: 12,
                  spreadRadius: -2,
                )
              ],
            ),
            child: Text(label,
                style: figmaText(
                  14,
                  20,
                  selected ? Colors.white : figmaColor(context, figmaInk),
                  nunito: true,
                )),
          ),
        ),
      );
}

class _TicketState extends StatelessWidget {
  const _TicketState({
    required this.title,
    required this.description,
    this.art,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String description;
  final String? art;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          if (art != null) ...[
            Image.asset(art!,
                width: 244, height: 238, excludeFromSemantics: true),
            const SizedBox(height: 17),
          ],
          Text(title,
              textAlign: TextAlign.center,
              style: figmaText(28, 34,
                  figmaIsDark(context) ? figmaDarkHeading : figmaPurple)),
          SizedBox(height: art != null ? 26 : 12),
          Text(description,
              textAlign: TextAlign.center,
              style: figmaText(15, 21, figmaColor(context, figmaMuted),
                  weight: 500, nunito: true)),
          if (actionLabel != null) ...[
            const SizedBox(height: 24),
            FigmaFooter(
                floating: true,
                purple: true,
                label: actionLabel!,
                onPressed: onAction),
          ],
        ],
      );
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({
    required this.title,
    required this.status,
    required this.details,
    required this.action,
    required this.onTap,
    this.number,
  });

  final String title;
  final String status;
  final String? number;
  final List<String> details;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: figmaSurface(context),
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x24481b94),
                offset: Offset(0, 6),
                blurRadius: 16,
                spreadRadius: -4,
              )
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title,
                  style: figmaText(22, 28, figmaColor(context, figmaInk))),
              const SizedBox(height: 4),
              Text(status,
                  style: figmaText(14, 20, figmaColor(context, figmaMuted),
                      nunito: true)),
              if (number != null) ...[
                const SizedBox(height: 8),
                Text(number!,
                    style: figmaText(18, 24, figmaColor(context, figmaInk))),
              ],
              for (final detail in details) ...[
                const SizedBox(height: 4),
                Text(detail,
                    style: figmaText(15, 21, figmaColor(context, figmaMuted),
                        weight: 500, nunito: true)),
              ],
              const SizedBox(height: 16),
              FigmaFooter(
                  floating: true,
                  purple: true,
                  label: action,
                  onPressed: onTap),
            ],
          ),
        ),
      );
}

int _compareTickets(IssuedTicket a, IssuedTicket b) {
  if (a.visitDate == null && b.visitDate == null) return 0;
  if (a.visitDate == null) return 1;
  if (b.visitDate == null) return -1;
  return a.visitDate!.compareTo(b.visitDate!);
}

List<CustomerPass> _sortPasses(List<CustomerPass> passes) {
  final result = List<CustomerPass>.of(passes);
  result.sort((a, b) {
    if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
    return a.expiresAt.compareTo(b.expiresAt);
  });
  return result;
}

String _formatTicketDate(DateTime? date) => date == null
    ? 'Дата посещения не выбрана'
    : '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
String _formatPassDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
