import 'package:flutter/material.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import '../ticket_sales.dart';
import '../../../../core/l10n/app_l10n.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/widgets/star_kids_root_navigation.dart';
import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/widgets/bb_brand.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/glass_app_bar.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/design_system/widgets/star_kids_cosmic_canvas.dart';
import '../../../../core/design_system/widgets/star_kids_motion.dart';
import '../../../../core/utils/result.dart';
import '../../../passes/domain/pass.dart';
import '../../../passes/domain/pass_repository.dart';
import '../../../passes/presentation/pages/pass_detail_page.dart';
import '../../../passes/presentation/sheets/pass_purchase_flow_sheet.dart';
import '../../data/api_issued_ticket_repository.dart';
import '../../domain/issued_ticket.dart';
import '../../domain/issued_ticket_repository.dart';
import '../models/tickets_page_args.dart';
import 'ticket_detail_page.dart';

class TicketsPage extends StatefulWidget {
  const TicketsPage({
    super.key,
    this.repository,
    this.passRepository,
    this.initialSection = TicketsSection.tickets,
  });
  final IssuedTicketRepository? repository;
  final PassRepository? passRepository;
  final TicketsSection initialSection;
  @override
  State<TicketsPage> createState() => _TicketsPageState();
}

class _TicketsPageState extends State<TicketsPage> {
  late final IssuedTicketRepository _repository =
      widget.repository ?? ServiceRegistry.issuedTicketRepository;
  late final PassRepository _passRepository =
      widget.passRepository ?? ServiceRegistry.passRepository;
  // Season passes are issued by the family/visit backend, which the adult
  // Closed Testing build does not expose; only the ticket list is shown.
  late TicketsSection _section = AppEnvironment.familyEnabled
      ? widget.initialSection
      : TicketsSection.tickets;
  List<IssuedTicket> _tickets = const [];
  List<CustomerPass> _passes = const [];
  List<PassPlan> _plans = const [];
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
        branchId: ServiceRegistry.selectedBranchController.selectedBranch.id,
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
  Widget build(BuildContext context) => Scaffold(
        extendBody: true,
        appBar: GlassAppBar(
          leading: const SizedBox(width: 44),
          title: Center(
            child: Text(
              AppL10n.of(context).t('Мои билеты', 'Менің билеттерім'),
              style: SKTextStyles.h2.copyWith(color: SKColors.grape800),
            ),
          ),
          trailing: const SizedBox(width: 44),
        ),
        bottomNavigationBar: const StarKidsRootNavigation(current: 'tickets'),
        body: StarKidsCosmicCanvas(
          child: SafeArea(bottom: false, child: _body(context)),
        ),
      );

  Widget _body(BuildContext context) => Column(
        children: [
          if (AppEnvironment.familyEnabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SKSpacing.x5,
                SKSpacing.x3,
                SKSpacing.x5,
                0,
              ),
              child:
                  _SectionToggle(section: _section, onChanged: _selectSection),
            ),
          Expanded(
            child: _section == TicketsSection.tickets
                ? RefreshIndicator(
                    onRefresh: _loadTickets,
                    child: _ticketsBody(context),
                  )
                : RefreshIndicator(
                    onRefresh: _loadPasses,
                    child: _passesBody(context),
                  ),
          ),
        ],
      );

  Widget _ticketsBody(BuildContext context) {
    if (_ticketsLoading && _tickets.isEmpty) return _loadingList();
    if (_ticketsError != null && _tickets.isEmpty) {
      return _stateList(
        _TicketsStateCard(
          title: AppL10n.of(
            context,
          ).t('Не удалось загрузить билеты', 'Билеттер жүктелмеді'),
          description: _ticketsError!,
          action: SecondaryButton(
            label: AppL10n.of(context).t('Повторить', 'Қайталау'),
            fullWidth: true,
            onPressed: _loadTickets,
          ),
        ),
      );
    }
    if (_tickets.isEmpty) {
      return _stateList(
        _TicketsStateCard(
          title: AppL10n.of(
            context,
          ).t('У вас пока нет билетов', 'Сізде әзірге билет жоқ'),
          description: TicketSales.online
              ? AppL10n.of(context).t(
                  'Купите билет, и он появится здесь после подтверждения оплаты.',
                  'Билет сатып алыңыз, ол төлем расталған соң осы жерде пайда болады.',
                )
              : AppL10n.of(context).t(
                  'Билеты продаются на кассе центра. Здесь появятся билеты, выпущенные системой.',
                  'Билеттер орталықтың кассасында сатылады. Мұнда жүйе шығарған билеттер көрінеді.',
                ),
          action: PrimaryButton(
            label: TicketSales.ctaLabel(context),
            onPressed: _openPurchase,
          ),
        ),
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        SKSpacing.x5,
        SKSpacing.x4,
        SKSpacing.x5,
        120,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                AppL10n.of(
                  context,
                ).t('Билеты к посещению', 'Келуге арналған билеттер'),
                style: SKTextStyles.h1.copyWith(color: SKColors.grape800),
              ),
            ),
            TextButton(
              onPressed: _openPurchase,
              child: Text(TicketSales.ctaLabel(context)),
            ),
          ],
        ),
        const SizedBox(height: SKSpacing.x4),
        ..._tickets.asMap().entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: SKSpacing.x3),
                child: _IssuedTicketCard(
                  ticket: entry.value,
                  revealDelay: starKidsStaggerDelay(entry.key),
                  onTap: () => _openTicket(entry.value),
                ),
              ),
            ),
      ],
    );
  }

  Widget _passesBody(BuildContext context) {
    if (_passesLoading && _passes.isEmpty) return _loadingList();
    if (_passesError != null && _passes.isEmpty) {
      return _stateList(
        _TicketsStateCard(
          title: 'Не удалось загрузить абонементы',
          description: _passesError!,
          action: SecondaryButton(
            label: AppL10n.of(context).t('Повторить', 'Қайталау'),
            fullWidth: true,
            onPressed: _loadPasses,
          ),
        ),
      );
    }
    if (_plansError != null && _passes.isEmpty) {
      return _stateList(
        _TicketsStateCard(
          title: 'Не удалось загрузить планы',
          description: _plansError!,
          action: SecondaryButton(
            label: AppL10n.of(context).t('Повторить', 'Қайталау'),
            fullWidth: true,
            onPressed: _loadPasses,
          ),
        ),
      );
    }
    if (_passes.isEmpty) {
      return _stateList(
        _TicketsStateCard(
          title: AppL10n.of(
            context,
          ).t('Абонементов пока нет', 'Абонементтер әзірге жоқ'),
          description: !TicketSales.online
              ? 'Абонементы оформляются в центре. Здесь появятся абонементы, выпущенные системой.'
              : _plans.isEmpty
                  ? 'Для выбранного филиала сейчас нет доступных планов.'
                  : 'Оформите абонемент для ребёнка и показывайте QR на входе.',
          action: (_plans.isEmpty || !TicketSales.online)
              ? const SizedBox.shrink()
              : PrimaryButton(
                  label: AppL10n.of(
                    context,
                  ).t('Купить абонемент', 'Абонемент сатып алу'),
                  onPressed: _openPassPurchase,
                ),
        ),
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        SKSpacing.x5,
        SKSpacing.x4,
        SKSpacing.x5,
        120,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                AppL10n.of(context).t('Абонементы', 'Абонементтер'),
                style: SKTextStyles.h1.copyWith(color: SKColors.grape800),
              ),
            ),
            if (TicketSales.online)
              TextButton(
                onPressed: _openPassPurchase,
                child: Text(AppL10n.of(context).t('Купить', 'Сатып алу')),
              ),
          ],
        ),
        const SizedBox(height: SKSpacing.x4),
        ..._passes.map(
          (pass) => Padding(
            padding: const EdgeInsets.only(bottom: SKSpacing.x3),
            child: _PassCard(pass: pass, onTap: () => _openPass(pass)),
          ),
        ),
      ],
    );
  }

  Widget _loadingList() => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(height: 260),
          Center(child: CircularProgressIndicator()),
        ],
      );
  Widget _stateList(Widget child) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          SKSpacing.x5,
          SKSpacing.x6,
          SKSpacing.x5,
          120,
        ),
        children: [child],
      );
}

/// Pill segmented control (site nav language): grape-100 track, violet thumb.
class _SectionToggle extends StatelessWidget {
  const _SectionToggle({required this.section, required this.onChanged});
  final TicketsSection section;
  final ValueChanged<TicketsSection> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    Widget seg(TicketsSection value, String label) {
      final on = section == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(value),
            child: AnimatedContainer(
              duration: SKMotion.fast,
              curve: SKMotion.curve,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? c.cta : Colors.transparent,
                borderRadius: BorderRadius.circular(SKRadius.pill),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SKTextStyles.button.copyWith(
                  fontSize: 15,
                  color: on ? Colors.white : c.accent,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(SKRadius.pill),
      ),
      child: Row(
        children: [
          seg(TicketsSection.tickets, 'Билеты'),
          seg(TicketsSection.passes, 'Абонементы'),
        ],
      ),
    );
  }
}

/// Empty / error panel with the mascot, used for every tickets state.
class _TicketsStateCard extends StatelessWidget {
  const _TicketsStateCard({
    required this.title,
    required this.description,
    required this.action,
  });
  final String title;
  final String description;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Container(
      padding: const EdgeInsets.all(SKSpacing.x5),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(SKRadius.xl),
        border: Border.all(color: c.hairline),
        boxShadow: SKShadows.soft,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Center(
            child: BBMascot(pose: BBMascotPose.emptyHands, height: 190),
          ),
          const SizedBox(height: SKSpacing.x4),
          Text(
            title,
            style: SKTextStyles.h1.copyWith(color: SKColors.grape800),
          ),
          const SizedBox(height: SKSpacing.x2),
          Text(
            description,
            style: SKTextStyles.bodyL.copyWith(color: c.textSecondary),
          ),
          if (action is! SizedBox) ...[
            const SizedBox(height: SKSpacing.x5),
            action,
          ],
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.positive});
  final String label;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: positive ? c.successSoft : c.accentSoft,
        borderRadius: BorderRadius.circular(SKRadius.pill),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: SKTextStyles.nav.copyWith(
          fontSize: 13,
          color: positive ? c.success : c.accent,
        ),
      ),
    );
  }
}

class _StubRow extends StatelessWidget {
  const _StubRow(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(top: SKSpacing.x2),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.accent),
          const SizedBox(width: SKSpacing.x2),
          Expanded(
            child: Text(
              text,
              style: SKTextStyles.body.copyWith(color: c.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ticket stub: violet header band with title + status, white body, perforated
/// divider, action. Shared by tickets and passes.
class _Stub extends StatelessWidget {
  const _Stub({
    required this.title,
    required this.status,
    required this.positive,
    required this.number,
    required this.rows,
    required this.actionLabel,
    required this.onTap,
  });

  final String title;
  final String status;
  final bool positive;
  final String? number;
  final List<Widget> rows;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final r = BorderRadius.circular(SKRadius.xl);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: r,
        border: Border.all(color: c.hairline),
        boxShadow: SKShadows.soft,
      ),
      child: ClipRRect(
        borderRadius: r,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: c.slab,
              padding: const EdgeInsets.fromLTRB(
                SKSpacing.x5,
                SKSpacing.x4,
                SKSpacing.x4,
                SKSpacing.x4,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: SKTextStyles.h1.copyWith(color: c.onSlab),
                    ),
                  ),
                  const SizedBox(width: SKSpacing.x2),
                  _StatusChip(label: status, positive: positive),
                ],
              ),
            ),
            // Perforation.
            SizedBox(
              height: 14,
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  children: [
                    for (var i = 0; i < (box.maxWidth / 14).floor(); i++)
                      Expanded(
                        child: Center(
                          child: Container(
                            width: 6,
                            height: 2,
                            color: c.hairline,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SKSpacing.x5,
                0,
                SKSpacing.x5,
                SKSpacing.x5,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (number != null)
                    Text(
                      number!,
                      style: SKTextStyles.h2.copyWith(
                        color: SKColors.grape800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ...rows,
                  const SizedBox(height: SKSpacing.x4),
                  PrimaryButton(
                    label: actionLabel,
                    size: SKButtonSize.md,
                    onPressed: onTap,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IssuedTicketCard extends StatelessWidget {
  const _IssuedTicketCard({
    required this.ticket,
    required this.revealDelay,
    required this.onTap,
  });
  final IssuedTicket ticket;
  final Duration revealDelay;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => StarKidsReveal(
        delay: revealDelay,
        child: _Stub(
          title: ticket.title,
          status: AppL10n.of(
            context,
          ).t(ticket.statusLabels.$1, ticket.statusLabels.$2),
          positive: ticket.isIssued,
          number: ticket.ticketNumber,
          rows: [
            _StubRow(Icons.location_on_outlined, ticket.branchName),
            _StubRow(
              Icons.calendar_today_rounded,
              _formatTicketDate(ticket.visitDate),
            ),
          ],
          actionLabel: AppL10n.of(context).t('Открыть билет', 'Билетті ашу'),
          onTap: onTap,
        ),
      );
}

class _PassCard extends StatelessWidget {
  const _PassCard({required this.pass, required this.onTap});
  final CustomerPass pass;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Stub(
        title: pass.planName,
        status: customerPassStatusLabel(pass.status),
        positive: pass.isActive,
        number: null,
        rows: [
          _StubRow(Icons.child_care_rounded, 'Ребёнок: ${pass.childName}'),
          _StubRow(
            Icons.confirmation_num_outlined,
            'Осталось: ${pass.remainingVisits} из ${pass.visitLimit}',
          ),
          _StubRow(
              Icons.event_rounded, 'До ${_formatPassDate(pass.expiresAt)}'),
        ],
        actionLabel:
            AppL10n.of(context).t('Открыть абонемент', 'Абонементті ашу'),
        onTap: onTap,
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
