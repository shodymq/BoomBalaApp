import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/availability/data/api_availability_repository.dart';
import 'package:star_kids_mobile/features/v1/presentation/widgets/v1_availability_calendar.dart';

Map<String, dynamic> _month() {
  final raw = File('test/features/availability/fixtures/month_full.json').readAsStringSync();
  return (jsonDecode(raw) as Map<String, dynamic>)['body'] as Map<String, dynamic>;
}

void main() {
  // flutter_test answers every HTTP request with 400 unless the real client is restored; this file talks to a local server.
  late HttpServer server;
  var status = 200;

  setUp(() async {
    HttpOverrides.global = null;
    status = 200;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(status == 200 ? _month() : {'error': {'code': 'availability_unavailable'}}));
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
  });

  ApiAvailabilityRepository repo() => ApiAvailabilityRepository(
        apiClient: ApiClient(baseUrl: 'http://127.0.0.1:${server.port}/api/v1'),
      );

  /// Real HTTP runs outside the fake clock: poll in real time until the calendar has answered (grid or error).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      if (find.text('01').evaluate().isNotEmpty || find.text('Календарь временно недоступен').evaluate().isNotEmpty) {
        // The client's request timeout was armed on the fake clock; the answer arrived in real time. Advance past it.
        await tester.pump(const Duration(seconds: 20));
        return;
      }
    }
  }

  Widget calendar({String minDate = '2099-05-01', String? selected, void Function(String)? onSelect}) {
    // The calendar needs only Material; the app theme would load remote fonts, which a test runner cannot fetch.
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: V1AvailabilityCalendar(
            repository: repo(),
            branchId: 'branch-main',
            month: '2099-05',
            selectedDate: selected,
            onSelectDate: onSelect ?? (_) {},
            minDate: minDate,
          ),
        ),
      ),
    );
  }

  testWidgets('a day with a free room is offered; the month shows all of its days', (tester) async {
    await tester.pumpWidget(calendar());
    await settle(tester);

    expect(find.text('01'), findsOneWidget);
    expect(find.text('31'), findsOneWidget);
    final partial = tester.getSemantics(find.bySemanticsLabel(RegExp('^15: есть свободные места')));
    expect(partial, isNotNull);
    final free = tester.getSemantics(find.bySemanticsLabel(RegExp('^01: свободно')));
    expect(free, isNotNull);
  });

  testWidgets('a tap on an offered day reports the date', (tester) async {
    String? picked;
    await tester.pumpWidget(calendar(onSelect: (d) => picked = d));
    await settle(tester);

    await tester.tap(find.text('15'));
    await tester.pump();

    expect(picked, '2099-05-15');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a day before the minimum date cannot be chosen', (tester) async {
    String? picked;
    await tester.pumpWidget(calendar(minDate: '2099-05-10', onSelect: (d) => picked = d));
    await settle(tester);

    await tester.tap(find.text('05'), warnIfMissed: false);
    await tester.pump();

    expect(picked, isNull, reason: 'a day before the minimum date is not offered');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed availability call shows an error, never selectable days', (tester) async {
    status = 503;
    String? picked;
    await tester.pumpWidget(calendar(onSelect: (d) => picked = d));
    await settle(tester);

    expect(find.text('Календарь временно недоступен'), findsOneWidget);
    expect(find.text('15'), findsNothing);
    expect(find.text('Повторить'), findsOneWidget);
    expect(picked, isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
