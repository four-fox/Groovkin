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
import 'package:groovkin/View/GroovkinUser/UserBottomView/RecommendedForUserModel.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/userHistory/UserMyEvents.dart';
import 'package:groovkin/View/bottomNavigation/event_feed_cache.dart';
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
        return Directory.systemTemp.createTempSync('groovkin-my-events').path;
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

  test('paginated upcoming payload keeps nullable event fields', () {
    final model = RecommendedEventsModel.fromJson(
      _page([_event(id: 7, title: 'Stage Listener Session')]),
    );
    final event = model.data!.data!.single;

    expect(model.data!.currentPage, 1);
    expect(event.eventTitle, 'Stage Listener Session');
    expect(event.status, 'accepted');
    expect(event.venue, isNull);
    expect(event.venueId, isNull);
    expect(event.featuring, isNull);
    expect(event.acceptedBy, isNull);
    expect(event.paymentSchedule, isNull);
    expect(event.maxCapacity, isNull);
    expect(event.startDateTime, DateTime.parse('2026-12-01 18:00:00'));
    expect(event.user, isNull);
  });

  test('pagination keeps the first going event when the next page repeats it',
      () async {
    adapter.includeNext = true;
    final controller = Get.find<HomeController>();
    await controller.getRecommended(url: EventFeedCache.upcomingFeed);
    expect(
      controller
          .feedPage(EventFeedCache.upcomingFeed)!
          .data!
          .data!
          .map((event) => event.id)
          .toList(),
      [7],
    );

    await controller.getRecommended(
      url: EventFeedCache.upcomingFeed,
      fullUrl: 'http://127.0.0.1:8000/api/user-upcoming-events?page=2',
    );
    expect(
      controller
          .feedPage(EventFeedCache.upcomingFeed)!
          .data!
          .data!
          .map((event) => event.id)
          .toList(),
      [7, 8],
    );

    adapter.failUpcoming = true;
    await controller.getRecommended(url: EventFeedCache.upcomingFeed);
    expect(
      controller
          .feedPage(EventFeedCache.upcomingFeed)!
          .data!
          .data!
          .map((event) => event.id)
          .toList(),
      [7, 8],
    );
    expect(
      adapter.uris.any((uri) => uri.host == 'groovkin.gologonow.app'),
      isFalse,
    );
  });

  testWidgets('null-venue going event renders and opens event details',
      (tester) async {
    await _pump(tester, const UpcomingEvent());

    expect(find.text('Stage Listener Session'), findsOneWidget);
    expect(find.text('The Burning Cactus'), findsNothing);
    expect(find.byType(ErrorWidget), findsNothing);
    _expectNoExceptions(tester);

    final stored = Get.find<HomeController>()
        .feedPage(EventFeedCache.upcomingFeed)!
        .data!
        .data!;
    final going = stored.firstWhere((event) => event.id == 7);
    expect(going.status, 'accepted');
    expect(going.venue, isNull);

    await tester.tap(find.text('Stage Listener Session'));
    await _pumpFrames(tester);
    expect(find.text('opened 7'), findsOneWidget);

    Get.back();
    await _pumpFrames(tester);

    expect(find.text('Stage Listener Session'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);
    _expectNoExceptions(tester);
  });

  testWidgets('empty upcoming list stays on the going empty state',
      (tester) async {
    adapter.emptyUpcoming = true;
    await _pump(tester, const UpcomingEvent());

    expect(
      find.text(
        'No upcoming events yet. Events you mark as Going will show here.',
      ),
      findsOneWidget,
    );
    expect(find.byType(ErrorWidget), findsNothing);
    _expectNoExceptions(tester);
  });

  testWidgets('history and cancelled tabs render events without a venue',
      (tester) async {
    await _pump(tester, const MyEventsScreen());

    expect(find.text('Stage Listener Session'), findsOneWidget);
    await tester.tap(find.text('History'));
    await _pumpFrames(tester);

    expect(find.text('Past Events'), findsOneWidget);
    expect(find.text('Cancelled Events'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await _pumpFrames(tester);
    expect(find.text('Past Listener Session'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await _pumpFrames(tester);
    expect(find.text('Cancelled Listener Session'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);
    final errors = _takeExceptions(tester);
    expect(
      errors.where((error) => '$error'.contains('Null check operator')),
      isEmpty,
    );
  });
}

Future<void> _pump(WidgetTester tester, Widget home) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    GetMaterialApp(
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: const Color(0xffffffff),
        cardColor: const Color(0xffffffff),
        scaffoldBackgroundColor: const Color(0xff000000),
      ),
      getPages: [
        GetPage(
          name: Routes.userEventDetailsScreen,
          page: () => const _OpenedEvent(),
        ),
      ],
      home: home,
    ),
  );
  await tester.pumpAndSettle(
    const Duration(milliseconds: 50),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 3),
  );
}

/// Advances a short, bounded number of frames.
Future<void> _pumpFrames(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

List<Object?> _takeExceptions(WidgetTester tester) {
  final errors = <Object?>[];
  Object? error;
  while ((error = tester.takeException()) != null) {
    errors.add(error);
  }
  return errors;
}

void _expectNoExceptions(WidgetTester tester) {
  expect(_takeExceptions(tester), isEmpty);
}

class _OpenedEvent extends StatelessWidget {
  const _OpenedEvent();

  @override
  Widget build(BuildContext context) {
    final args = Get.arguments;
    final id = args is Map ? args['statusText'] : '';
    return Scaffold(body: Text('opened $id'));
  }
}

class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw StateError('listener my events test blocked a live socket');
  }
}

class _LocalAdapter implements HttpClientAdapter {
  final uris = <Uri>[];
  bool emptyUpcoming = false;
  bool failUpcoming = false;
  bool includeNext = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    uris.add(options.uri);
    final path = options.uri.path;
    if (path.endsWith('/user-upcoming-events')) {
      if (failUpcoming) {
        return _body(
          {'status': false, 'message': 'unavailable', 'data': null},
          404,
        );
      }
      if (emptyUpcoming) {
        return _body(_page(<Map<String, dynamic>>[], next: null));
      }
      if (options.uri.queryParameters['page'] == '2') {
        return _body(_page([
          _event(id: 7, title: 'Stage Listener Session'),
          _event(id: 8, title: 'Stage Listener Session 2'),
        ], next: null, page: 2));
      }
      return _body(_page(
        [_event(id: 7, title: 'Stage Listener Session')],
        next: includeNext
            ? 'http://127.0.0.1:8000/api/user-upcoming-events?page=2'
            : null,
      ));
    }
    if (path.endsWith('/past-events')) {
      return _body(_page([
        _event(id: 11, title: 'Past Listener Session'),
      ]));
    }
    if (path.endsWith('/cancelled-events')) {
      return _body(_page([
        _event(id: 12, title: 'Cancelled Listener Session'),
      ]));
    }
    return _body(_page(<Map<String, dynamic>>[]));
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

Map<String, dynamic> _page(
  List<Map<String, dynamic>> events, {
  String? next,
  int page = 1,
}) {
  return {
    'status': true,
    'message': 'Show Upcoming Events successfully',
    'data': {
      'current_page': page,
      'data': events,
      'first_page_url':
          'http://127.0.0.1:8000/api/user-upcoming-events?page=1',
      'from': events.isEmpty ? null : 1,
      'last_page': next == null ? page : page + 1,
      'last_page_url': 'http://127.0.0.1:8000/api/user-upcoming-events?page=2',
      'next_page_url': next,
      'path': 'http://127.0.0.1:8000/api/user-upcoming-events',
      'per_page': 12,
      'prev_page_url': null,
      'to': events.isEmpty ? null : events.length,
      'total': events.length,
    },
  };
}

Map<String, dynamic> _event({required int id, required String title}) {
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
    'venue_id': null,
    'accepted_by': null,
    'event_timezone': null,
    'country_code': null,
    'state_code': null,
    'city_name': null,
    'postal_code': null,
    'status': 'accepted',
    'save_draft': 0,
    'venue': null,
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
