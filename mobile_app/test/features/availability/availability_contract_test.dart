import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/availability/data/api_availability_repository.dart';
import 'package:star_kids_mobile/features/availability/domain/availability.dart';
import 'package:star_kids_mobile/features/availability/domain/availability_parser.dart';
import 'package:star_kids_mobile/features/availability/domain/availability_views.dart';

/// Real responses of BoomBalaApp codex/public-availability-v1 (current head), captured with its own test setup.
Map<String, dynamic> _body(String name) {
  final raw = File('test/features/availability/fixtures/$name.json').readAsStringSync();
  return (jsonDecode(raw) as Map<String, dynamic>)['body'] as Map<String, dynamic>;
}

Map<String, dynamic> _copy(Map<String, dynamic> body) =>
    jsonDecode(jsonEncode(body)) as Map<String, dynamic>;

const _branch = 'branch-main';
const _date = '2099-05-15';

void main() {
  // This file talks to a real loopback server; the widget test binding would answer every request with 400.
  setUpAll(() {
    HttpOverrides.global = null;
  });

  group('frozen contract: parsing', () {
    test('a day answer parses into rooms, slots, cells and packages', () {
      final r = parseAvailability(_body('date_busy_and_free'));
      expect(r.branchId, _branch);
      expect(r.date, _date);
      expect(r.month, isNull);
      expect(r.rooms.map((x) => x.id), ['room-main-a', 'room-main-b']);
      expect(r.slots.map((x) => x.id), ['slot-morning', 'slot-evening']);
      expect(r.availability.length, 4);
      expect(r.packages.single.priceKzt, 55000);
    });

    test('a month answer has no date and every cell carries its own date', () {
      final r = parseAvailability(_body('month_full'));
      expect(r.date, isNull);
      expect(r.month, '2099-05');
      expect(r.availability.map((c) => c.date).toSet().length, 31);
    });

    test('an unknown cell status is a contract error, not a busy or a free cell', () {
      final body = _copy(_body('date_busy_and_free'));
      (body['availability'] as List)[0]['status'] = 'unavailable';
      expect(() => parseAvailability(body), throwsA(isA<AvailabilityContractException>()));
    });

    test('missing arrays and malformed dates are contract errors', () {
      final noSlots = _copy(_body('date_busy_and_free'))..remove('slots');
      expect(() => parseAvailability(noSlots), throwsA(isA<AvailabilityContractException>()));
      final badDate = _copy(_body('date_busy_and_free'))..['date'] = '15.05.2099';
      expect(() => parseAvailability(badDate), throwsA(isA<AvailabilityContractException>()));
      final both = _copy(_body('date_busy_and_free'))..['month'] = '2099-05';
      expect(() => parseAvailability(both), throwsA(isA<AvailabilityContractException>()));
    });

    test('fields outside the contract (customer data) are not carried into the model', () {
      final body = _copy(_body('date_busy_and_free'));
      (body['availability'] as List).first['customer'] = 'Айжан Тестова';
      final cell = parseAvailability(body).availability.first;
      expect(cell.toString().contains('Айжан'), isFalse);
      expect(cell.roomId, 'room-main-a');
    });
  });

  group('day view: free, busy, unknown', () {
    test('free rooms per slot come from the free cells; a slot with no free room is busy', () {
      final view = buildDayView(
        response: parseAvailability(_body('date_busy_and_free')),
        branchId: _branch,
        date: _date,
        packageIds: const ['package-main'],
      );
      final morning = view.slots.firstWhere((s) => s.slot.id == 'slot-morning');
      final evening = view.slots.firstWhere((s) => s.slot.id == 'slot-evening');
      expect(morning.freeRooms.map((r) => r.id), ['room-main-b']);
      expect(evening.freeRooms.map((r) => r.id), ['room-main-a']);
      expect(morning.isBusy, isFalse);
    });

    test('when every cell is busy every slot is busy, not hidden', () {
      final body = _copy(_body('date_busy_and_free'));
      for (final c in body['availability'] as List) {
        (c as Map<String, dynamic>)['status'] = 'busy';
      }
      final view = buildDayView(
        response: parseAvailability(body),
        branchId: _branch,
        date: _date,
        packageIds: const [],
      );
      expect(view.slots.every((s) => s.isBusy), isTrue);
    });

    test('a missing cell is an error: the place is never shown as free', () {
      final body = _copy(_body('date_busy_and_free'));
      (body['availability'] as List).removeAt(1);
      expect(
        () => buildDayView(response: parseAvailability(body), branchId: _branch, date: _date, packageIds: const []),
        throwsA(isA<AvailabilityIncompleteException>()),
      );
    });

    test('a duplicate cell is an error', () {
      final body = _copy(_body('date_busy_and_free'));
      (body['availability'] as List).add(Map<String, dynamic>.from((body['availability'] as List).first as Map));
      expect(
        () => buildDayView(response: parseAvailability(body), branchId: _branch, date: _date, packageIds: const []),
        throwsA(isA<AvailabilityIncompleteException>()),
      );
    });

    test('a different branch or a different date is refused', () {
      final response = parseAvailability(_body('date_busy_and_free'));
      expect(
        () => buildDayView(response: response, branchId: 'branch-other', date: _date, packageIds: const []),
        throwsA(isA<AvailabilityIncompleteException>()),
      );
      expect(
        () => buildDayView(response: response, branchId: _branch, date: '2099-05-16', packageIds: const []),
        throwsA(isA<AvailabilityIncompleteException>()),
      );
    });

    test('prices: the catalog base price is shown with its origin; no price means unknown', () {
      final response = parseAvailability(_body('date_busy_and_free'));
      final view = buildDayView(
        response: response,
        branchId: _branch,
        date: _date,
        packageIds: const ['package-main', 'package-not-in-answer'],
      );
      expect(view.prices['package-main']!.amountKzt, 55000);
      expect(view.prices['package-main']!.source, 'catalog_base');
      expect(view.prices['package-not-in-answer'], isNull, reason: 'unknown is null, never 0');
    });

    test('a price with an unknown origin is refused', () {
      final body = _copy(_body('date_busy_and_free'));
      (body['packages'] as List).first['priceSource'] = 'promo_guess';
      final response = parseAvailability(body);
      expect(
        () => buildDayView(response: response, branchId: _branch, date: _date, packageIds: const ['package-main']),
        throwsA(isA<AvailabilityContractException>()),
      );
    });
  });

  group('month view', () {
    test('every date of the month gets a state; the busy date is partial', () {
      final view = buildMonthView(
        response: parseAvailability(_body('month_full')),
        branchId: _branch,
        month: '2099-05',
      );
      expect(view.days.length, 31);
      expect(view.days['2099-05-15'], DayState.partial);
      expect(view.days['2099-05-01'], DayState.free);
    });

    test('a month with a missing day is refused', () {
      final body = _copy(_body('month_full'));
      (body['availability'] as List).removeWhere((c) => (c as Map)['date'] == '2099-05-20');
      expect(
        () => buildMonthView(response: parseAvailability(body), branchId: _branch, month: '2099-05'),
        throwsA(isA<AvailabilityIncompleteException>()),
      );
    });
  });

  group('repository over HTTP: failures are failures, never an empty calendar', () {
    late HttpServer server;
    late Map<String, ({int status, Map<String, dynamic> body})> routes;

    setUp(() async {
      routes = {};
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final route = routes[request.uri.toString()];
        request.response.statusCode = route?.status ?? 404;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(route?.body ?? {'error': {'code': 'not_found'}}));
        await request.response.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    ApiAvailabilityRepository repo() {
      final base = 'http://127.0.0.1:${server.port}/api/v1';
      return ApiAvailabilityRepository(apiClient: ApiClient(baseUrl: base));
    }

    const dayPath = '/api/v1/public/availability?branchId=branch-main&date=2099-05-15';

    test('a successful day call returns the parsed answer', () async {
      routes[dayPath] = (status: 200, body: _body('date_busy_and_free'));
      final out = await repo().day(branchId: _branch, date: _date);
      expect(out, isA<Success<AvailabilityResponse>>());
    });

    test('503 availability_unavailable is a Failure: no slots are shown', () async {
      routes[dayPath] = (status: 503, body: _body('unconfigured_catalog'));
      final out = await repo().day(branchId: _branch, date: _date);
      expect(out, isA<Failure<AvailabilityResponse>>());
    });

    test('an unknown branch (404) is a Failure', () async {
      routes[dayPath] = (status: 404, body: _body('date_unknown_branch'));
      final out = await repo().day(branchId: _branch, date: _date);
      expect(out, isA<Failure<AvailabilityResponse>>());
    });

    test('a malformed 200 answer is a Failure, not a free calendar', () async {
      final bad = _copy(_body('date_busy_and_free'))..['availability'] = 'nope';
      routes[dayPath] = (status: 200, body: bad);
      final out = await repo().day(branchId: _branch, date: _date);
      expect(out, isA<Failure<AvailabilityResponse>>());
    });

    test('no server at all is a Failure', () async {
      await server.close(force: true);
      // A port nothing listens on: connection refused.
      final closed = ApiAvailabilityRepository(apiClient: ApiClient(baseUrl: 'http://127.0.0.1:1/api/v1'));
      final out = await closed.day(branchId: _branch, date: _date);
      expect(out, isA<Failure<AvailabilityResponse>>());
    });
  });
}
