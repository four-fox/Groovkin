import 'package:groovkin/View/GroovkinUser/UserBottomView/RecommendedForUserModel.dart';

/// One page of events per feed URL. Home recommendations stay in
/// [recommendationFeed] when View All loads another list.
class EventFeedCache {
  static const recommendationFeed = 'recommended-for-you-events';
  static const upcomingFeed = 'user-upcoming-events';

  static String organizerListFeed(Object? title) =>
      title == 'drafts' ? 'save-draft-list' : 'my-events';

  final Map<String, RecommendedEventsModel> _pages = {};
  int _session = 0;

  /// Bumped by [clearAll]. In-flight responses pass the session they started
  /// with and are dropped when it no longer matches.
  int get session => _session;

  /// Page 1 of a feed replaces that feed. Later pages append.
  /// A next-page URL is an append even when the caller leaves [page] at 1.
  static bool replacesPage({Object? fullUrl, required int page}) =>
      fullUrl == null && page <= 1;

  /// Discovery V2 merges later pages. A legacy fallback still replaces.
  static bool discoveryReplaces({
    required int page,
    required bool usedLegacy,
  }) =>
      page <= 1 || usedLegacy;

  RecommendedEventsModel? page(String? url) {
    if (url == null || url.isEmpty) return null;
    return _pages[url];
  }

  RecommendedEventsModel? get recommendations => page(recommendationFeed);

  void replace(String url, RecommendedEventsModel model) {
    _pages[url] = model;
  }

  void clear(String url) {
    _pages.remove(url);
  }

  /// Drops every feed and invalidates responses that were already in flight.
  void clearAll() {
    _session++;
    _pages.clear();
  }

  /// Adds unseen rows from [incoming] onto the page already stored for [url].
  /// Returns false when that feed has no page to extend.
  bool append(String url, RecommendedEventsModel incoming) {
    final current = _pages[url];
    final existing = current?.data?.data;
    final incomingPage = incoming.data;
    final incomingRows = incomingPage?.data;
    if (current?.data == null ||
        existing == null ||
        incomingPage == null ||
        incomingRows == null) {
      return false;
    }
    final ids = existing.map((event) => event.id).toSet();
    existing.addAll(incomingRows.where((event) => !ids.contains(event.id)));
    current!.data!
      ..currentPage = incomingPage.currentPage
      ..lastPage = incomingPage.lastPage
      ..nextPageUrl = incomingPage.nextPageUrl
      ..total = incomingPage.total;
    return true;
  }

  /// Stores a successful payload for [url] only. A non-200 response leaves
  /// every feed, including recommendations, unchanged.
  bool commitPage({
    required String url,
    required int? statusCode,
    RecommendedEventsModel? incoming,
    required bool replace,
    int? session,
  }) {
    if (session != null && session != _session) return false;
    if (statusCode != 200 || incoming == null) return false;
    if (replace || !append(url, incoming)) {
      this.replace(url, incoming);
    }
    return true;
  }
}
