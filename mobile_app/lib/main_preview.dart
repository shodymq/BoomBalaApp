import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'app/di/service_registry.dart';
import 'app/router/app_router.dart';
import 'app/router/app_routes.dart';
import 'app/theme/app_theme.dart';
import 'core/api/api_client.dart';
import 'core/design_system/sk_color_scheme.dart';
import 'core/design_system/sk_theme.dart';
import 'core/design_system/widgets/star_kids_motion.dart';
import 'features/auth/data/mobile_auth_session_storage.dart';
import 'features/auth/domain/mobile_auth_session.dart';
import 'features/auth/domain/mobile_auth_user.dart';
import 'features/auth/presentation/pages/social_auth_gate_page.dart';
import 'features/birthdays/data/birthday_package_seed_data.dart';
import 'features/branches/data/branch_seed_data.dart';
import 'features/profile/presentation/pages/profile_page.dart';
import 'features/promotions/data/promotion_seed_data.dart';

final _navigatorKey = GlobalKey<NavigatorState>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kDebugMode) {
    throw StateError('Design preview is available in debug mode only.');
  }
  GoogleFonts.config.allowRuntimeFetching = false;
  ServiceRegistry.apiClient = ApiClient(
    baseUrl: 'http://preview.local',
    httpClient: MockClient(_handleRequest),
  );
  ServiceRegistry.mobileAuthSessionStorage = _PreviewSessionStorage();
  unawaited(ServiceRegistry.profileController.load());
  runApp(const _PreviewApp());
}

class _PreviewSessionStorage extends MobileAuthSessionStorage {
  MobileAuthSession _session = MobileAuthSession(
    user: const MobileAuthUser(id: 'preview', phone: '+77000000001'),
    phone: '+77000000001',
    accessToken: 'preview',
    refreshToken: 'preview',
    tokenType: 'Bearer',
    verifiedAt: DateTime.now(),
  );

  @override
  Future<MobileAuthSession?> readSession() async => _session;

  @override
  Future<MobileAuthSession?> readFreshSession() async => _session;

  @override
  Future<void> saveSession(
    MobileAuthSession session, {
    int? expectedEpoch,
    bool retainOnFailure = false,
  }) async {
    _session = session;
  }

  @override
  Future<void> clearSession() async {}
}

class _PreviewApp extends StatelessWidget {
  const _PreviewApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('kk')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => SKTheme(
        dark: false,
        colors: SKColorScheme.light(),
        child: child!,
      ),
      home: Builder(
        builder: (context) => SocialAuthGatePage(
          onPreviewContinue: () =>
              Navigator.of(context).pushReplacementNamed(AppRoutes.home),
        ),
      ),
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.profile) {
          return buildStarKidsPageRoute<dynamic>(
            settings: settings,
            page: ProfilePage(
              onLogout: () async {
                _navigatorKey.currentState!.pushNamedAndRemoveUntil(
                  '/',
                  (_) => false,
                );
              },
            ),
          );
        }
        return AppRouter.onGenerateRoute(settings);
      },
    );
  }
}

final _profile = <String, dynamic>{
  'id': 'preview',
  'firstName': 'Айдана',
  'lastName': 'Саятова',
  'phone': '+77000000001',
  'email': 'preview@example.com',
  'onboardingCompleted': true,
  'privacyConsentVersion': 'preview',
  'privacyConsentAt': '2026-01-01T00:00:00Z',
};

final _children = <Map<String, dynamic>>[
  {
    'id': 'child-1',
    'name': 'Алиса',
    'birthDate': '2018-05-12',
    'gender': 'female',
  },
];

Map<String, dynamic> _branchJson(String id) {
  final branch = getBranchById(id);
  return {
    'id': branch.id,
    'slug': branch.id,
    'name': branch.name,
    'short_label': branch.shortLabel,
    'address': branch.address,
    'working_hours': branch.workingHours,
    'description': branch.description,
    'phone': branch.phone,
    'whatsapp_phone': branch.whatsAppPhone,
    'hero_image_url': branch.heroImagePath,
    'gallery_image_urls': branch.galleryImagePaths,
    'facilities': branch.facilities,
  };
}

Map<String, dynamic> _packageJson(String id) {
  final package = getBirthdayPackageById(id)!;
  return {
    'id': package.id,
    'branch_id': defaultBranchId,
    'name': package.name,
    'price_label': package.priceLabel,
    'guest_capacity_label': package.guestLabel,
    'description': package.description,
    'highlights': package.highlights,
    'image_url': package.imagePath,
    'is_featured': package.isFeatured,
  };
}

Map<String, dynamic> _promotionJson(String id) {
  final offer = promotionSeedData.firstWhere((item) => item.id == id);
  return {
    'id': offer.id,
    'title': offer.title,
    'description': offer.description,
    'badge_label': offer.badgeLabel,
    'image_url': offer.imagePath,
    'branch_ids': offer.branchIds,
    'cta_label': offer.ctaLabel,
  };
}

Future<http.Response> _handleRequest(http.Request request) async {
  final path = request.url.path;
  final method = request.method;
  final body = request.body.isEmpty ||
          request.headers['content-type']?.contains('application/json') != true
      ? <String, dynamic>{}
      : jsonDecode(request.body) as Map<String, dynamic>;

  Object? result;
  var status = 200;
  if (path == '/me') {
    if (method == 'PATCH') _profile.addAll(body);
    result = _profile;
  } else if (path == '/me/children') {
    if (method == 'POST') {
      final child = {'id': 'child-${_children.length + 1}', ...body};
      _children.add(child);
      result = child;
    } else {
      result = {'items': _children};
    }
  } else if (path.startsWith('/me/children/')) {
    final id = path.split('/').last;
    final child = _children.firstWhere((item) => item['id'] == id);
    if (method == 'DELETE') {
      _children.remove(child);
      result = <String, dynamic>{};
    } else {
      child.addAll(body);
      result = child;
    }
  } else if (path == '/branches') {
    result = branchSeedData.map((branch) => _branchJson(branch.id)).toList();
  } else if (RegExp(r'^/branches/[^/]+$').hasMatch(path)) {
    result = _branchJson(path.split('/').last);
  } else if (RegExp(r'^/branches/[^/]+/contacts$').hasMatch(path)) {
    final branch = getBranchById(path.split('/')[2]);
    result = {
      'branch_id': branch.id,
      'address': branch.address,
      'phone': '',
      'whatsapp_phone': '',
      'map_url': '',
      'route_label': 'Как добраться',
    };
  } else if (RegExp(r'^/branches/[^/]+/menu$').hasMatch(path)) {
    result = {'branch_id': path.split('/')[2], 'categories': <Object>[]};
  } else if (path == '/birthday-packages') {
    result =
        birthdayPackageSeedData.map((item) => _packageJson(item.id)).toList();
  } else if (path.startsWith('/birthday-packages/')) {
    final id = path.split('/').last;
    if (getBirthdayPackageById(id) != null) result = _packageJson(id);
  } else if (path == '/promotions') {
    result = promotionSeedData.map((item) => _promotionJson(item.id)).toList();
  } else if (path == '/news' || path == '/news/news-1') {
    final news = {
      'id': 'news-1',
      'title': 'Праздники в BoomBala',
      'description': 'Выберите программу для семейного праздника.',
      'image_url': 'assets/brand/bb2_cake.png',
      'created_at': '2026-12-12T12:00:00Z',
    };
    result = path == '/news' ? [news] : news;
  } else if (path == '/me/qr') {
    result = {
      'qrPayload': 'BOOMBALA-PREVIEW-NOT-VALID',
      'expiresAt': DateTime.now()
          .toUtc()
          .add(const Duration(minutes: 5))
          .toIso8601String(),
    };
  } else if (path == '/notifications') {
    result = <Object>[];
  } else if (path == '/tickets') {
    result = {'items': <Object>[]};
  } else if (path == '/visits/current') {
    result = null;
  } else if (path == '/visits/history' || path == '/me/requests') {
    result = {'items': <Object>[], 'total': 0, 'visitCount': 0};
  } else if (path == '/leads/birthday' && method == 'POST') {
    result = {
      'requestId': 'preview-request',
      'submittedAt': DateTime.now().toUtc().toIso8601String(),
      'nextStep': 'Заявка сохранена в предпросмотре.',
    };
  } else if (path == '/leads/contact' && method == 'POST') {
    result = {'id': 'preview-request', 'type': 'contact', 'status': 'new'};
  } else if (path.startsWith('/news/') && path.endsWith('/events')) {
    result = <String, dynamic>{};
  } else {
    status = 404;
    result = {
      'error': {'message': 'Недоступно в предпросмотре.'}
    };
  }
  return http.Response.bytes(
    utf8.encode(jsonEncode(result)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}
