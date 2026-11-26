import 'package:app_settings/app_settings.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:get/get.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/View/bottomNavigation/event_feed_cache.dart';
import 'package:groovkin/discovery/discovery_config.dart';
import 'package:groovkin/discovery/discovery_contract.dart';
import 'package:groovkin/discovery/discovery_repository.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/RecommendedForUserModel.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/eventsNearByMeUserModel.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/topRatedEventUserModel.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/userHistory/userPastEventHistory.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/userOngoingEventsModel.dart';
import 'package:groovkin/View/GroovkinUser/survey/surveyModel.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventHistoryModel.dart';
import 'package:dio/dio.dart' as form;
import 'package:groovkin/model/analytic_list_model.dart';
import 'package:groovkin/model/analytic_model.dart';
import 'package:groovkin/utils/search_radius.dart';
import 'package:intl/intl.dart';
import 'package:map_location_picker/map_location_picker.dart';
import '../../model/my_groovkin_model.dart' as groovkin_model;

class HomeController extends GetxController {
  @override
  void onInit() {
    super.onInit();
    final stored = API().sp.read('searchRadiusMiles');
    final storedAllowed = API().sp.read('allowedSearchRadii');
    if (storedAllowed is List) {
      allowedSearchRadii = parseAllowedSearchRadii(storedAllowed);
    }
    recommendedRadius =
        sanitizeSearchRadius(stored, allowed: allowedSearchRadii);
    currentSliderValue = recommendedRadius.toDouble();
  }

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> home functionality
  RxBool showFilter = false.obs;
  RxInt selectedFilter = 0.obs;
  RxInt? showIndexValue = 0.obs;
  RxString? eventStatus = "Completed".obs;
  RxInt selectedFilters = 0.obs;

  ///history have selection of cancel & complete
  historyStatus() async {
    switch (selectedFilter.value) {
      case 3:
        eventStatus!.value = "Completed";
        break;
      case 4:
        eventStatus!.value = "Cancelled";
        break;
    }
    update();
  }

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> git completed events
  RxBool completedEventLoader = true.obs;
  EventHistoryModel? eventHistory;
  completedEvent() async {
    completedEventLoader(false);
    var response = await API().getApi(url: "history-events", queryParameters: {
      "filter": (showIndexValue!.value == 2 && (selectedFilter.value == 0))
          ? "recent"
          : (showIndexValue!.value == 2 && (selectedFilter.value == 1))
              ? "past_week"
              : "older_than_1_month",
    });
    if (response.statusCode == 200) {
      eventHistory = EventHistoryModel.fromJson(response.data);
      completedEventLoader(true);
      update();
    }
  }

  ///>>>>>>>>>>>>>>>>>>>> todo user Home functionality
  ///>>>>>>>>>>>>>>>>>>>> get recommended api for you
  final EventFeedCache eventFeeds = EventFeedCache();

  /// Home "Recommended for you" only. Other feeds live in [eventFeeds].
  RecommendedEventsModel? get recommendedEventData => eventFeeds.recommendations;

  set recommendedEventData(RecommendedEventsModel? value) {
    if (value == null) {
      eventFeeds.clear(EventFeedCache.recommendationFeed);
      eventFeedUrl = null;
      return;
    }
    eventFeeds.replace(EventFeedCache.recommendationFeed, value);
    eventFeedUrl = EventFeedCache.recommendationFeed;
  }

  /// URL that produced the recommendation cache. Other feeds do not change it.
  String? eventFeedUrl;

  RecommendedEventsModel? feedPage(String url) => eventFeeds.page(url);

  /// Drops every listener feed. Safe to call on logout, role switch, account
  /// deletion, and an expired session. In-flight loads started before this
  /// call cannot write afterwards.
  int _listenerListGeneration = 0;

  bool _listenerListStillCurrent(int generation) =>
      generation == _listenerListGeneration;

  void clearCachedEventFeeds() {
    eventFeeds.clearAll();
    eventFeedUrl = null;
    newsFeedWait = false;
    _listenerListGeneration++;
    userOngoing = null;
    eventNearByMe = null;
    topRatingData = null;
    userPastHistory = null;
    cancelEventData = null;
    userOngoingLoader(true);
    getEventNearByMeLoader(true);
    getTopRatedEventLoader(true);
    getUserHistoryLoader(true);
    cancelEventUserHistoryLoader(true);
    update();
  }

  /// True after [url] has been stored. A failed reload does not publish
  /// another feed's cards under this URL.
  bool recommendedCardsBelongTo(String? requestedUrl) =>
      requestedUrl != null && eventFeeds.page(requestedUrl) != null;
  RxBool getRecommendedLoader = true.obs;
  bool newsFeedWait = false;
  int _recommendationRequestGeneration = 0;
  int recommendedRadius = 25;
  List<int> allowedSearchRadii = List<int>.from(kDefaultSearchRadiiMiles);
  String nearbySectionLabel = kNearbyThisWeekLabel;
  RxBool savingSurvey = false.obs;

  bool usingDiscoveryV2 = false;
  bool radiusPendingSave = false;
  int? recommendationNextPage;
  String? recommendationLocationStatus;
  String? recommendationErrorMessage;
  String? recommendationErrorCode;
  bool recommendationRateLimited = false;
  String discoveryLocationAccess = 'unknown';
  bool _discoveryLocationChecked = false;
  bool _radiusErrorRetried = false;
  final DiscoveryRepository discoveryRepository = DiscoveryRepository.shared;

  bool get hasMoreRecommendations {
    if (DiscoveryConfig.compileTime.enabled) {
      return recommendationNextPage != null;
    }
    final page = recommendedEventData?.data;
    return (page?.currentPage ?? 0) < (page?.lastPage ?? 0);
  }

  String? get discoveryRecommendationNotice {
    if (!DiscoveryConfig.compileTime.enabled) return null;
    if (recommendationErrorMessage != null) return recommendationErrorMessage;
    if (getRecommendedLoader.value == false) return null;
    final events = recommendedEventData?.data?.data ?? const [];
    if (events.isNotEmpty || recommendedEventData == null) return null;
    return recommendationEmptyMessage(
      locationStatus: recommendationLocationStatus,
      locationDenied: discoveryLocationAccess == 'denied' ||
          discoveryLocationAccess == 'denied_forever' ||
          discoveryLocationAccess == 'service_disabled',
    );
  }

  bool get discoveryRecommendationCanRetry =>
      recommendationErrorMessage != null || recommendationRateLimited;

  bool get discoveryRecommendationNeedsLocation =>
      recommendationLocationStatus == 'unavailable' ||
      discoveryLocationAccess == 'denied' ||
      discoveryLocationAccess == 'denied_forever' ||
      discoveryLocationAccess == 'service_disabled';

  getRecommended(
      {fullUrl,
      String url = EventFeedCache.recommendationFeed,
      String? filter,
      int page = 1,
      bool refresh = false}) async {
    final feedSession = eventFeeds.session;
    final isRecommendation = url == EventFeedCache.recommendationFeed &&
        (fullUrl == null ||
            fullUrl.toString().contains(EventFeedCache.recommendationFeed));
    final generation = isRecommendation
        ? (refresh || page == 1
            ? ++_recommendationRequestGeneration
            : _recommendationRequestGeneration)
        : 0;
    getRecommendedLoader(false);
    if (isRecommendation && DiscoveryConfig.compileTime.enabled) {
      await _loadDiscoveryRecommendations(
        page: page,
        refresh: refresh || page == 1,
        generation: generation,
        feedSession: feedSession,
      );
      return;
    }
    final query = <String, dynamic>{};
    if (filter != null) query['filter'] = filter;
    if (isRecommendation) {
      query['page'] = page;
      query['radius'] = recommendedRadius;
      final point = locationLatLng;
      if (point != null &&
          !(point.latitude == 0 && point.longitude == 0) &&
          point.latitude >= -90 &&
          point.latitude <= 90 &&
          point.longitude >= -180 &&
          point.longitude <= 180) {
        query['latitude'] = point.latitude;
        query['longitude'] = point.longitude;
      }
    }
    var response = await API().getApi(
        url: url,
        fullUrl: fullUrl,
        isLoader: false,
        queryParameters: query.isEmpty ? null : query);
    if (feedSession != eventFeeds.session ||
        (isRecommendation && generation != _recommendationRequestGeneration)) {
      return;
    }
    if (response.statusCode == 200) {
      final incoming = RecommendedEventsModel.fromJson(response.data);
      final replacePage = EventFeedCache.replacesPage(
        fullUrl: fullUrl,
        page: page,
      );
      final stored = eventFeeds.commitPage(
        url: url,
        statusCode: response.statusCode,
        incoming: incoming,
        replace: replacePage,
        session: feedSession,
      );
      if (stored && url == EventFeedCache.recommendationFeed) {
        eventFeedUrl = url;
      }
      if (!replacePage) newsFeedWait = false;
    }
    getRecommendedLoader(true);
    newsFeedWait = false;
    update();
  }

  Future<void> loadNextRecommended() async {
    if (newsFeedWait || !hasMoreRecommendations) return;
    newsFeedWait = true;
    final nextPage = DiscoveryConfig.compileTime.enabled
        ? recommendationNextPage
        : (recommendedEventData?.data?.currentPage ?? 0) + 1;
    if (nextPage == null) {
      newsFeedWait = false;
      return;
    }
    await getRecommended(page: nextPage);
  }

  Future<void> _loadDiscoveryRecommendations({
    required int page,
    required bool refresh,
    required int generation,
    required int feedSession,
  }) async {
    if (refresh) {
      discoveryRepository.serverDisabled = false;
      _radiusErrorRetried = false;
    }
    if (page <= 1) {
      await ensureDiscoveryLocation();
    }
    final point = locationLatLng;
    final outcome = await discoveryRepository.recommended(
      page: page,
      radius: recommendedRadius,
      latitude: point?.latitude,
      longitude: point?.longitude,
      allowedRadii: allowedSearchRadii,
    );
    if (feedSession != eventFeeds.session ||
        generation != _recommendationRequestGeneration) {
      newsFeedWait = false;
      return;
    }
    if (outcome.problem?.code == 'invalid_radius' && !_radiusErrorRetried) {
      _radiusErrorRetried = true;
      recommendedRadius = sanitizeSearchRadius(
        recommendedRadius,
        allowed: allowedSearchRadii,
      );
      currentSliderValue = recommendedRadius.toDouble();
      recommendationErrorMessage = outcome.problem!.message;
      await _loadDiscoveryRecommendations(
        page: 1,
        refresh: false,
        generation: generation,
        feedSession: feedSession,
      );
      return;
    }
    if (feedSession != eventFeeds.session) {
      newsFeedWait = false;
      return;
    }
    _applyDiscoveryRecommendation(
      outcome,
      replace: EventFeedCache.discoveryReplaces(
        page: page,
        usedLegacy: outcome.usedLegacy,
      ),
    );
    getRecommendedLoader(true);
    newsFeedWait = false;
    update();
  }

  void _applyDiscoveryRecommendation(
    DiscoveryOutcome outcome, {
    required bool replace,
  }) {
    final problem = outcome.problem;
    recommendationRateLimited = problem?.isRateLimited == true;
    if (problem != null) {
      recommendationErrorCode = problem.code;
      recommendationErrorMessage =
          problem.isUnauthorized ? null : problem.message;
      recommendationNextPage = null;
      usingDiscoveryV2 = false;
      if (replace) {
        recommendedEventData = emptyRecommendedModel(
          message: recommendationErrorMessage,
        );
        eventFeedUrl = 'recommended-for-you-events';
      }
      return;
    }
    final page = outcome.page!;
    recommendationErrorCode = null;
    recommendationErrorMessage = null;
    recommendationRateLimited = false;
    recommendationLocationStatus = page.locationStatus;
    usingDiscoveryV2 = page.isV2;
    if (page.location.allowedRadiiMiles.isNotEmpty) {
      allowedSearchRadii = page.location.allowedRadiiMiles;
      API().sp.write('allowedSearchRadii', allowedSearchRadii);
    }
    final cursor = DiscoveryListCursor.fromPage(page);
    recommendationNextPage = cursor.nextPage;
    final incoming = recommendedModelFromPage(page);
    if (replace || recommendedEventData?.data?.data == null) {
      recommendedEventData = incoming;
      eventFeedUrl = 'recommended-for-you-events';
      return;
    }
    eventFeedUrl = 'recommended-for-you-events';
    recommendedEventData!.data!
      ..data = mergeDiscoveryEvents(recommendedEventData!.data!.data!, page.events)
      ..currentPage = cursor.currentPage
      ..lastPage = cursor.lastPage
      ..perPage = cursor.perPage
      ..total = cursor.total
      ..nextPageUrl = cursor.nextPage;
  }

  Future<void> ensureDiscoveryLocation({bool requestPermission = false}) async {
    if (_discoveryLocationChecked && !requestPermission) return;
    try {
      final enabled = await geo.Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        discoveryLocationAccess = 'service_disabled';
        return;
      }
      var permission = await geo.Geolocator.checkPermission();
      if (permission == geo.LocationPermission.denied && requestPermission) {
        permission = await geo.Geolocator.requestPermission();
      }
      if (permission == geo.LocationPermission.denied ||
          permission == geo.LocationPermission.deniedForever) {
        discoveryLocationAccess =
            permission == geo.LocationPermission.deniedForever
                ? 'denied_forever'
                : 'denied';
        return;
      }
      final position = await geo.Geolocator.getCurrentPosition(
        locationSettings: const geo.LocationSettings(
          accuracy: geo.LocationAccuracy.medium,
        ),
      ).timeout(const Duration(seconds: 12));
      final point = DiscoveryCoordinate.tryCreate(
        position.latitude,
        position.longitude,
      );
      if (point == null) {
        discoveryLocationAccess = 'unavailable';
        return;
      }
      locationLatLng = LatLng(point.latitude, point.longitude);
      discoveryLocationAccess = 'granted';
    } catch (_) {
      discoveryLocationAccess = 'unavailable';
    } finally {
      _discoveryLocationChecked = true;
    }
  }

  Future<void> requestDiscoveryLocation() async {
    _discoveryLocationChecked = false;
    await ensureDiscoveryLocation(requestPermission: true);
    if (discoveryLocationAccess == 'denied_forever' ||
        discoveryLocationAccess == 'service_disabled') {
      await AppSettings.openAppSettings(type: AppSettingsType.location);
    }
    await invalidateRecommendations();
  }

  Future<void> onDiscoveryRecommendationAction() async {
    if (discoveryRecommendationCanRetry) {
      recommendationRateLimited = false;
      recommendationErrorMessage = null;
      await invalidateRecommendations();
      return;
    }
    await requestDiscoveryLocation();
  }

  Future<void> invalidateRecommendations({bool refetch = true}) async {
    _recommendationRequestGeneration++;
    recommendedEventData = null;
    eventFeedUrl = null;
    if (refetch) await getRecommended(refresh: true);
  }

  Future<void> syncSearchRadius(
    int value, {
    List<int>? allowed,
    bool persist = true,
  }) async {
    if (allowed != null && allowed.isNotEmpty) {
      allowedSearchRadii = allowed;
    }
    final sanitized = sanitizeSearchRadius(value, allowed: allowedSearchRadii);
    final changed = sanitized != recommendedRadius;
    recommendedRadius = sanitized;
    currentSliderValue = sanitized.toDouble();
    if (changed && persist) {
      var saved = false;
      if (Get.isRegistered<AuthController>()) {
        saved = await Get.find<AuthController>().persistSearchRadius(sanitized);
      }
      radiusPendingSave = RadiusPersistDecision.apply(
        previousConfirmed: sanitized,
        requested: sanitized,
        saveSucceeded: saved,
      ).pending;
      if (saved) {
        API().sp.write('searchRadiusMiles', sanitized);
      }
      await invalidateRecommendations();
      await getEventNearByMe();
    } else {
      if (!persist) {
        API().sp.write('searchRadiusMiles', sanitized);
        radiusPendingSave = false;
      }
      update();
    }
  }

  Future<void> setRecommendationRadius(int value) async {
    await syncSearchRadius(value);
  }

  Future<void> setRecommendationLocation(LatLng? value) async {
    final unchanged = locationLatLng?.latitude == value?.latitude &&
        locationLatLng?.longitude == value?.longitude;
    if (unchanged) return;
    locationLatLng = value;
    await invalidateRecommendations();
  }

  /// >>>>>>>>>>>>>>>>>>>>> get event near by me
  DateTime? firstDate, secondDate;
  LatLng? locationLatLng;
  TextEditingController locationController = TextEditingController();
  double currentSliderValue = 20;

  String changeApiDateFormat(DateTime dateTime) {
    return DateFormat("yyyy-MM-dd").format(dateTime);
  }

  NearByEventsModel? eventNearByMe;
  RxBool getEventNearByMeLoader = true.obs;
  RxBool nearbyVal = false.obs;
  bool isFiltered = false;
  Future<void> getEventNearByMe() async {
    final generation = _listenerListGeneration;
    getEventNearByMeLoader(false);

    Map<String, dynamic> query = {};

    if (firstDate != null) {
      query["from_date"] = changeApiDateFormat(firstDate!);
    }

    if (secondDate != null) {
      query["to_date"] = changeApiDateFormat(secondDate!);
    }

    if (locationLatLng != null) {
      query["latitude"] = locationLatLng!.latitude;
      query["longitude"] = locationLatLng!.longitude;
    }

    if (currentSliderValue > 0) {
      query["miles"] = currentSliderValue.round();
    } else {
      query["miles"] = recommendedRadius;
    }

    try {
      final response = await API().getApi(
        url: "near-by-events",
        queryParameters: query,
      );
      if (_listenerListStillCurrent(generation) &&
          response?.statusCode == 200) {
        eventNearByMe = NearByEventsModel.fromJson(response.data);
      }
    } catch (_) {
      // Keep the last valid nearby list when the response cannot be read.
    }
    if (!_listenerListStillCurrent(generation)) return;
    getEventNearByMeLoader(true);
    update();
  }

  ///>>>>>>>>>>>>>>>>>>> get top rated events
  TopRatedEventModel? topRatingData;
  RxBool getTopRatedEventLoader = true.obs;
  getTopRatedEvent() async {
    final generation = _listenerListGeneration;
    getTopRatedEventLoader(false);
    try {
      final response = await API().getApi(url: "top-rated-events");
      if (_listenerListStillCurrent(generation) &&
          response?.statusCode == 200) {
        topRatingData = TopRatedEventModel.fromJson(response.data);
      }
    } catch (_) {
      // Keep the last valid top-rated list when the response cannot be read.
    }
    if (!_listenerListStillCurrent(generation)) return;
    getTopRatedEventLoader(true);
    update();
  }

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> todo get user history functionality
  RxBool recommendedVal = false.obs;
  RxBool cancelledVal = false.obs;
  RxBool getUserHistoryLoader = true.obs;
  UserPastEventHistoryModel? userPastHistory;
  userPastEventHistory({fullUrl, String? filter}) async {
    final generation = _listenerListGeneration;
    getUserHistoryLoader(false);
    try {
      final response = await API().getApi(
          url: "past-events",
          fullUrl: fullUrl,
          queryParameters: filter != null ? {"filter": filter} : null);
      if (_listenerListStillCurrent(generation) &&
          response?.statusCode == 200 &&
          fullUrl == null) {
        userPastHistory = UserPastEventHistoryModel.fromJson(response.data);
      }
    } catch (_) {
      // Keep the history already loaded when this request fails.
    }
    if (!_listenerListStillCurrent(generation)) return;
    getUserHistoryLoader(true);
    update();
  }

  RecommendedEventsModel? cancelEventData;

  /// cancelled events in user history
  RxBool cancelEventUserHistoryLoader = true.obs;
  cancelEventUserHistory({String? filter}) async {
    final generation = _listenerListGeneration;
    cancelEventUserHistoryLoader(false);
    try {
      final response = await API().getApi(
          url: "cancelled-events",
          queryParameters: filter != null ? {"filter": filter} : null);
      if (_listenerListStillCurrent(generation) &&
          response?.statusCode == 200) {
        cancelEventData = RecommendedEventsModel.fromJson(response.data);
      }
    } catch (_) {
      // Keep the cancelled events already loaded when this request fails.
    }
    if (!_listenerListStillCurrent(generation)) return;
    cancelEventUserHistoryLoader(true);
    update();
  }

  ///get all ongoing event user side
  UserOngoingEventModel? userOngoing;
  RxBool userOngoingLoader = true.obs;
  getOngoingEventUser() async {
    final generation = _listenerListGeneration;
    userOngoingLoader(false);
    try {
      final response =
          await API().getApi(url: "user-interested-on-going-list");
      if (_listenerListStillCurrent(generation) &&
          response?.statusCode == 200) {
        userOngoing = UserOngoingEventModel.fromJson(response.data);
      }
    } catch (_) {
      // Keep the last valid happening-now list when the response cannot be read.
    }
    if (!_listenerListStillCurrent(generation)) return;
    userOngoingLoader(true);
    update();
  }

  /// get my all event

  getMyAllEvent({fullUrl, title}) async {
    final feedSession = eventFeeds.session;
    getRecommendedLoader(false);
    // recommendedEventData = null;
    print(title);
    var response = title == "drafts"
        ? await API().getApi(url: "save-draft-list", fullUrl: fullUrl)
        : await API().getApi(url: "my-events", fullUrl: fullUrl);
    if (feedSession != eventFeeds.session) return;
    if (response.statusCode == 200) {
      final feed = EventFeedCache.organizerListFeed(title);
      final incoming = RecommendedEventsModel.fromJson(response.data);
      eventFeeds.commitPage(
        url: feed,
        statusCode: response.statusCode,
        incoming: incoming,
        replace: EventFeedCache.replacesPage(fullUrl: fullUrl, page: 1),
        session: feedSession,
      );
      getRecommendedLoader(true);
      update();
    }
  }

  // Legacy raw-card APIs were removed from mobile. Use PaymentController and
  // /api/payment-methods SetupIntent endpoints for reusable card management.

  // Todo Get Transaction History

  RxBool isGetTransactionHistory = false.obs;
  bool notificationWait = false;

  Future<void> getTransactionHistory({fullUrl, url}) async {
    isGetTransactionHistory.value = true;
    final reponse = await API().getApi(fullUrl: fullUrl, url: url);
    if (reponse.statusCode == 200) {
      if (fullUrl == null) {
      } else {}
    }
    isGetTransactionHistory.value = true;
    update();
  }

  groovkin_model.MyGroovkinModel? myGroovkinModel;

  Future<void> getMyGroovkinData() async {
    final response = await API().getApi(url: "my-groovkin");
    if (response.statusCode == 200) {
      myGroovkinModel = groovkin_model.MyGroovkinModel.fromJson(response.data);
    }
    update();
  }

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> todo user Home functionality

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> Analytics

  AnalyticsModel? analyticsModel;
  RxInt? pointIndex = 0.obs;

  Future<void> getAllAnalyticsData() async {
    final response = await API().getApi(url: "show-analytics-chart");
    if (response.statusCode == 200) {
      analyticsModel = AnalyticsModel.fromJson(response.data);
    }
    update();
  }

  AnalyticsListModel? analyticsListModel;

  Future<void> getAllAnalyticsListData() async {
    final response = await API().getApi(url: "show-analytics-list");
    if (response.statusCode == 200) {
      analyticsListModel = AnalyticsListModel.fromJson(response.data);
    }
    update();
  }

// life Style Fetch
  RxBool getSurveyLifeStyleLoader = true.obs;
  SurveyModel? surveyLifyStyleData;
  List<String> surveyLifemusicGenreId = [];
  List<CategoryItem> surveyLifeCategoryItem = [];
  Future<void> fetchLifeSyle() async {
    surveyLifeCategoryItem.clear();
    getSurveyLifeStyleLoader(false);
    try {
      final response =
          await API().getApi(url: "show-category-with-items?type=life_style");
      if (response.statusCode == 200) {
        surveyLifyStyleData = SurveyModel.fromJson(response.data);

        for (var category in surveyLifyStyleData!.data!) {
          final filteredItems = category.categoryItems
                  ?.where((item) => item.selectedItem!.value == true)
                  .toList() ??
              [];
          surveyLifeCategoryItem.addAll(filteredItems);
          // add only ids
          surveyLifemusicGenreId.addAll(
            filteredItems.map((item) {
              category.showItems!.value = true;
              item.selectedItem!.value = true;
              return item.id.toString();
            }),
          );
        }
      }

      getSurveyLifeStyleLoader(true);
    } catch (e) {
      getSurveyLifeStyleLoader(true);
      rethrow;
    }
    update();
  }

  Future<void> surveyLifeStyleAddFtn(
      {CategoryItem? items, value, SurveyObject? surveyObj}) async {
    items!.selectedItem!.value = value;
    if (items.selectedItem!.value == true) {
      surveyLifeCategoryItem.add(items);
    } else {
      surveyLifeCategoryItem.removeWhere((data) => data.id == items.id);
    }
    update();
  }

// Music Genre Fetch
  RxBool getSurveyMusicGenreLoader = true.obs;
  SurveyModel? surveyMusicGenreData;
  List<CategoryItem> surveyMusicGenreItem = [];
  List<String> surveyMusicGenreItemId = [];

  Future<void> fetchMusicGenre() async {
    getSurveyMusicGenreLoader(false);
    surveyMusicGenreItem.clear();
    try {
      final response = await API().getApi(
        url: "show-category-with-items?type=music_genre",
      );
      if (response.statusCode == 200) {
        surveyMusicGenreData = SurveyModel.fromJson(response.data);
        for (var data in surveyMusicGenreData!.data!) {
          final filteredItem = data.categoryItems
                  ?.where((data) => data.selectedItem!.value == true)
                  .toList() ??
              [];
          surveyMusicGenreItem.addAll(filteredItem);
          surveyMusicGenreItemId.addAll(filteredItem.map((item) {
            data.showItems!.value = true;
            item.selectedItem!.value = true;
            return item.id.toString();
          }));
        }
      }

      getSurveyMusicGenreLoader(true);
    } catch (e) {
      getSurveyMusicGenreLoader(true);
      rethrow;
    }
    update();
  }

  Future<void> surveyMusicGenreAddFtn(
      {CategoryItem? items, value, SurveyObject? surveyObj}) async {
    items!.selectedItem!.value = value;
    if (value == true) {
      surveyMusicGenreItem.add(items);
    } else {
      surveyMusicGenreItem.removeWhere((data) => data.id == items.id);
    }
    update();
  }

  Future<void> updateSurvey(
      {bool isFromLifeStyle = false, bool isFromMusicGenre = false}) async {
    if (savingSurvey.value) return;
    savingSurvey(true);
    update();
    try {
      form.FormData formData = form.FormData();

      // if (isFromMusicGenre == true) {
      //   int? indexVal = -1;
      //   for (var i = 0; i <= surveyMusicGenreItem.length; i++) {
      //     if (i != surveyMusicGenreItem.length) {
      //       formData.fields.add(MapEntry("categories[$i][category_id]",
      //           surveyMusicGenreItem[i].categoryId.toString()));
      //     }
      //   }

      //   for (var element in surveyMusicGenreData!.data!) {
      //     for (var i = 0; i < element.categoryItems!.length; i++) {
      //       if (surveyMusicGenreItem.contains(element.categoryItems![i])) {
      //         indexVal = indexVal! + 1;
      //       }
      //       if (i != element.categoryItems!.length) {
      //         if (element.categoryItems![i].selectedItem!.value == true) {
      //           formData.fields.add(MapEntry(
      //               'categories[$indexVal][item_ids][]',
      //               element.categoryItems![i].id.toString()));
      //         }
      //       }
      //     }
      //   }
      // }

      if (isFromLifeStyle == true) {
        int indexVal2 = -1;
        int? id = -1;
        for (var i = 0; i < surveyLifeCategoryItem.length; i++) {
          if (i != surveyLifeCategoryItem.length) {
            if (id != surveyLifeCategoryItem[i].categoryId) {
              indexVal2 += 1;
              formData.fields.add(MapEntry(
                  "categories[$indexVal2][category_id]",
                  surveyLifeCategoryItem[i].categoryId.toString()));
            }
          }

          if (surveyLifeCategoryItem[i].selectedItem!.value == true) {
            id = surveyLifeCategoryItem[i].categoryId;
            formData.fields.add(MapEntry("categories[$indexVal2][item_ids][]",
                surveyLifeCategoryItem[i].id.toString()));
          }
        }
      }

      if (isFromMusicGenre == true) {
        int categoryIndex = -1;
        int? id = -1;
        for (var i = 0; i < surveyMusicGenreItem.length; i++) {
          if (i != surveyMusicGenreItem.length) {
            if (id != surveyMusicGenreItem[i].categoryId) {
              categoryIndex += 1;
              formData.fields.add(MapEntry(
                  "categories[$categoryIndex][category_id]",
                  surveyMusicGenreItem[i].categoryId.toString()));
            }
          }

          if (surveyMusicGenreItem[i].selectedItem!.value == true) {
            id = surveyMusicGenreItem[i].categoryId;
            formData.fields.add(MapEntry(
                "categories[$categoryIndex][item_ids][]",
                surveyMusicGenreItem[i].id.toString()));
          }
        }
      }

      print(formData);

      final response = await API().postApi(formData, "update-quick-survey");
      if (response.statusCode == 200) {
        if (isFromMusicGenre == true) {
          await fetchMusicGenre();
        }
        if (isFromLifeStyle == true) {
          await fetchLifeSyle();
        }
        await invalidateRecommendations();
        await getEventNearByMe();
        await getTopRatedEvent();
        update();
        Get.back();
      }
    } catch (e) {
      print(e);
    } finally {
      savingSurvey(false);
      update();
    }

    // if (isFromMusicGenre == true) {
    //   int categoryIndex = -1;

    //   for (var element in surveyMusicGenreData!.data!) {
    //     // get only the selected items for this category
    //     final selectedItems = element.categoryItems!
    //         .where((item) => item.selectedItem?.value == true)
    //         .toList();

    //     if (selectedItems.isNotEmpty) {
    //       categoryIndex++;

    //       // Add category_id
    //       formData.fields.add(MapEntry(
    //         "categories[$categoryIndex][category_id]",
    //         element.id.toString(),
    //       ));

    //       // Add selected items under this category
    //       for (var item in selectedItems) {
    //         formData.fields.add(MapEntry(
    //           "categories[$categoryIndex][item_ids][]",
    //           item.id.toString(),
    //         ));
    //       }
    //     }
    //   }
    // }

    //   for (var element in surveyLifyStyleData!.data!) {
    //     for (var i = 0; i < element.categoryItems!.length; i++) {
    //       if (surveyLifeCategoryItem.contains(element.categoryItems![i])) {
    //         indexVal2 = indexVal2! + 1;
    //       }
    //       if (i != element.categoryItems!.length) {
    //         if (element.categoryItems![i].selectedItem!.value == true) {
    //           formData.fields.add(MapEntry(
    //               'categories[$indexVal2][item_ids][]',
    //               element.categoryItems![i].id.toString()));
    //         }
    //       }
    //     }
    //   }

    // if (isFromLifeStyle == true) {
    //   int categoryIndex = -1;

    //   for (var element in surveyLifyStyleData!.data!) {
    //     // only include if this category has selected items
    //     final selectedItems = element.categoryItems!
    //         .where((item) => item.selectedItem?.value == true)
    //         .toList();

    //     if (selectedItems.isNotEmpty) {
    //       categoryIndex++;

    //       // Add category_id
    //       formData.fields.add(MapEntry(
    //         "categories[$categoryIndex][category_id]",
    //         element.id.toString(),
    //       ));

    //       // Add selected items for this category
    //       for (var item in selectedItems) {
    //         formData.fields.add(MapEntry(
    //           "categories[$categoryIndex][item_ids][]",
    //           item.id.toString(),
    //         ));
    //       }
    //     }
    //   }
    // }
  }
}

/// Session reset for logout, role switch, account deletion, and HTTP 401.
/// Does nothing when the home controller was never created.
void clearRegisteredHomeFeeds() {
  if (!Get.isRegistered<HomeController>()) return;
  Get.find<HomeController>().clearCachedEventFeeds();
}

class HomeBinding implements Bindings {
  @override
  void dependencies() {
    Get.lazyPut<HomeController>(() => HomeController());
  }
}
