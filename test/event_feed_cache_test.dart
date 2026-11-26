import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/RecommendedForUserModel.dart';
import 'package:groovkin/View/bottomNavigation/event_feed_cache.dart';
import 'package:groovkin/discovery/discovery_config.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/organizerHomeModel/alleventsModel.dart'
    as events;

void main() {
  test('switching feeds keeps the recommendation list for home', () {
    final cache = EventFeedCache();
    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([1, 2]),
      replace: true,
    );
    cache.commitPage(
      url: 'user-interested-on-going-list',
      statusCode: 200,
      incoming: _page([30]),
      replace: true,
    );
    cache.commitPage(
      url: 'near-by-events',
      statusCode: 200,
      incoming: _page([40]),
      replace: true,
    );

    expect(_ids(cache.recommendations), [1, 2]);
    expect(_ids(cache.page('user-interested-on-going-list')), [30]);
    expect(_ids(cache.page('near-by-events')), [40]);
    expect(cache.page(EventFeedCache.recommendationFeed), isNotNull);
  });

  test('a failed reload does not replace the feed that is already showing', () {
    final cache = EventFeedCache();
    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([1, 2]),
      replace: true,
    );

    final stored = cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 500,
      incoming: _page([99]),
      replace: true,
    );
    final other = cache.commitPage(
      url: 'near-by-events',
      statusCode: 0,
      incoming: _page([40]),
      replace: true,
    );

    expect(stored, isFalse);
    expect(other, isFalse);
    expect(_ids(cache.recommendations), [1, 2]);
    expect(cache.page('near-by-events'), isNull);
  });

  test('pagination appends to the requested feed only', () {
    final cache = EventFeedCache();
    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([1], next: 'rec-2'),
      replace: true,
    );
    cache.commitPage(
      url: EventFeedCache.upcomingFeed,
      statusCode: 200,
      incoming: _page([10], next: 'up-2'),
      replace: true,
    );
    cache.commitPage(
      url: EventFeedCache.upcomingFeed,
      statusCode: 200,
      incoming: _page([11], page: 2),
      replace: false,
    );

    expect(_ids(cache.recommendations), [1]);
    expect(_ids(cache.page(EventFeedCache.upcomingFeed)), [10, 11]);
    expect(cache.page(EventFeedCache.upcomingFeed)?.data?.currentPage, 2);
  });

  test('a second page does not duplicate ids already stored', () {
    final cache = EventFeedCache();
    cache.commitPage(
      url: 'top-rated-events',
      statusCode: 200,
      incoming: _page([7, 8]),
      replace: true,
    );
    cache.commitPage(
      url: 'top-rated-events',
      statusCode: 200,
      incoming: _page([8, 9], page: 2),
      replace: false,
    );
    expect(_ids(cache.page('top-rated-events')), [7, 8, 9]);
  });

  test('default recommendation pagination keeps page 1 and appends page 2', () {
    final cache = EventFeedCache();
    expect(DiscoveryConfig.compileTime.enabled, isFalse);
    expect(EventFeedCache.replacesPage(fullUrl: null, page: 1), isTrue);
    expect(EventFeedCache.replacesPage(fullUrl: null, page: 2), isFalse);

    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([1, 2]),
      replace: EventFeedCache.replacesPage(fullUrl: null, page: 1),
    );
    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([3, 4], page: 2),
      replace: EventFeedCache.replacesPage(fullUrl: null, page: 2),
    );
    expect(_ids(cache.recommendations), [1, 2, 3, 4]);

    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([4, 5], page: 3),
      replace: EventFeedCache.replacesPage(fullUrl: null, page: 3),
    );
    expect(_ids(cache.recommendations), [1, 2, 3, 4, 5]);

    final failed = cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 503,
      incoming: _page([9], page: 4),
      replace: EventFeedCache.replacesPage(fullUrl: null, page: 4),
    );
    expect(failed, isFalse);
    expect(_ids(cache.recommendations), [1, 2, 3, 4, 5]);
  });

  test('discovery v2 appends later pages and a legacy fallback replaces', () {
    expect(
      EventFeedCache.discoveryReplaces(page: 1, usedLegacy: false),
      isTrue,
    );
    expect(
      EventFeedCache.discoveryReplaces(page: 2, usedLegacy: false),
      isFalse,
    );
    expect(
      EventFeedCache.discoveryReplaces(page: 2, usedLegacy: true),
      isTrue,
    );

    final cache = EventFeedCache();
    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([1, 2]),
      replace: EventFeedCache.discoveryReplaces(page: 1, usedLegacy: false),
    );
    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([3, 4], page: 2),
      replace: EventFeedCache.discoveryReplaces(page: 2, usedLegacy: false),
    );
    expect(_ids(cache.recommendations), [1, 2, 3, 4]);

    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([8], page: 2),
      replace: EventFeedCache.discoveryReplaces(page: 2, usedLegacy: true),
    );
    expect(_ids(cache.recommendations), [8]);
  });

  test('a session change clears every feed and blocks the old response', () {
    final cache = EventFeedCache();
    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([1, 2]),
      replace: true,
    );
    cache.commitPage(
      url: EventFeedCache.upcomingFeed,
      statusCode: 200,
      incoming: _page([10]),
      replace: true,
    );
    cache.commitPage(
      url: EventFeedCache.organizerListFeed('drafts'),
      statusCode: 200,
      incoming: _page([50]),
      replace: true,
    );
    final started = cache.session;
    cache.clearAll();

    expect(cache.recommendations, isNull);
    expect(cache.page(EventFeedCache.upcomingFeed), isNull);
    expect(cache.page('save-draft-list'), isNull);
    expect(cache.page('my-events'), isNull);

    final stale = cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([1, 2]),
      replace: true,
      session: started,
    );
    expect(stale, isFalse);
    expect(cache.recommendations, isNull);

    final failed = cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 500,
      incoming: _page([99]),
      replace: true,
      session: cache.session,
    );
    expect(failed, isFalse);
    expect(cache.recommendations, isNull);

    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([20, 21]),
      replace: true,
      session: cache.session,
    );
    expect(_ids(cache.recommendations), [20, 21]);
    expect(cache.page(EventFeedCache.upcomingFeed), isNull);
  });

  test('organizer drafts and my events stay off the recommendation feed', () {
    final cache = EventFeedCache();
    cache.commitPage(
      url: EventFeedCache.recommendationFeed,
      statusCode: 200,
      incoming: _page([1]),
      replace: true,
    );
    cache.commitPage(
      url: EventFeedCache.organizerListFeed('drafts'),
      statusCode: 200,
      incoming: _page([50]),
      replace: true,
    );
    cache.commitPage(
      url: EventFeedCache.organizerListFeed('events'),
      statusCode: 200,
      incoming: _page([60]),
      replace: true,
    );

    expect(_ids(cache.recommendations), [1]);
    expect(_ids(cache.page('save-draft-list')), [50]);
    expect(_ids(cache.page('my-events')), [60]);
  });
}

RecommendedEventsModel _page(
  List<int> ids, {
  int page = 1,
  int last = 2,
  String? next,
}) {
  return RecommendedEventsModel(
    status: true,
    data: Data(
      currentPage: page,
      lastPage: last,
      nextPageUrl: next,
      total: ids.length,
      data: [
        for (final id in ids)
          events.EventData(id: id, eventTitle: 'Event $id'),
      ],
    ),
  );
}

List<int?> _ids(RecommendedEventsModel? model) => [
      for (final event in model?.data?.data ?? const <events.EventData>[])
        event.id,
    ];
