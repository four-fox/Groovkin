import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/userBottomNav.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/userHome.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/config/groovkin_environment.dart';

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
        return Directory.systemTemp.createTempSync('groovkin-happening').path;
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
    API().sp.write('role', 'User');
    GroovkinEnvironment.install(
      GroovkinEnvironment.resolve(
        releaseMode: false,
        environmentName: 'staging',
        stagingApiBase: 'http://127.0.0.1:8000/api/',
        stagingSocketOrigin: 'http://127.0.0.1:8000',
      ),
    );
    Get.put(HomeController());
  });

  tearDown(() {
    API.silenceToastsForTests = false;
    API().dio.httpClientAdapter = previousTransport;
    GroovkinEnvironment.resetForTests();
    Get.reset();
  });

  tearDownAll(() {
    HttpOverrides.global = null;
  });

  testWidgets('Happening Now expands when the venue is null', (tester) async {
    final overflows = _captureOverflows();
    await _pumpHome(tester);

    await _toggle(tester, 'Happening Now');

    expect(find.text('Stage Happening Session'), findsOneWidget);
    expect(find.text('Local staging'), findsOneWidget);
    expect(find.textContaining('Dec'), findsOneWidget);
    expect(find.text('Welcome to Groovkin'), findsOneWidget);
    expect(find.text('The Burning Cactus'), findsNothing);
    expect(find.text('Open Lot'), findsNothing);
    expect(find.byType(ErrorWidget), findsNothing);

    final shown = Get.find<HomeController>().userOngoing!.data!.data!.single;
    expect(shown.venue, isNull);
    expect(shown.venueId, isNull);
    expect(shown.status, 'accepted');
    expect(shown.featuring, isNull);
    expect(shown.user, isNull);

    await tester.tap(find.text('Stage Happening Session'));
    await _settle(tester);
    expect(find.text('opened 41'), findsOneWidget);

    Get.back();
    await _settle(tester);
    await _toggle(tester, 'Happening Now');
    expect(find.text('Stage Happening Session'), findsNothing);
    expect(overflows, isEmpty);
    _expectNoNullCheck(tester);
  });

  testWidgets('Happening Now keeps a venue name when venue.user is null',
      (tester) async {
    final overflows = _captureOverflows();
    adapter.venueMode = _VenueMode.nameOnly;
    await _pumpHome(tester);
    await _toggle(tester, 'Happening Now');

    expect(find.text('Stage Happening Session'), findsOneWidget);
    expect(find.text('Open Lot'), findsOneWidget);
    expect(find.text('The Burning Cactus'), findsNothing);
    expect(find.byType(ErrorWidget), findsNothing);

    final shown = Get.find<HomeController>().userOngoing!.data!.data!.single;
    expect(shown.venue!.venueName, 'Open Lot');
    expect(shown.venue!.user, isNull);
    expect(shown.status, 'accepted');
    expect(overflows, isEmpty);
    _expectNoNullCheck(tester);
  });

  testWidgets('Happening Now shows a complete venue without inventing fields',
      (tester) async {
    adapter.venueMode = _VenueMode.complete;
    await _pumpHome(tester);
    await _toggle(tester, 'Happening Now');

    expect(find.text('The Burning Cactus'), findsOneWidget);
    expect(find.text('Stage Organizer'), findsNothing);
    final shown = Get.find<HomeController>().userOngoing!.data!.data!.single;
    expect(shown.venue!.user!.name, 'Stage Organizer');
    expect(shown.status, 'accepted');
    _expectNoNullCheck(tester);
  });

  testWidgets('Nearby and Top rated expand when the venue is null',
      (tester) async {
    final overflows = _captureOverflows();
    await _pumpHome(tester, size: const Size(400, 900));

    await _toggle(tester, 'Nearby This Week');
    expect(find.text('Stage Nearby Session'), findsOneWidget);
    expect(find.text('Local staging'), findsWidgets);

    await _toggle(tester, 'Top rated');
    expect(find.text('Stage Top Rated Session'), findsOneWidget);
    expect(find.text('The Burning Cactus'), findsNothing);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(overflows, isEmpty);
    _expectNoNullCheck(tester);
  });

  test('a failed Happening Now reload keeps the cards already shown', () async {
    final controller = Get.find<HomeController>();
    await controller.getOngoingEventUser();
    expect(
      controller.userOngoing!.data!.data!.single.eventTitle,
      'Stage Happening Session',
    );

    adapter.ongoingStatus = 500;
    await controller.getOngoingEventUser();

    expect(controller.userOngoingLoader.value, isTrue);
    expect(
      controller.userOngoing!.data!.data!.single.eventTitle,
      'Stage Happening Session',
    );
    expect(controller.userOngoing!.data!.data!.single.status, 'accepted');
    expect(controller.userOngoing!.data!.data!.single.venue, isNull);
  });

  test('malformed Happening Now JSON does not replace a valid list', () async {
    final controller = Get.find<HomeController>();
    await controller.getOngoingEventUser();
    expect(
      controller.userOngoing!.data!.data!.single.eventTitle,
      'Stage Happening Session',
    );

    adapter.ongoingMalformed = true;
    await controller.getOngoingEventUser();

    expect(controller.userOngoingLoader.value, isTrue);
    expect(
      controller.userOngoing!.data!.data!.single.eventTitle,
      'Stage Happening Session',
    );
    expect(controller.userOngoing!.data!.data!.single.venue, isNull);
  });

  test('a session switch drops an in-flight Happening Now response', () async {
    final hold = Completer<void>();
    adapter.holdOngoing = hold;
    final controller = Get.find<HomeController>();
    final pending = controller.getOngoingEventUser();
    await Future<void>.delayed(Duration.zero);
    controller.clearCachedEventFeeds();
    hold.complete();
    await pending;

    expect(controller.userOngoing, isNull);
    expect(controller.userOngoingLoader.value, isTrue);
  });

  testWidgets('listener home header starts below the status bar', (tester) async {
    final overflows = _captureOverflows();
    selectUserIndexxx.value = 0;
    addTearDown(() => selectUserIndexxx.value = 0);
    const topInset = 48.0;
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: topInset, bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(top: topInset, bottom: 48);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);

    await tester.pumpWidget(
      const GetMaterialApp(home: UserBottomNavigationNav()),
    );
    await _settle(tester);

    final welcome = tester.getRect(find.text('Welcome to Groovkin'));
    expect(welcome.top, greaterThanOrEqualTo(topInset));
    expect(welcome.top, lessThan(topInset + 20));
    expect(welcome.left, greaterThanOrEqualTo(0));
    expect(welcome.right, lessThanOrEqualTo(360));

    final zip = tester.getRect(find.textContaining('ZIP Code'));
    expect(zip.top, greaterThanOrEqualTo(topInset));
    expect(zip.right, lessThanOrEqualTo(360));
    expect(zip.left, greaterThan(welcome.left));

    final notification = tester.getRect(find.byIcon(Icons.notification_important));
    expect(notification.top, greaterThanOrEqualTo(topInset));
    expect(notification.right, lessThanOrEqualTo(360));

    expect(find.text('Happening Now'), findsOneWidget);
    expect(find.byType(SingleChildScrollView), findsWidgets);
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Settings')).dy, greaterThan(welcome.bottom));
    expect(overflows, isEmpty);
    _expectNoNullCheck(tester);
  });

  test('the first Happening Now failure finishes loading without cards',
      () async {
    adapter.ongoingStatus = 404;
    final controller = Get.find<HomeController>();
    await controller.getOngoingEventUser();

    expect(controller.userOngoingLoader.value, isTrue);
    expect(controller.userOngoing, isNull);
  });
}

Future<void> _pumpHome(
  WidgetTester tester, {
  Size size = const Size(400, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    GetMaterialApp(
      getPages: [
        GetPage(
          name: Routes.userEventDetailsScreen,
          page: () => Scaffold(
            body: Text('opened ${Get.arguments['statusText']}'),
          ),
        ),
      ],
      home: const UserHomeScreen(),
    ),
  );
  await _settle(tester);
}

Future<void> _toggle(WidgetTester tester, String title) async {
  final header = find.widgetWithText(Row, title);
  await tester.tap(
    find.descendant(of: header, matching: find.byType(Icon)),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

List<String> _captureOverflows() {
  final original = FlutterError.onError;
  final overflows = <String>[];
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (text.contains('overflowed')) overflows.add(text);
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
  return overflows;
}

void _expectNoNullCheck(WidgetTester tester) {
  final exception = tester.takeException();
  expect(exception, isNull);
}

class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return _BlockedClient();
  }
}

class _BlockedClient implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

enum _VenueMode { none, nameOnly, complete }

class _LocalAdapter implements HttpClientAdapter {
  _VenueMode venueMode = _VenueMode.none;
  int ongoingStatus = 200;
  bool ongoingMalformed = false;
  Completer<void>? holdOngoing;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    final hold = holdOngoing;
    if (hold != null && path.endsWith('/user-interested-on-going-list')) {
      await hold.future;
    }
    if (path.endsWith('/user-interested-on-going-list')) {
      if (ongoingMalformed) {
        return _body({
          'status': true,
          'message': 'Show Events successfully',
          'data': 'not-a-page',
        });
      }
      return _body(
        _page([
          _event(
            id: 41,
            title: 'Stage Happening Session',
            venue: _venue(),
          ),
        ]),
        ongoingStatus,
      );
    }
    if (path.endsWith('/near-by-events')) {
      return _body(_page([
        _event(id: 42, title: 'Stage Nearby Session'),
      ]));
    }
    if (path.endsWith('/top-rated-events')) {
      return _body(_page([
        _event(id: 43, title: 'Stage Top Rated Session'),
      ]));
    }
    if (path.endsWith('/recommended-for-you-events')) {
      return _body(_page(const <Map<String, dynamic>>[]));
    }
    return _body({
      'status': true,
      'message': 'ok',
      'data': <String, dynamic>{},
    });
  }

  Map<String, dynamic>? _venue() {
    switch (venueMode) {
      case _VenueMode.none:
        return null;
      case _VenueMode.nameOnly:
        return {
          'id': 4,
          'venue_name': 'Open Lot',
          'user': null,
        };
      case _VenueMode.complete:
        return {
          'id': 5,
          'venue_name': 'The Burning Cactus',
          'user': {
            'id': 9,
            'name': 'Stage Organizer',
          },
        };
    }
  }

  @override
  void close({bool force = false}) {}

  ResponseBody _body(Map<String, dynamic> json, [int status = 200]) {
    return ResponseBody.fromString(
      jsonEncode(json),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

Map<String, dynamic> _page(List<Map<String, dynamic>> events) {
  return {
    'status': true,
    'message': 'Show Events successfully',
    'data': {
      'current_page': 1,
      'data': events,
      'first_page_url': 'http://127.0.0.1:8000/api/events?page=1',
      'from': events.isEmpty ? null : 1,
      'last_page': 1,
      'last_page_url': 'http://127.0.0.1:8000/api/events?page=1',
      'next_page_url': null,
      'path': 'http://127.0.0.1:8000/api/events',
      'per_page': 12,
      'prev_page_url': null,
      'to': events.isEmpty ? null : events.length,
      'total': events.length,
    },
  };
}

Map<String, dynamic> _event({
  required int id,
  required String title,
  Map<String, dynamic>? venue,
}) {
  return {
    'id': id,
    'event_title': title,
    'featuring': null,
    'about': null,
    'start_date_time': '2026-12-01 18:00:00',
    'end_date_time': '2026-12-01 21:00:00',
    'max_capacity': null,
    'payment_schedule': null,
    'location': 'Local staging',
    'latitude': null,
    'longitude': null,
    'user_id': 3,
    'venue_id': venue == null ? null : venue['id'],
    'accepted_by': null,
    'event_timezone': null,
    'status': 'accepted',
    'save_draft': 0,
    'venue': venue,
    'user': null,
    'banner_image': null,
    'profile_picture': <Map<String, dynamic>>[],
    'services': <Map<String, dynamic>>[],
    'hardwares': <Map<String, dynamic>>[],
    'genre': <Map<String, dynamic>>[],
    'eventMusicChoiceTags': <Map<String, dynamic>>[],
    'eventActivityChoiceTags': <Map<String, dynamic>>[],
    'hashtags': <Map<String, dynamic>>[],
  };
}
