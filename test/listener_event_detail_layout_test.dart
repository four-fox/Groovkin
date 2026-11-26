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
import 'package:groovkin/View/GroovkinUser/UserBottomView/userEventDetailsScreen.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/userHistory/UserMyEvents.dart';
import 'package:groovkin/View/bottomNavigation/event_feed_cache.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/eventController.dart';
import 'package:groovkin/config/groovkin_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _LocalAdapter adapter;
  late HttpClientAdapter previousTransport;

  setUpAll(() async {
    HttpOverrides.global = _LocalImages();
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-detail').path;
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
    selectUserIndexxx.value = 0;
  });

  tearDown(() {
    API.silenceToastsForTests = false;
    API().dio.httpClientAdapter = previousTransport;
    GroovkinEnvironment.resetForTests();
    selectUserIndexxx.value = 0;
    Get.reset();
  });

  tearDownAll(() {
    HttpOverrides.global = null;
  });

  testWidgets('event detail opens when the venue is null', (tester) async {
    final overflows = _captureOverflows();
    await _openDetail(tester);

    expect(find.text('Stage Upcoming Session'), findsOneWidget);
    expect(find.text('Tuesday, December 1, 2026'), findsOneWidget);
    expect(find.text('18:00 to 20:00'), findsOneWidget);
    expect(find.text('Local staging'), findsWidgets);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('The Burning Cactus'), findsNothing);
    expect(find.text('12 Stage Street'), findsNothing);
    expect(find.byType(ErrorWidget), findsNothing);

    final detail = Get.find<EventController>().eventDetail!.data!;
    expect(detail.status, 'accepted');
    expect(detail.venue, isNull);
    expect(detail.venueId, isNull);
    expect(detail.eventGoingOrInterested!.value, 1);
    expect(overflows, isEmpty);
    _expectNoNullCheck(tester);
    _expectLocalOnly(adapter);
  });

  testWidgets('event detail keeps a real venue name', (tester) async {
    final overflows = _captureOverflows();
    adapter.detailMode = _DetailMode.venue;
    await _openDetail(tester);

    expect(find.text('Stage Upcoming Session'), findsOneWidget);
    expect(find.text('The Burning Cactus'), findsOneWidget);
    expect(find.text('Local staging'), findsWidgets);
    expect(find.text('Tuesday, December 1, 2026'), findsOneWidget);
    expect(find.text('Follow'), findsWidgets);
    expect(find.text('Going'), findsNothing);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);

    final detail = Get.find<EventController>().eventDetail!.data!;
    expect(detail.venue!.venueName, 'The Burning Cactus');
    expect(detail.status, 'accepted');
    expect(detail.location, 'Local staging');
    expect(overflows, isEmpty);
    _expectNoNullCheck(tester);
  });

  testWidgets('a venue without an account shows its name and does not crash',
      (tester) async {
    adapter.detailMode = _DetailMode.venueWithoutUser;
    await _openDetail(tester);

    expect(find.text('The Burning Cactus'), findsOneWidget);
    expect(find.text('Stage Upcoming Session'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);
    _expectNoNullCheck(tester);
  });

  testWidgets('my events opens the listener event detail', (tester) async {
    final overflows = _captureOverflows();
    await _pumpMyEvents(tester);

    expect(find.text('Stage Upcoming Session'), findsOneWidget);
    final going = Get.find<HomeController>()
        .feedPage(EventFeedCache.upcomingFeed)!
        .data!
        .data!
        .single;
    expect(going.status, 'accepted');
    expect(going.venue, isNull);

    await tester.tap(find.text('Stage Upcoming Session'));
    await _settle(tester);

    expect(find.text('Event Preview'), findsOneWidget);
    expect(find.text('Event About'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Local staging'), findsWidgets);
    expect(find.text('The Burning Cactus'), findsNothing);
    expect(going.status, 'accepted');
    expect(
      Get.find<HomeController>()
          .feedPage(EventFeedCache.upcomingFeed)!
          .data!
          .data!
          .single
          .status,
      'accepted',
    );
    expect(find.byType(ErrorWidget), findsNothing);
    expect(overflows, isEmpty);
    _expectNoNullCheck(tester);
    _expectLocalOnly(adapter);
  });

  testWidgets('history and cancelled stay inside a small screen',
      (tester) async {
    final overflows = _captureOverflows();
    adapter.historyCount = 4;
    selectUserIndexxx.value = 1;
    await _pumpShell(
      tester,
      const UserBottomNavigationNav(),
      size: const Size(360, 640),
      top: 24,
      bottom: 48,
    );

    expect(find.text('My Events'), findsWidgets);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    await tester.tap(find.text('History'));
    await _settle(tester);

    await tester.tap(find.byIcon(Icons.keyboard_arrow_down).first);
    await _settle(tester);
    expect(find.text('Past Listener Session'), findsWidgets);

    final cancelledToggle = find.byIcon(Icons.keyboard_arrow_down);
    await tester.ensureVisible(cancelledToggle.first);
    await tester.tap(cancelledToggle.first);
    await _settle(tester);

    expect(find.text('Past Listener Session'), findsWidgets);
    expect(find.text('Cancelled Listener Session'), findsWidgets);
    expect(find.text('Past Listener Session 4'), findsOneWidget);
    expect(find.text('Cancelled Listener Session 4'), findsOneWidget);

    final scroll = _verticalScroll(tester);
    expect(scroll.position.maxScrollExtent, greaterThan(0));
    final before = scroll.position.pixels;
    await tester.drag(find.byType(HistoryTab), const Offset(0, -240));
    await _settle(tester);
    expect(scroll.position.pixels, greaterThan(before));

    await tester.ensureVisible(find.text('Cancelled Listener Session 4'));
    await _settle(tester);
    final navTop = tester.getTopLeft(find.text('Settings')).dy;
    expect(
      tester.getBottomLeft(find.text('Cancelled Listener Session 4')).dy,
      lessThanOrEqualTo(navTop + 1),
    );
    final headerTitle = find.descendant(
      of: find.byType(MyEventsScreen),
      matching: find.text('My Events'),
    );
    expect(tester.getTopLeft(headerTitle).dy, greaterThanOrEqualTo(24));
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.byType(ErrorWidget), findsNothing);
    expect(overflows, isEmpty);
    _expectNoNullCheck(tester);
  });

  test('upcoming pagination still appends and keeps a failed page', () async {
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
    expect(
      controller.feedPage(EventFeedCache.upcomingFeed)!.data!.data!.single.status,
      'accepted',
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

Future<void> _openDetail(WidgetTester tester) async {
  Get.put(EventController());
  await _pumpShell(
    tester,
    const SizedBox.shrink(),
    routes: true,
  );
  Get.toNamed(
    Routes.userEventDetailsScreen,
    arguments: {
      'notify': true,
      'notifyBackBtn': true,
      'appBarTitle': 'Event Preview',
      'statusText': '7',
      'analyticsSource': 'event_list',
    },
  );
  await _settle(tester);
}

Future<void> _pumpMyEvents(WidgetTester tester) async {
  Get.put(EventController());
  await _pumpShell(
    tester,
    const MyEventsScreen(),
    routes: true,
  );
}

Future<void> _pumpShell(
  WidgetTester tester,
  Widget home, {
  bool routes = false,
  Size size = const Size(411, 914),
  double top = 0,
  double bottom = 0,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = Size(size.width * 2, size.height * 2);
  tester.view.padding = FakeViewPadding(top: top * 2, bottom: bottom * 2);
  tester.view.viewPadding = FakeViewPadding(top: top * 2, bottom: bottom * 2);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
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
      getPages: routes
          ? [
              GetPage(
                name: Routes.userEventDetailsScreen,
                page: () => const UserEventDetailsScreen(),
              ),
            ]
          : null,
      home: home,
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

ScrollableState _verticalScroll(WidgetTester tester) {
  final states = tester.stateList<ScrollableState>(find.byType(Scrollable));
  return states.firstWhere(
    (state) =>
        state.position.axis == Axis.vertical &&
        state.position.maxScrollExtent > 0,
  );
}

void _expectNoNullCheck(WidgetTester tester) {
  final errors = <Object?>[];
  Object? error;
  while ((error = tester.takeException()) != null) {
    errors.add(error);
  }
  expect(
    errors.where((error) => '$error'.contains('Null check operator')),
    isEmpty,
  );
}

void _expectLocalOnly(_LocalAdapter adapter) {
  expect(adapter.uris, isNotEmpty);
  expect(adapter.uris.every((uri) => uri.host == '127.0.0.1'), isTrue);
}

class _LocalImages extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _ImageClient();
}

class _ImageClient implements HttpClient {
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _ImageRequest();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ImageRequest implements HttpClientRequest {
  @override
  HttpHeaders get headers => _ImageHeaders();

  @override
  Future<HttpClientResponse> close() async => _ImageResponse();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ImageHeaders implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ImageResponse extends Stream<List<int>> implements HttpClientResponse {
  final List<int> _bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  @override
  int get statusCode => HttpStatus.ok;

  @override
  int get contentLength => _bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  HttpHeaders get headers => _ImageHeaders();

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

enum _DetailMode { none, venue, venueWithoutUser }

class _LocalAdapter implements HttpClientAdapter {
  final uris = <Uri>[];
  bool includeNext = false;
  bool failUpcoming = false;
  int historyCount = 1;
  _DetailMode detailMode = _DetailMode.none;

  @override
  void close({bool force = false}) {}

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
        return _body({'status': false, 'message': 'unavailable', 'data': null}, 404);
      }
      if (options.uri.queryParameters['page'] == '2') {
        return _body(_page([
          _event(id: 7, title: 'Stage Upcoming Session'),
          _event(id: 8, title: 'Stage Upcoming Session 2'),
        ], next: null, page: 2));
      }
      return _body(_page(
        [_event(id: 7, title: 'Stage Upcoming Session')],
        next: includeNext
            ? 'http://127.0.0.1:8000/api/user-upcoming-events?page=2'
            : null,
      ));
    }
    if (path.endsWith('/past-events')) {
      return _body(_page([
        for (var i = 0; i < historyCount; i++)
          _event(
            id: 11 + i,
            title: i == 0
                ? 'Past Listener Session'
                : 'Past Listener Session ${i + 1}',
          ),
      ]));
    }
    if (path.endsWith('/cancelled-events')) {
      return _body(_page([
        for (var i = 0; i < historyCount; i++)
          _event(
            id: 21 + i,
            title: i == 0
                ? 'Cancelled Listener Session'
                : 'Cancelled Listener Session ${i + 1}',
          ),
      ]));
    }
    if (path.contains('/event-details/')) {
      return _body({
        'status': true,
        'message': 'Show Event Details successfully',
        'data': _detail(),
      });
    }
    return _body({'status': true, 'message': 'ok', 'data': <String, dynamic>{}});
  }

  Map<String, dynamic> _detail() {
    final event = _event(id: 7, title: 'Stage Upcoming Session');
    event['about'] = 'Local staging fixture. Not a real event.';
    event['end_date_time'] = '2026-12-01 20:00:00';
    event['latitude'] = '40.735657';
    event['longitude'] = '-74.172367';
    event['is_public'] = 1;
    event['event_going_or_interested'] = 1;
    event['is_event_complete'] = 0;
    event['events_going_count'] = 1;
    event['events_interested_count'] = 0;
    event['user'] = {
      'id': 3,
      'name': 'Stage Organizer',
      'profile': null,
      'profile_picture': null,
      'following': null,
    };
    if (detailMode == _DetailMode.venue) {
      event['venue_id'] = 9;
      event['venue'] = {
        'id': 9,
        'venue_name': 'The Burning Cactus',
        'location': '12 Stage Street',
        'street_address': '12 Stage Street',
        'user_id': 4,
        'user': {
          'id': 4,
          'name': 'Stage Venue',
          'profile_picture': null,
          'following': null,
          'profile': {'about': 'A real venue'},
        },
      };
    } else if (detailMode == _DetailMode.venueWithoutUser) {
      event['venue_id'] = 9;
      event['venue'] = {
        'id': 9,
        'venue_name': 'The Burning Cactus',
        'street_address': '12 Stage Street',
        'user_id': null,
        'user': null,
      };
    }
    return event;
  }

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
      'next_page_url': next,
      'per_page': 12,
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
