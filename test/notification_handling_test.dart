import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/firebase/notification_routing.dart';
import 'package:groovkin/firebase/notification_services.dart';

void main() {
  group('notification receiving', () {
    test('notification-only and data-only messages are null safe', () {
      final notificationOnly = RemoteMessage(
        messageId: 'notification-only',
        notification: const RemoteNotification(
          title: 'Visible title',
          body: 'Visible body',
        ),
      );
      final dataOnly = RemoteMessage(
        messageId: 'data-only',
        data: const <String, dynamic>{
          'type': 'event_created',
          'source_id': '42',
          'title': 'Data title',
          'body': 'Data body',
        },
      );

      expect(
        NotificationContent.fromRemoteMessage(notificationOnly).isVisible,
        isTrue,
      );
      expect(shouldShowBackgroundDataMessage(notificationOnly), isFalse);
      expect(NotificationContent.fromRemoteMessage(dataOnly).isVisible, isTrue);
      expect(shouldShowBackgroundDataMessage(dataOnly), isTrue);
    });

    test('mixed background messages rely on the OS to avoid duplicates', () {
      final mixed = RemoteMessage(
        messageId: 'mixed',
        data: const <String, dynamic>{
          'type': 'event_created',
          'source_id': '42',
          'title': 'Duplicate title',
        },
        notification: const RemoteNotification(title: 'OS title'),
      );

      expect(shouldShowBackgroundDataMessage(mixed), isFalse);
    });

    test('unsupported silent data is safe background no-op', () {
      final silent = RemoteMessage(
        data: const <String, dynamic>{'type': 'refresh_notifications'},
      );

      expect(shouldShowBackgroundDataMessage(silent), isFalse);
    });

    test('local notification payload contains the actual remote data', () {
      final message = RemoteMessage(
        messageId: 'payload-id',
        sentTime: DateTime.utc(2026, 11, 19),
        data: const <String, dynamic>{
          'type': 'event_created',
          'source_id': '81',
        },
      );

      final decoded = jsonDecode(
        NotificationService.serializeRemoteMessagePayload(message),
      ) as Map<String, dynamic>;

      expect(decoded['message_id'], 'payload-id');
      expect(decoded['data']['type'], 'event_created');
      expect(decoded['data']['source_id'], '81');
    });
  });

  group('notification taps', () {
    late List<NotificationNavigationDecision> navigation;
    late NotificationSession? session;
    late DateTime now;
    late NotificationTapCoordinator coordinator;

    setUp(() {
      navigation = <NotificationNavigationDecision>[];
      session = const NotificationSession(userId: '10', role: 'User');
      now = DateTime.utc(2026, 11, 19, 12);
      coordinator = NotificationTapCoordinator(
        sessionReader: () => session,
        navigate: navigation.add,
        clock: () => now,
      );
    });

    test('waits for auth/navigation readiness then uses the correct payload',
        () {
      final accepted = coordinator.submit(<String, dynamic>{
        'message_id': 'event-tap',
        'sent_time_ms': now.millisecondsSinceEpoch,
        'data': <String, dynamic>{
          'type': 'event_created',
          'source_id': '73',
        },
      });

      expect(accepted, isTrue);
      expect(navigation, isEmpty);
      coordinator.markReady();

      expect(navigation, hasLength(1));
      expect(navigation.single.route, Routes.upcomingScreen);
      expect(navigation.single.arguments['eventId'], 73);
    });

    test('duplicate, stale, invalid, and missing payloads do not navigate', () {
      coordinator.markReady();
      final payload = <String, dynamic>{
        'message_id': 'duplicate-id',
        'data': <String, dynamic>{
          'type': 'event_created',
          'source_id': '5',
        },
      };

      expect(coordinator.submit(payload), isTrue);
      expect(coordinator.submit(payload), isFalse);
      expect(
        coordinator.submit(<String, dynamic>{
          'message_id': 'stale-id',
          'sent_time_ms':
              now.subtract(const Duration(days: 8)).millisecondsSinceEpoch,
          'data': <String, dynamic>{
            'type': 'event_created',
            'source_id': '6',
          },
        }),
        isFalse,
      );
      expect(coordinator.submit(<String, dynamic>{'data': 'bad'}), isFalse);
      expect(coordinator.submit(<String, dynamic>{}), isFalse);
      expect(navigation, hasLength(1));
    });

    test('role authorization blocks an organizer-only route for listeners', () {
      coordinator.markReady();

      expect(
        coordinator.submit(<String, dynamic>{
          'message_id': 'connect-id',
          'data': <String, dynamic>{'type': 'stripe_connect_status'},
        }),
        isFalse,
      );
      expect(navigation, isEmpty);

      session = const NotificationSession(
        userId: '11',
        role: 'eventOrganizer',
      );
      expect(
        coordinator.submit(<String, dynamic>{
          'message_id': 'connect-id-organizer',
          'data': <String, dynamic>{'type': 'stripe_connect_status'},
        }),
        isTrue,
      );
      expect(navigation.single.route, Routes.connectOnboardingScreen);
    });

    test('an unauthenticated or expired session cannot navigate', () {
      session = null;
      coordinator.markReady();

      expect(
        coordinator.submit(<String, dynamic>{
          'message_id': 'expired-session',
          'data': <String, dynamic>{
            'type': 'event_created',
            'source_id': '8',
          },
        }),
        isFalse,
      );
      expect(navigation, isEmpty);
    });

    test('map-safe event reschedule payload resolves without dynamic access',
        () {
      coordinator.markReady();

      expect(
        coordinator.submit(<String, dynamic>{
          'message_id': 'reschedule-id',
          'data': <String, dynamic>{
            'type': 'event_reschedule',
            'source_id': '92',
          },
        }),
        isTrue,
      );
      expect(navigation.single.route, Routes.upcomingScreen);
      expect(navigation.single.arguments['eventId'], 92);
    });
  });
}
