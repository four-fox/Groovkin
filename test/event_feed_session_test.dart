import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/RecommendedForUserModel.dart'
    as feed;
import 'package:groovkin/View/bottomNavigation/event_feed_cache.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/organizerHomeModel/alleventsModel.dart'
    as events;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') {
        return Directory.systemTemp.createTempSync('groovkin-feeds').path;
      }
      return null;
    });
    await GetStorage.init();
  });

  tearDown(Get.reset);

  test('session reset does not create a home controller', () {
    expect(Get.isRegistered<HomeController>(), isFalse);
    clearRegisteredHomeFeeds();
    expect(Get.isRegistered<HomeController>(), isFalse);
  });

  test('logout, role switch, and session expiry clear every cached feed', () {
    final home = Get.put(HomeController());
    _store(home, EventFeedCache.recommendationFeed, [1, 2]);
    _store(home, EventFeedCache.upcomingFeed, [10]);
    _store(home, 'near-by-events', [40]);
    _store(home, EventFeedCache.organizerListFeed('drafts'), [50]);
    _store(home, EventFeedCache.organizerListFeed('events'), [60]);
    home.eventFeedUrl = EventFeedCache.recommendationFeed;
    final started = home.eventFeeds.session;

    home.clearCachedEventFeeds();

    expect(home.eventFeeds.recommendations, isNull);
    expect(home.feedPage(EventFeedCache.upcomingFeed), isNull);
    expect(home.feedPage('near-by-events'), isNull);
    expect(home.feedPage('save-draft-list'), isNull);
    expect(home.feedPage('my-events'), isNull);
    expect(home.eventFeedUrl, isNull);
    expect(
      home.eventFeeds.commitPage(
        url: EventFeedCache.recommendationFeed,
        statusCode: 200,
        incoming: _page([1, 2]),
        replace: true,
        session: started,
      ),
      isFalse,
    );
    expect(home.recommendedEventData, isNull);

    final failed = home.eventFeeds.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 401,
      incoming: _page([7]),
      replace: true,
      session: home.eventFeeds.session,
    );
    expect(failed, isFalse);
    expect(home.recommendedEventData, isNull);

    home.eventFeeds.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([20]),
      replace: true,
      session: home.eventFeeds.session,
    );
    expect(
      [
        for (final event in home.recommendedEventData!.data!.data!) event.id,
      ],
      [20],
    );
    expect(home.feedPage(EventFeedCache.upcomingFeed), isNull);
  });
}

void _store(HomeController home, String url, List<int> ids) {
  home.eventFeeds.commitPage(
    url: url,
    statusCode: 200,
    incoming: _page(ids),
    replace: true,
    session: home.eventFeeds.session,
  );
}

feed.RecommendedEventsModel _page(List<int> ids) {
  return feed.RecommendedEventsModel(
    status: true,
    data: feed.Data(
      currentPage: 1,
      lastPage: 1,
      data: [
        for (final id in ids) events.EventData(id: id, eventTitle: 'Event $id'),
      ],
    ),
  );
}
