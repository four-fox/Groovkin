import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/View/bottomNavigation/bottomNavigation.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/upcomingEvents/upcomingEvents.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/payment/payment_models.dart';
import 'package:groovkin/payment/payment_repository.dart';
import 'package:groovkin/payment/stripe_connect_controller.dart';
import 'package:groovkin/payment/stripe_connect_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _LocalAdapter adapter;
  late HttpClientAdapter previousTransport;

  setUpAll(() async {
    HttpOverrides.global = _NoNetwork();
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-home-layout').path;
      }
      return null;
    });
    await GetStorage.init();
  });

  setUp(() {
    Get.testMode = true;
    API.silenceToastsForTests = true;
    previousTransport = API().dio.httpClientAdapter;
    adapter = _LocalAdapter();
    API().dio.httpClientAdapter = adapter;
    API().sp.write('role', 'eventOrganizer');
    selectIndexxx.value = 0;
    GroovkinEnvironment.install(
      GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'staging',
        stagingApiBase: 'http://127.0.0.1:8000/api/',
        stagingSocketOrigin: 'http://127.0.0.1:8000',
      ),
    );
    Get.put(
      StripeConnectController(repository: _IncompleteConnectRepository()),
      permanent: true,
    );
  });

  tearDown(() {
    API.silenceToastsForTests = false;
    API().dio.httpClientAdapter = previousTransport;
    selectIndexxx.value = 0;
    GroovkinEnvironment.resetForTests();
    Get.reset();
  });

  testWidgets('organizer home card, scroll, tabs, and null-venue event',
      (tester) async {
    adapter.upcomingCount = 4;
    await _pumpOrganizerHome(tester);

    expect(find.text('Welcome Event Organizer'), findsOneWidget);
    expect(find.text('Complete Payout Setup'), findsNWidgets(2));
    expect(find.text('Stage Upcoming Session'), findsOneWidget);
    expect(find.text('Draft Events'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);
    _expectNoExceptions(tester);

    final card = tester.getSize(find.byType(StripeConnectStatusCard));
    final tabBody = tester.getSize(find.byType(TabBarView));
    expect(card.height, greaterThan(70));
    expect(card.height, lessThan(220));
    expect(card.height, lessThan(tabBody.height * 0.5));
    expect(
      tester.getBottomLeft(find.byType(StripeConnectStatusCard)).dy,
      lessThan(tester.getTopLeft(find.text('Stage Upcoming Session')).dy),
    );

    final scroll = _verticalScroll(tester);
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    final before = scroll.position.pixels;
    await tester.drag(find.byType(UpcomingEvents), const Offset(0, -280));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(before));
    await tester.ensureVisible(find.text('Stage Upcoming Session 4'));
    await tester.pumpAndSettle();
    expect(find.text('Stage Upcoming Session 4').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('Draft Events'));
    await tester.pumpAndSettle();
    expect(find.text('Draft Events').hitTestable(), findsOneWidget);
    expect(find.text('View All '), findsWidgets);
    _expectNoExceptions(tester);

    final navTop = tester.getTopLeft(find.text('Analytics')).dy;
    final viewAll = tester.getRect(find.text('View All'));
    final viewportBottom = tester
        .getBottomLeft(
          find
              .descendant(
                of: find.byType(UpcomingEvents),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .dy;
    expect(viewAll.bottom, lessThanOrEqualTo(navTop + 1));
    expect(viewportBottom, lessThanOrEqualTo(navTop + 1));
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('My Groovkin'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Requests'));
    await tester.pumpAndSettle();
    expect(find.text('No Data'), findsWidgets);
    expect(find.text('Stage Upcoming Session').hitTestable(), findsNothing);
    _expectNoExceptions(tester);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('No Data'), findsWidgets);
    _expectNoExceptions(tester);

    await tester.tap(find.text('Scheduled'));
    await tester.pumpAndSettle();
    expect(find.text('Stage Upcoming Session').hitTestable(), findsOneWidget);
    expect(find.text('View All'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);
    _expectNoExceptions(tester);

    expect(
      adapter.uris.every((uri) => uri.host == '127.0.0.1'),
      isTrue,
    );
    expect(
      adapter.uris.any((uri) => uri.host == 'groovkin.gologonow.app'),
      isFalse,
    );
  });

  testWidgets('empty organizer home keeps the payout card compact',
      (tester) async {
    adapter.upcomingCount = 0;
    await _pumpOrganizerHome(tester);

    expect(find.text('No Data'), findsWidgets);
    expect(find.text('Draft Events'), findsOneWidget);
    expect(find.text('Complete Payout Setup'), findsNWidgets(2));
    expect(find.byType(ErrorWidget), findsNothing);

    final card = tester.getSize(find.byType(StripeConnectStatusCard));
    expect(card.height, lessThan(220));
    await tester.ensureVisible(find.text('Draft Events'));
    await tester.pumpAndSettle();
    expect(find.text('Draft Events').hitTestable(), findsOneWidget);
    expect(find.text('No Data').hitTestable(), findsWidgets);
    _expectNoExceptions(tester);
  });
}

Future<void> _pumpOrganizerHome(WidgetTester tester) async {
  tester.view.devicePixelRatio = 2.625;
  tester.view.physicalSize = const Size(1080, 2400);
  const top = 24 * 2.625;
  const bottom = 48 * 2.625;
  tester.view.padding = const FakeViewPadding(top: top, bottom: bottom);
  tester.view.viewPadding = const FakeViewPadding(top: top, bottom: bottom);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetPadding);
  addTearDown(tester.view.resetViewPadding);

  await tester.pumpWidget(
    GetMaterialApp(
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: const Color(0xffffffff),
        cardColor: const Color(0xffffffff),
        scaffoldBackgroundColor: const Color(0xff000000),
      ),
      home: const BottomNavigationView(),
    ),
  );
  await tester.pumpAndSettle();
}

ScrollableState _verticalScroll(WidgetTester tester) {
  final element = find
      .descendant(
        of: find.byType(UpcomingEvents),
        matching: find.byType(Scrollable),
      )
      .evaluate()
      .cast<StatefulElement>()
      .firstWhere(
        (element) =>
            ((element.state as ScrollableState).position.axis) ==
            Axis.vertical,
      );
  return element.state as ScrollableState;
}

void _expectNoExceptions(WidgetTester tester) {
  final errors = <Object?>[];
  Object? error;
  while ((error = tester.takeException()) != null) {
    errors.add(error);
  }
  expect(errors, isEmpty);
}

class _IncompleteConnectRepository extends PaymentRepository {
  @override
  Future<StripeConnectStatus> getConnectStatus() async {
    return StripeConnectStatus(onboardingComplete: false);
  }
}

class _LocalAdapter implements HttpClientAdapter {
  final uris = <Uri>[];
  int upcomingCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    uris.add(options.uri);
    final path = options.uri.path;
    final List<Map<String, dynamic>> events;
    if (path.contains('upcoming-events')) {
      events = [
        for (var index = 0; index < upcomingCount; index++)
          _event(
            index + 1,
            index == 0
                ? 'Stage Upcoming Session'
                : 'Stage Upcoming Session ${index + 1}',
          ),
      ];
    } else {
      events = const [];
    }
    return ResponseBody.fromString(
      jsonEncode({
        'status': true,
        'message': 'ok',
        'data': {
          'current_page': 1,
          'data': events,
          'next_page_url': null,
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  Map<String, dynamic> _event(int id, String title) {
    return {
      'id': id,
      'event_title': title,
      'start_date_time': '2026-11-20 21:12:44',
      'end_date_time': '2026-11-20 23:12:44',
      'location': 'Local staging',
      'venue': null,
      'user': null,
      'status': 'accepted',
    };
  }

  @override
  void close({bool force = false}) {}
}

class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw StateError('Organizer home layout tests must not use the network.');
  }
}
