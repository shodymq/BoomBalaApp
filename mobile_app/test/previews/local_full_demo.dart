import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/app/widgets/figma_root_navigation.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';
import 'package:star_kids_mobile/core/figma/figma_failure_state.dart';
import 'package:star_kids_mobile/core/figma/figma_screen.dart';
import 'package:star_kids_mobile/core/figma/figma_splash.dart';
import 'package:star_kids_mobile/core/settings/app_settings_controller.dart';
import 'package:star_kids_mobile/core/l10n/app_l10n.dart';
import 'package:star_kids_mobile/features/account_deletion/presentation/account_deletion_page.dart';
import 'package:star_kids_mobile/core/figma/figma_entries.dart';
import 'package:star_kids_mobile/core/figma/figma_gen.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/figma_gen/screens/index.dart';
import 'package:star_kids_mobile/features/figma_gen/screens/links.dart';
import 'package:star_kids_mobile/features/home/presentation/pages/home_page.dart';
import 'package:star_kids_mobile/features/loyalty/presentation/pages/figma_bonuses.dart';
import 'package:star_kids_mobile/features/quests/presentation/pages/figma_quests.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/pages/figma_auth_methods.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/figma_birthday.dart';
import 'package:star_kids_mobile/features/branches/presentation/controllers/selected_branch_controller.dart';
import 'package:star_kids_mobile/features/branches/presentation/pages/figma_branch_details.dart';
import 'package:star_kids_mobile/features/branches/presentation/pages/figma_branch_selection.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/contacts/domain/branch_contact_links.dart';
import 'package:star_kids_mobile/features/contacts/presentation/pages/contacts_map_page.dart';
import 'package:star_kids_mobile/features/notifications/presentation/controllers/mobile_notifications_controller.dart';
import 'package:star_kids_mobile/features/notifications/presentation/controllers/notification_history_controller.dart';
import 'package:star_kids_mobile/features/notifications/presentation/pages/notifications_page.dart';
import 'package:star_kids_mobile/features/profile/presentation/controllers/profile_controller.dart';
import 'package:star_kids_mobile/features/profile/presentation/pages/profile_page.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/promotions/presentation/pages/figma_promotions.dart';
import 'package:star_kids_mobile/features/request_history/presentation/controllers/request_history_controller.dart';
import 'package:star_kids_mobile/features/request_history/presentation/pages/request_history_page.dart';
import 'package:star_kids_mobile/features/requests/domain/request_type.dart';
import 'package:star_kids_mobile/features/requests/presentation/models/request_page_args.dart';
import 'package:star_kids_mobile/features/requests/presentation/pages/request_page.dart';
import 'package:star_kids_mobile/features/tickets/presentation/sheets/figma_ticket_prices.dart';
import 'package:star_kids_mobile/features/tickets/presentation/pages/tickets_page.dart';

import 'figma_auth_reference.dart';
import 'figma_room_preview.dart';
import 'local_auth_fixture.dart';
import 'local_birthday_fixture.dart';
import 'local_package_comparison.dart';
import 'local_demo_fixture.dart';
import 'local_discovery_fixture.dart';
import 'local_profile_fixture.dart';
import 'local_ticket_fixture.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  runApp(const LocalFullDemo());
}

class LocalFullDemo extends StatefulWidget {
  const LocalFullDemo({super.key, this.locale, this.themeMode, this.firstRun});

  final String? locale;
  final ThemeMode? themeMode;

  /// Opens the child introduction after sign-in (Figma 107:74). Defaults to
  /// true; pass false or use `?firstRun=0` to go straight to Home.
  final bool? firstRun;

  @override
  State<LocalFullDemo> createState() => _LocalFullDemoState();
}

class _LocalFullDemoState extends State<LocalFullDemo> {
  final _navigator = GlobalKey<NavigatorState>();
  final _storage = LocalDemoStorage();
  final _branches = LocalBranchRepository();
  final _packages = LocalPackageRepository();
  final _profiles = LocalProfileRepository();
  final _requests = LocalRequests();
  late final _auth = MobileAuthController(
    repository: LocalAuthRepository(),
    phonePasswordRepository: LocalPhoneRepository(),
    phonePasswordAllowed: () => true,
  );
  late final _selected = SelectedBranchController(
      localStorage: _storage, branchRepository: _branches);
  late final _children =
      ChildrenController(repository: LocalChildrenRepository());
  late final _profile = ProfileController(
      profileRepository: _profiles, requestHistoryRepository: _requests);
  late final _settings = AppSettingsController(localStorage: _storage);
  late final _permissions = MobileNotificationsController(
      repository: LocalNotificationSettingsRepository());
  late final _notifications = NotificationHistoryController(
      repository: LocalNotificationHistoryRepository());
  late final _history = RequestHistoryController(repository: _requests);

  bool _openedHome = false;

  bool get _firstRun =>
      widget.firstRun ?? Uri.base.queryParameters['firstRun'] != '0';

  @override
  void initState() {
    super.initState();
    if ((widget.locale ?? Uri.base.queryParameters['locale']) == 'kk') {
      unawaited(_settings.setLocale('kk'));
    }
    if (widget.themeMode == ThemeMode.dark ||
        (widget.themeMode == null &&
            Uri.base.queryParameters['theme'] == 'dark')) {
      unawaited(_settings.setThemeMode(ThemeMode.dark));
    }
    _selected.selectBranch(demoBranch.id, selectedBranch: demoBranch);
    _auth.addListener(_onAuthChanged);
  }

  void _onAuthChanged() {
    if (!_auth.isAuthenticated || _openedHome) return;
    _openedHome = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _auth.isAuthenticated) {
        _navigator.currentState!.pushNamedAndRemoveUntil(
            _firstRun ? '/gen/success' : AppRoutes.home, (_) => false);
      }
    });
  }

  void _finishFirstRun({required bool openSteps}) {
    final navigator = _navigator.currentState!;
    navigator.pushNamedAndRemoveUntil(AppRoutes.home, (_) => false);
    if (openSteps) navigator.pushNamed('/local/quests');
  }

  Future<void> _logout() async {
    await _auth.logout();
    _openedHome = false;
    if (mounted) {
      _navigator.currentState!
          .pushNamedAndRemoveUntil('/local/auth', (_) => false);
    }
  }

  void _message(String message) {
    final context = _navigator.currentContext;
    if (context == null) return;
    showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: Text(message),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(dialog).pop(),
                    child: const Text('Закрыть'))
              ],
            ));
  }

  void _go(String route, [Object? arguments]) =>
      _navigator.currentState!.pushNamed(route, arguments: arguments);

  final _quest = _QuestDemo();

  Future<void> _openQuestStep(QuestStep step) async {
    final route = switch (step.id) {
      'child' => '/local/child-intro',
      'park' => AppRoutes.branchSelection,
      'rooms' => '/local/rooms',
      _ => '/local/prices',
    };
    await _navigator.currentState!.pushNamed(route);
    if (!mounted) return;
    _quest.complete(step.id);
    await _navigator.currentState!
        .pushNamed('/local/quest-done', arguments: step);
  }

  /// Home with the Figma blocks that have no backend yet. The values are
  /// fixtures for design review; production passes none of them.
  Widget _home() => ListenableBuilder(
      listenable: _quest, builder: (context, _) => _homePage());

  Widget _homePage() => HomePage(
        profileController: _profile,
        childrenController: _children,
        onOpenPrices: () => _go('/local/prices'),
        bonusBalance: _quest.balance,
        onOpenBonuses: () => _go('/local/bonuses'),
        hasUnreadNotifications: true,
        rooms: [
          for (final room in previewRooms)
            HomeRoomItem(room.name, 'assets/images/${room.art}'),
        ],
        onOpenRooms: () => _go('/local/rooms'),
        onOpenRoom: (item) => _go('/local/room',
            previewRooms.firstWhere((room) => room.name == item.name)),
        questProgress: (done: _quest.done, total: _quest.steps.length),
        onOpenQuests: () => _go('/local/quests'),
        onContinueBooking: () => _go(AppRoutes.requests),
        onOpenQr: () => _go('/local/qr'),
      );

  /// Figma frames implemented by hand elsewhere in this demo.
  void _external(String figmaId) {
    BirthdayPackage? pkg(String key) => previewPackages
        .where((p) => p.name.toUpperCase().contains(key))
        .cast<BirthdayPackage?>()
        .firstWhere((p) => true, orElse: () => null);
    switch (figmaId) {
      case '26:5':
      case '26:167':
        _go(AppRoutes.profile);
      case '24:90':
        _go('/local/auth');
      case '24:168':
        _go('/local/phone');
      case '107:74':
        _go('/local/first-run');
      case '107:101':
        _go('/local/quests');
      case '24:461':
        _go(AppRoutes.tickets);
      case '24:494':
        _go('/local/prices');
      case '26:152':
        _go('/local/bonuses');
      case '76:88':
        _go(AppRoutes.birthdays);
      case '79:2':
        _go(AppRoutes.requests);
      case '74:2':
        _go('/local/package', pkg('HAPPY'));
      case '74:46':
        _go('/local/package', pkg('STAR'));
      case '74:95':
        _go('/local/package', pkg('BOOM'));
      default:
        _message('Экран $figmaId реализован отдельно.');
    }
  }

  /// A page generated from Figma with its prototype links wired to routes.
  Widget _gen(String slug) {
    final links = figmaGenLinks[slug] ?? const [];
    void go(String target) {
      if (target == 'BACK') {
        _navigator.currentState!.maybePop();
      } else if (target.startsWith('ext:')) {
        _external(target.substring(4));
      } else {
        _go('/gen/$target');
      }
    }

    TextInputFormatter? phone() => const KzPhoneMaskFormatter();
    final slots = <String, Widget>{
      if (slug == 'sms' || slug == 'waotp') 'Code': const GenCodeField(),
      if (slug == 'restore')
        'Input / Номер телефона': GenTextInput(
            hint: '+7  (___) ___-__-__',
            keyboardType: TextInputType.phone,
            formatters: [phone()!]),
      if (slug == 'requestcontacts') ...{
        'Input / Имя': const GenTextInput(hint: 'Амина'),
        'Input / Телефон': GenTextInput(
            hint: '+7 (___) ___-__-__',
            keyboardType: TextInputType.phone,
            formatters: [phone()!]),
      },
      if (slug == 'consent')
        'Input / Имя ребёнка': const GenTextInput(hint: 'Амина'),
    };
    final taps = <String, VoidCallback>{
      for (final l in links) '${l.$1}#${l.$2}': () => go(l.$3),
    };
    // Language and theme choices apply immediately, as the real sheet does.
    if (slug == 'language') {
      taps['Action / Русский#1'] = () {
        unawaited(_settings.setLocale('ru'));
        go('welcome');
      };
      taps['Action / Қазақша#1'] = () {
        unawaited(_settings.setLocale('kk'));
        go('welcome');
      };
    }
    if (slug == 'langtheme') {
      // The selection marks follow the live settings.
      return ListenableBuilder(
        listenable: _settings,
        builder: (context, _) {
          final kk = _settings.locale == 'kk';
          final mode = _settings.themeMode;
          Widget lang(String key, String label, String code) => GenRadioChoice(
              label: label,
              selected: _settings.locale == code,
              onTap: () => unawaited(_settings.setLocale(code)));
          Widget theme(String label, double w, ThemeMode value) => GenThemeChip(
              label: label,
              width: w,
              selected: mode == value,
              onTap: () => unawaited(_settings.setThemeMode(value)));
          return figmaGenScreens[slug]!(taps, {
            ...slots,
            'Radio / Русский': lang('ru', 'Русский', 'ru'),
            'Radio / Қазақша': lang('kk', 'Қазақша', 'kk'),
            'Theme / Светлая':
                theme(kk ? 'Ашық' : 'Светлая', 94, ThemeMode.light),
            'Theme / Тёмная':
                theme(kk ? 'Қараңғы' : 'Тёмная', 94, ThemeMode.dark),
            'Theme / Как в системе': theme(
                kk ? 'Жүйедегідей' : 'Как в системе', 136, ThemeMode.system),
          });
        },
      );
    }
    return figmaGenScreens[slug]!(taps, slots);
  }

  Route<dynamic> _route(RouteSettings settings) {
    final args = settings.arguments;
    final route = settings.name ?? '';
    if (route.startsWith('/gen/') &&
        figmaGenScreens.containsKey(route.substring(5))) {
      return MaterialPageRoute<dynamic>(
          settings: settings, builder: (_) => _gen(route.substring(5)));
    }
    Widget page(BuildContext context) {
      void back() => Navigator.of(context).maybePop();
      switch (settings.name) {
        case '/local/auth':
          return FigmaAuthMethods(
              phone: () => _go('/local/phone'),
              kazakh: _settings.locale == 'kk');
        case '/local/phone':
          return PhonePasswordFlowPage(
              controller: _auth,
              consentVersion: 'local-preview',
              secretScreen: LocalSecretScreen());
        case AppRoutes.home:
          return _home();
        case '/local/bonuses':
          return ListenableBuilder(
              listenable: _quest,
              builder: (context, _) => FigmaBonusesPage(
                    balance: _quest.balance,
                    onBack: back,
                    onHome: () => Navigator.of(context).popUntil(
                        (route) => route.settings.name == AppRoutes.home),
                  ));
        case '/local/quests':
          return ListenableBuilder(
              listenable: _quest,
              builder: (context, _) => FigmaQuestsPage(
                    steps: _quest.steps,
                    onBack: back,
                    onStep: _openQuestStep,
                    onReward: _quest.done == _quest.steps.length
                        ? () => _go('/local/quest-complete')
                        : null,
                  ));
        case '/local/first-run':
          return FigmaChildIntroPage(
            onSkip: () => _finishFirstRun(openSteps: false),
            onContinue: (name, age) {
              _quest.complete('child');
              _finishFirstRun(openSteps: true);
            },
          );
        case '/local/child-intro':
          return FigmaChildIntroPage(
              onSkip: back, onContinue: (name, age) => back());
        case '/local/quest-done':
          final done = _quest.done;
          final total = _quest.steps.length;
          final step = args as QuestStep;
          return FigmaQuestResultPage(
            scene: 'assets/images/figma_quest_done_scene.png',
            title: AppL10n.of(context).t('Шаг выполнен!', 'Қадам орындалды!'),
            subtitle: AppL10n.of(context).t(
                '+${step.reward} бонусов · шаг $done из $total',
                '+${step.reward} бонус · $done / $total қадам'),
            dots: (done: done, total: total),
            buttonLabel:
                AppL10n.of(context).t('К следующему шагу', 'Келесі қадамға'),
            onPressed: () {
              Navigator.of(context).pop();
              if (done == total) _go('/local/quest-complete');
            },
          );
        case '/local/quest-complete':
          return FigmaQuestResultPage(
            scene: 'assets/images/figma_quest_complete_scene.png',
            title: AppL10n.of(context)
                .t('Все шаги пройдены!', 'Барлық қадам орындалды!'),
            subtitle: AppL10n.of(context).t('Ваш подарок и бонусы уже ждут вас',
                'Сыйлығыңыз бен бонустарыңыз күтіп тұр'),
            buttonLabel:
                AppL10n.of(context).t('Забрать награду', 'Сыйлықты алу'),
            onPressed: () => Navigator.of(context)
                .popUntil((route) => route.settings.name == AppRoutes.home),
          );
        case '/local/qr':
          return FigmaScreen(
              title: AppL10n.of(context).t('QR-пропуск', 'QR-рұқсат'),
              onBack: back,
              body:
                  Center(child: QrImageView(data: 'BOOMBALA-DEMO', size: 220)));
        case '/local/catalog':
          return FigmaScreen(
            title: 'Локальный просмотр',
            footer: const FigmaRootNavigation(current: 'home'),
            body: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text('Каталог для локального просмотра.',
                    style: figmaText(16, 22, figmaMuted,
                        weight: 500, nunito: true)),
                const SizedBox(height: 16),
                FigmaRow(
                    title: 'Филиал',
                    subtitle: demoBranch.name,
                    onTap: () => _go(AppRoutes.branchDetails)),
                FigmaRow(
                    title: 'Выбрать филиал',
                    onTap: () => _go(AppRoutes.branchSelection)),
                FigmaRow(
                    title: 'Цены на посещение',
                    onTap: () => _go('/local/prices')),
                FigmaRow(
                    title: 'Акции', onTap: () => _go(AppRoutes.promotions)),
                FigmaRow(
                    title: 'Праздники', onTap: () => _go(AppRoutes.birthdays)),
                FigmaRow(
                    title: 'Профиль и семья',
                    onTap: () => _go(AppRoutes.profile)),
                FigmaRow(
                    title: 'Поддержка', onTap: () => _go(AppRoutes.contacts)),
                FigmaRow(
                    title: 'Уведомления',
                    onTap: () => _go(AppRoutes.notifications)),
                FigmaRow(title: 'Заставка', onTap: () => _go('/local/splash')),
                for (final entry in figmaGenTitles.entries)
                  FigmaRow(
                      title: 'Figma · ${entry.value}',
                      onTap: () => _go('/gen/${entry.key}')),
                FigmaRow(
                    title: 'Знакомство с героем',
                    onTap: () => _go('/local/child-intro')),
                FigmaRow(
                    title: 'Первые шаги', onTap: () => _go('/local/quests')),
                FigmaRow(title: 'Бонусы', onTap: () => _go('/local/bonuses')),
                FigmaRow(
                    title: 'Макеты onboarding A и QR',
                    subtitle: 'Статичный просмотр Figma',
                    onTap: () => _go('/local/auth-references')),
                FigmaRow(
                    title: 'Нет соединения',
                    subtitle: 'Системное состояние',
                    onTap: () => _go('/local/offline')),
                FigmaRow(
                    title: 'Ошибка загрузки',
                    subtitle: 'Системное состояние',
                    onTap: () => _go('/local/error')),
                FigmaRow(
                    title: 'Мои заявки',
                    subtitle: 'Прежний вид',
                    onTap: () => _go(AppRoutes.myRequests)),
              ],
            ),
          );
        case '/local/splash':
          return const FigmaSplash();
        case '/local/auth-references':
          return FigmaScreen(
            title: 'Макеты для просмотра',
            onBack: back,
            body: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                for (final entry in [
                  'Детство на максимум · 24:10',
                  'Больше времени вместе · 24:29',
                  'Праздники, которые помнят · 24:48',
                  'Билет для входа · 24:551',
                ].asMap().entries)
                  FigmaRow(
                      title: entry.value,
                      onTap: () => _go('/local/auth-reference', entry.key)),
              ],
            ),
          );
        case '/local/auth-reference':
          return FigmaAuthReference(
            frame: args as int,
            onBack: back,
            onTickets: () => _go(AppRoutes.tickets),
          );
        case '/local/offline':
        case '/local/error':
          return FigmaScreen(
            title: '',
            backgroundColor:
                _settings.isDark ? figmaDarkBackground : figmaBackground,
            body: FigmaFailureState(
              offline: settings.name == '/local/offline',
              onRetry: () {
                final view = Uri.base.queryParameters['view'];
                if (view == 'error' || view == 'offline') {
                  _navigator.currentState!
                      .pushNamedAndRemoveUntil('/local/auth', (_) => false);
                } else {
                  back();
                }
              },
              onSupport: () => _go(AppRoutes.contacts),
            ),
          );
        case AppRoutes.branchSelection:
          return FigmaBranchSelection(
              branches: const [demoBranch],
              selectedId: _selected.selectedBranchId,
              onBack: back,
              onMap: (_) => _message('Карта отключена в локальном просмотре.'),
              onSelect: (branch) async {
                await _selected.selectBranch(branch.id, selectedBranch: branch);
                if (context.mounted) Navigator.of(context).pop();
              });
        case AppRoutes.branchDetails:
          return FigmaBranchDetails(
              branch: demoBranch,
              loading: false,
              onBack: back,
              onMap: () => _message('Карта отключена в локальном просмотре.'),
              onCall: () => _message('Звонки отключены в локальном просмотре.'),
              onWhatsApp: () =>
                  _message('WhatsApp отключён в локальном просмотре.'),
              onPrices: () => _go('/local/prices'));
        case '/local/prices':
          return FigmaTicketPrices(
              config: prices,
              passTitle: 'Годовой абонемент',
              passSubtitle: '60 000 ₸',
              passNote: 'В выходные и праздники: 4 000 / 5 000 ₸.',
              onPass: () => _message('Абонемент: демо-данные.'),
              onBack: back,
              onConditions: () => _go('/local/conditions'));
        case '/local/conditions':
          return FigmaScreen(
              title: 'Условия посещения',
              onBack: back,
              body: ListView(padding: const EdgeInsets.all(24), children: [
                for (final note in prices.notes)
                  Text(note, style: figmaText(16, 22, figmaInk))
              ]));
        case AppRoutes.promotions:
          return FigmaScreen(
              title: AppL10n.of(context).t('Акции', 'Акциялар'),
              onBack: back,
              body: ListView(padding: const EdgeInsets.all(16), children: [
                for (final entry in offers.asMap().entries) ...[
                  FigmaPromoCard(
                      offer: entry.value,
                      index: entry.key,
                      onTap: () => _go(AppRoutes.promotionDetail, entry.value)),
                  const SizedBox(height: 12),
                ],
              ]));
        case AppRoutes.promotionDetail:
          final offer = args as PromotionOffer;
          return FigmaPromotionDetail(
              offer: offer,
              onBack: back,
              onAction: AppEnvironment.requestFormsEnabled
                  ? () => _go(AppRoutes.requests, const RequestPageArgs())
                  : null);
        case AppRoutes.birthdays:
          return FigmaBirthdayOverview(
              packages: previewPackages,
              rooms: PreviewRoomSection(
                onList: () => _go('/local/rooms'),
                onOpen: (room) => _go('/local/room', room),
              ),
              footer: const FigmaRootNavigation(current: 'gift'),
              onRequest: AppEnvironment.requestFormsEnabled
                  ? () => _go(AppRoutes.requests)
                  : null,
              onPackages: () => _go('/local/packages'),
              onPackage: (package) => _go('/local/packages', package));
        case '/local/packages':
          return LocalPackageComparison(
              packages: previewPackages,
              initialId: (args as BirthdayPackage?)?.id,
              onBack: back,
              onDetails: (package) => _go('/local/package', package),
              onContinue: AppEnvironment.requestFormsEnabled
                  ? (package) => _go(AppRoutes.requests,
                      RequestPageArgs(initialPackage: package))
                  : null);
        case '/local/package':
          final package = args as BirthdayPackage;
          return FigmaBirthdayDetail(
              package: package,
              onBack: back,
              rooms: PreviewRoomSection(
                detail: true,
                onList: () => _go('/local/rooms'),
                onOpen: (room) => _go('/local/room', room),
              ),
              onContinue: AppEnvironment.requestFormsEnabled
                  ? () => _go(AppRoutes.requests,
                      RequestPageArgs(initialPackage: package))
                  : null);
        case '/local/rooms':
          return PreviewRoomsPage(
            onBack: back,
            onOpen: (room) => _go('/local/room', room),
          );
        case '/local/room':
          return PreviewRoomPage(room: args as PreviewRoom, onBack: back);
        case AppRoutes.requests:
          return RequestPage(
              args: args as RequestPageArgs?,
              data: RequestPageData(
                branches: _branches,
                selectedBranch: _selected,
                children: _children,
                packages: _packages,
                birthdays: _requests,
                contacts: _requests,
                calendarPrice: previewCalendarPrice,
                availability: LocalBirthdayAvailability(),
                profile: _profiles.profile,
                submissionDescription:
                    'Запрос сохранён только в памяти локального просмотра.',
              ));
        case AppRoutes.myRequests:
          return RequestHistoryPage(
              controller: _history,
              onOpenProfile: () => _go(AppRoutes.profile));
        case AppRoutes.profile:
          return ProfilePage(
              controller: _profile,
              childrenControllerOverride: _children,
              notificationsController: _permissions,
              settingsControllerOverride: _settings,
              onOpenBranchSelection: () => _go(AppRoutes.branchSelection),
              onOpenAllRequests: () => _go(AppRoutes.myRequests),
              onLogout: _logout,
              onPickAvatar: () async =>
                  _message('Изменение фото отключено в локальном просмотре.'),
              onDeleteAccount: () => _go('/local/delete-account'),
              onOpenSecurity: () => _message(
                  'Изменение безопасности отключено в локальном просмотре.'),
              onLinkPhone: () =>
                  _message('Привязка номера отключена в локальном просмотре.'));
        case '/local/delete-account':
          return const AccountDeletionPage(
            passwordAvailable: false,
            appleAvailable: false,
            hasPhoneIdentity: false,
            hasProviderIdentity: false,
            passwordFlowWired: false,
          );
        case AppRoutes.contacts:
          return FigmaContactsView(
              branch: demoBranch,
              contacts: const BranchContactLinks(
                  branchId: 'test-almaty',
                  address: 'Тестовый адрес, 1',
                  phone: '+77000000000',
                  whatsAppPhone: '+77000000000',
                  mapUrl: '',
                  routeLabel: ''),
              onBack: back,
              onDetails: () => _go(AppRoutes.branchDetails),
              onCall: () => _message('Звонки отключены в локальном просмотре.'),
              onWhatsApp: () =>
                  _message('WhatsApp отключён в локальном просмотре.'),
              onManager: AppEnvironment.requestFormsEnabled
                  ? () => _go(AppRoutes.requests,
                      const RequestPageArgs(initialType: RequestType.contact))
                  : null);
        case AppRoutes.notifications:
          return NotificationsPage(controller: _notifications);
        case AppRoutes.tickets:
          return TicketsPage(
            repository: LocalIssuedTickets(),
            passRepository: LocalPasses(),
            branchId: demoBranch.id,
            onOpenPrices: () => _go('/local/prices'),
          );
        default:
          return FigmaScreen(
              title: 'Экран недоступен',
              onBack: back,
              body: const Center(
                  child: Text('Этот переход не входит в локальный просмотр.')));
      }
    }

    return MaterialPageRoute<dynamic>(settings: settings, builder: page);
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    _auth.dispose();
    _selected.dispose();
    _children.dispose();
    _profile.dispose();
    _settings.dispose();
    _permissions.dispose();
    _notifications.dispose();
    _history.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: _settings,
      builder: (context, _) => MaterialApp(
            navigatorKey: _navigator,
            initialRoute: switch (Uri.base.queryParameters['view']) {
              'catalog' => '/local/catalog',
              'calendar' => AppRoutes.requests,
              'error' => '/local/error',
              'offline' => '/local/offline',
              _ => null,
            },
            debugShowCheckedModeBanner: false,
            locale: Locale(_settings.locale),
            supportedLocales: const [Locale('ru'), Locale('kk')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: ThemeData(
              fontFamily: 'AuthRubik',
              brightness: _settings.isDark ? Brightness.dark : Brightness.light,
            ),
            builder: (context, child) => FigmaEntries(
                onRequests: () => _go('/gen/requests'),
                onFaq: () => _go('/gen/faq'),
                onAttractions: () => _go('/gen/attractions'),
                onMenu: () => _go('/gen/menu'),
                onDocuments: () => _go('/gen/legal'),
                onLanguageTheme: () => _go('/gen/langtheme'),
                child: SKTheme(
                  colors: _settings.isDark
                      ? SKColorScheme.dark()
                      : SKColorScheme.light(),
                  dark: _settings.isDark,
                  child: child!,
                )),
            onGenerateRoute: _route,
            home: (_firstRun && Uri.base.queryParameters['view'] == null)
                ? _gen('onb1')
                : FigmaAuthMethods(
                    phone: () => _go('/local/phone'),
                    kazakh: _settings.locale == 'kk',
                    footer: const Padding(
                        padding: EdgeInsets.only(top: 16),
                        child: Text(
                            'Локальный просмотр\n+77000000000 · violet comet fern 2048',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white70))),
                  ),
          ));
}

/// Fixture state for the first-steps scenario in the local demo.
class _QuestDemo extends ChangeNotifier {
  int balance = 150;
  final _done = <String>{};

  static const _all = [
    QuestStep(
        id: 'child',
        title: 'Добавьте ребёнка',
        titleKk: 'Баланы қосыңыз',
        art: 'assets/images/figma_child_bear.png',
        reward: 50),
    QuestStep(
        id: 'park',
        title: 'Выберите парк',
        titleKk: 'Парк таңдаңыз',
        art: 'assets/images/figma_branch_entrance.png',
        reward: 30),
    QuestStep(
        id: 'rooms',
        title: 'Комнаты',
        titleKk: 'Бөлмелер',
        art: 'assets/images/figma_room_roblox.png',
        reward: 30),
    QuestStep(
        id: 'ticket',
        title: 'Первый билет',
        titleKk: 'Алғашқы билет',
        art: 'assets/images/figma_home_ticket.png',
        reward: 100),
  ];

  List<QuestStep> get steps => [
        for (final s in _all)
          QuestStep(
              id: s.id,
              title: s.title,
              titleKk: s.titleKk,
              art: s.art,
              reward: s.reward,
              done: _done.contains(s.id)),
      ];

  int get done => _done.length;

  void complete(String id) {
    if (!_done.add(id)) return;
    balance += _all.firstWhere((s) => s.id == id).reward;
    notifyListeners();
  }
}
