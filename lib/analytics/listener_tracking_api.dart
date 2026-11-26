import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/analytics/listener_tracking.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';

class ApiListenerTrackingTransport implements ListenerTrackingTransport {
  @override
  Future<ListenerTrackingResult> post(List<ListenerTrackingFact> events) async {
    try {
      final response = await API().jsonPostApi(
        ListenerTrackingPaths.events,
        body: {
          'events': [for (final event in events) event.toJson()],
        },
        showProgress: false,
        suppressErrorToast: true,
      );
      return interpretListenerTrackingHttp(
        statusCode: response.statusCode,
        body: response.data,
        retryAfterHeader: response.headers.value('retry-after'),
      );
    } catch (_) {
      return const ListenerTrackingResult(0);
    }
  }
}

final bool listenerAnalyticsBindingInstalled = _bindListenerAnalytics();

bool _bindListenerAnalytics() {
  ListenerAnalyticsBinding.resolve = listenerAnalytics;
  return true;
}

ListenerAnalyticsTracker? _sharedTracker;

/// Live tracker. It sends only after a real listener action, and only with
/// the signed-in token already used by the rest of the app.
ListenerAnalyticsTracker listenerAnalytics() {
  final existing = _sharedTracker;
  if (existing != null) return existing;
  final tracker = ListenerAnalyticsTracker(
    transport: ApiListenerTrackingTransport(),
    readUserId: () => _storedUserId(API().sp.read('userId')),
    isSignedIn: () {
      final token = API().sp.read('token');
      return token != null && token.toString().isNotEmpty;
    },
  );
  _sharedTracker = tracker;
  AnalyticsSessionBindings.register(tracker.clear);
  return tracker;
}

int? _storedUserId(dynamic value) {
  if (value is int) return value;
  return int.tryParse('${value ?? ''}');
}
