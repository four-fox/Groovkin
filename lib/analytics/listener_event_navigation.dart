import 'package:get/get.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/analytics/listener_tracking.dart';
import 'package:groovkin/analytics/listener_tracking_api.dart';

/// Records a recommendation or search open, then opens event details.
/// The detail view is recorded by the detail screen after the event loads.
/// This call does not wait for the analytics request.
void openListenerEventDetails({
  required int? eventId,
  required ListenerSurface surface,
  int? organizerUserId,
  int? saveDraft,
  String? status,
  bool isCancel = false,
  ListenerAnalyticsTracker? tracker,
}) {
  assert(listenerAnalyticsBindingInstalled);
  (tracker ?? listenerAnalytics()).noteOpen(
    surface: surface,
    eventId: eventId,
    organizerUserId: organizerUserId,
    saveDraft: saveDraft,
    status: status,
  );
  Get.toNamed(
    Routes.userEventDetailsScreen,
    arguments: {
      'notify': true,
      'notifyBackBtn': true,
      'appBarTitle': 'Event Preview',
      'statusText': eventId?.toString() ?? '',
      'analyticsSource': listenerSurfaceArgument(surface),
      if (isCancel) 'isCancel': true,
    },
  );
}
