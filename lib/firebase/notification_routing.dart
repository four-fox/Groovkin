import 'dart:convert';

import 'package:groovkin/Routes/app_pages.dart';

class NotificationSession {
  const NotificationSession({
    required this.userId,
    required this.role,
  });

  final String userId;
  final String role;
}

enum NotificationNavigationKind { route, paymentDeepLink, singleMessage }

class NotificationNavigationDecision {
  const NotificationNavigationDecision.route(
    this.route, {
    this.arguments = const <String, Object?>{},
    this.allowedRoles = const <String>{},
  })  : kind = NotificationNavigationKind.route,
        deepLink = null;

  const NotificationNavigationDecision.paymentDeepLink(
    this.deepLink, {
    this.allowedRoles = const <String>{},
  })  : kind = NotificationNavigationKind.paymentDeepLink,
        route = null,
        arguments = const <String, Object?>{};

  const NotificationNavigationDecision.singleMessage(
    this.arguments,
  )   : kind = NotificationNavigationKind.singleMessage,
        route = null,
        deepLink = null,
        allowedRoles = const <String>{};

  final NotificationNavigationKind kind;
  final String? route;
  final String? deepLink;
  final Map<String, Object?> arguments;
  final Set<String> allowedRoles;

  bool isAuthorized(NotificationSession session) =>
      allowedRoles.isEmpty || allowedRoles.contains(session.role);
}

class NotificationPayload {
  const NotificationPayload({
    required this.data,
    required this.identity,
    this.sentAt,
  });

  final Map<String, dynamic> data;
  final String identity;
  final DateTime? sentAt;

  static NotificationPayload? decode(Object? raw) {
    Object? decoded = raw;
    if (raw is String) {
      if (raw.trim().isEmpty) return null;
      try {
        decoded = jsonDecode(raw);
      } catch (_) {
        return null;
      }
    }
    if (decoded is! Map) return null;
    final outer = decoded.map((key, value) => MapEntry(key.toString(), value));
    final rawData = outer['data'];
    final data = rawData is Map && outer.containsKey('message_id')
        ? rawData.map((key, value) => MapEntry(key.toString(), value))
        : Map<String, dynamic>.from(outer);

    if (data['type'] == 'send_message' && data['data'] is String) {
      try {
        final nested = jsonDecode(data['data'] as String);
        if (nested is Map) {
          final nestedMap = nested.map(
            (key, value) => MapEntry(key.toString(), value),
          );
          data
            ..remove('data')
            ..addAll(nestedMap)
            ..putIfAbsent('type', () => 'send_message');
        }
      } catch (_) {
        return null;
      }
    }

    final messageId = _nonEmpty(outer['message_id']) ??
        _nonEmpty(data['message_id']) ??
        _nonEmpty(data['notification_id']);
    final type = _nonEmpty(data['type']);
    final deepLink = _nonEmpty(data['deep_link']) ?? _nonEmpty(data['link']);
    final hasAction = type != null ||
        deepLink != null ||
        data['payment_id'] != null ||
        data['cancellation_id'] != null;
    if (!hasAction) return null;

    final sentAt = _dateFrom(
      outer['sent_time_ms'] ?? data['sent_time_ms'] ?? data['sent_at'],
    );
    final identity = messageId ??
        '${type ?? 'action'}:${data['source_id'] ?? data['event_id'] ?? deepLink ?? jsonEncode(data)}';
    return NotificationPayload(
      data: data,
      identity: identity,
      sentAt: sentAt,
    );
  }

  bool isStale(
    DateTime now, {
    Duration maximumAge = const Duration(days: 7),
  }) {
    final timestamp = sentAt;
    if (timestamp == null) return false;
    return timestamp.isBefore(now.subtract(maximumAge)) ||
        timestamp.isAfter(now.add(const Duration(days: 1)));
  }

  static String? _nonEmpty(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty || text == 'null' ? null : text;
  }

  static DateTime? _dateFrom(Object? value) {
    if (value == null) return null;
    final number = int.tryParse(value.toString());
    if (number != null) {
      final milliseconds = number < 100000000000 ? number * 1000 : number;
      return DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
    }
    return DateTime.tryParse(value.toString())?.toUtc();
  }
}

NotificationNavigationDecision? resolveNotificationNavigation(
  NotificationPayload payload,
) {
  final data = payload.data;
  final type = data['type']?.toString();
  final deepLink = data['deep_link']?.toString() ?? data['link']?.toString();
  if (deepLink != null && deepLink.trim().isNotEmpty) {
    final uri = Uri.tryParse(deepLink);
    if (uri == null || uri.scheme != 'groovkin') return null;
    const supportedHosts = <String>{
      'stripe-redirect',
      'stripe-connect',
      'wallet',
      'payments',
      'events',
      'cancellations',
    };
    if (!supportedHosts.contains(uri.host)) return null;
    final organizerOnly = uri.host == 'stripe-redirect' ||
        uri.host == 'stripe-connect' ||
        (uri.host == 'events' &&
            uri.pathSegments.any(
              (segment) => const <String>{'payment', 'completion', 'counter'}
                  .contains(segment),
            ));
    return NotificationNavigationDecision.paymentDeepLink(
      deepLink,
      allowedRoles: organizerOnly
          ? const <String>{'eventOrganizer', 'eventManager'}
          : const <String>{},
    );
  }

  if (type == 'connect_onboarding_incomplete' ||
      type == 'stripe_connect_status') {
    return const NotificationNavigationDecision.route(
      Routes.connectOnboardingScreen,
      arguments: <String, Object?>{'refreshAfterReturn': true},
      allowedRoles: <String>{'eventOrganizer'},
    );
  }

  final paymentId = _positiveInt(data['payment_id']);
  if (paymentId != null) {
    return NotificationNavigationDecision.route(
      Routes.paymentStatusScreen,
      arguments: <String, Object?>{'paymentId': paymentId},
    );
  }
  final cancellationId = _positiveInt(data['cancellation_id']);
  if (cancellationId != null) {
    return NotificationNavigationDecision.route(
      Routes.cancellationWorkflowScreen,
      arguments: <String, Object?>{'cancellationId': cancellationId},
    );
  }

  const completionTypes = <String>{
    'completion_requested',
    'counter_created',
    'counter_revised',
    'counter_accepted',
    'counter_rejected',
  };
  if (completionTypes.contains(type)) {
    final eventId = _positiveInt(data['event_id'] ?? data['source_id']);
    if (eventId == null) return null;
    return NotificationNavigationDecision.route(
      Routes.completionWorkflowScreen,
      arguments: <String, Object?>{'eventId': eventId},
      allowedRoles: const <String>{'eventOrganizer', 'eventManager'},
    );
  }

  const paymentTypes = <String>{
    'down_payment_succeeded',
    'down_payment_failed',
    'down_payment_requires_action',
    'final_payment_requires_action',
    'final_payment_failed',
    'final_payment_succeeded',
    'eo_transfer',
    'refund',
    'dispute',
    'payout',
    'manual_review',
    'payment_journey_updated',
  };
  if (paymentTypes.contains(type)) {
    final transactionId = data['transaction_id']?.toString().trim();
    if (transactionId != null && transactionId.isNotEmpty) {
      return NotificationNavigationDecision.route(
        Routes.walletTransactionDetailScreen,
        arguments: <String, Object?>{'transactionId': transactionId},
      );
    }
    final eventId = _positiveInt(data['event_id'] ?? data['source_id']);
    if (eventId != null) {
      return NotificationNavigationDecision.route(
        Routes.pendingEventDetails,
        arguments: <String, Object?>{
          'eventId': eventId,
          'notInterestedBtn': 0,
          'title': 'Event Details',
          'type': 'payment',
        },
        allowedRoles: const <String>{'eventOrganizer', 'eventManager'},
      );
    }
    return const NotificationNavigationDecision.route(Routes.walletHomeScreen);
  }

  if (type == 'send_message') {
    final userId = _positiveInt(data['sender_id']);
    final eventId = _positiveInt(data['source_id']);
    if (userId == null || eventId == null) return null;
    return NotificationNavigationDecision.route(
      Routes.counterScreen,
      arguments: <String, Object?>{
        'userId': userId,
        'eventId': eventId,
        'acceptVal': true,
      },
      allowedRoles: const <String>{'eventOrganizer', 'eventManager'},
    );
  }

  if (type == 'single_message') {
    final raw = data['data'];
    Object? nested = raw;
    if (raw is String) {
      try {
        nested = jsonDecode(raw);
      } catch (_) {
        return null;
      }
    }
    if (nested is! Map || nested['user'] is! Map) return null;
    return NotificationNavigationDecision.singleMessage(
      <String, Object?>{
        'user': Map<String, dynamic>.from(nested['user'] as Map),
      },
    );
  }

  if (type == 'event_following') {
    final id = _positiveInt(data['source_id']);
    if (id == null) return null;
    return NotificationNavigationDecision.route(
      Routes.viewProfileScreen,
      arguments: <String, Object?>{'id': id, 'fromNotification': true},
      allowedRoles: const <String>{'User'},
    );
  }

  const pendingEventTypes = <String>{
    'event_countered',
    'counter_offer_created',
    'counter_accepted',
    'counter_rejected',
    'counter_price_agreed',
    'completion_counter_created',
    'completion_counter_accepted',
    'completion_counter_rejected',
    'event_resubmitted',
  };
  if (pendingEventTypes.contains(type)) {
    final eventId = _positiveInt(data['event_id'] ?? data['source_id']);
    if (eventId == null) return null;
    return NotificationNavigationDecision.route(
      Routes.pendingEventDetails,
      arguments: <String, Object?>{
        'eventId': eventId,
        'notInterestedBtn': 1,
        'title': type == 'event_resubmitted' ? 'About Event' : 'Event Details',
        'type': 'event',
      },
      allowedRoles: const <String>{'eventOrganizer', 'eventManager'},
    );
  }

  const eventTypes = <String>{
    'event_created',
    'event_complete',
    'event_accept',
    'event_rate',
    'event_price_update',
    'event_cancelled',
    'event_declined',
    'event_acknowledged',
    'event_reschedule',
  };
  if (eventTypes.contains(type)) {
    final eventId = _positiveInt(data['source_id'] ?? data['event_id']);
    if (eventId == null) return null;
    final title = switch (type) {
      'event_created' => 'Event Created',
      'event_rate' => 'Event Rate',
      'event_price_update' => 'Event Price Update',
      'event_reschedule' => 'Reschedule Event',
      _ => 'About Event',
    };
    return NotificationNavigationDecision.route(
      Routes.upcomingScreen,
      arguments: <String, Object?>{
        'eventId': eventId,
        'reportedEventView': 1,
        'notInterestedBtn': 1,
        'appBarTitle': title,
        'isComingFromNotification': true,
      },
    );
  }
  return null;
}

class NotificationTapCoordinator {
  NotificationTapCoordinator({
    required NotificationSession? Function() sessionReader,
    required void Function(NotificationNavigationDecision) navigate,
    DateTime Function()? clock,
  })  : _sessionReader = sessionReader,
        _navigate = navigate,
        _clock = clock ?? DateTime.now;

  final NotificationSession? Function() _sessionReader;
  final void Function(NotificationNavigationDecision) _navigate;
  final DateTime Function() _clock;
  final List<NotificationPayload> _pending = <NotificationPayload>[];
  final Map<String, DateTime> _seen = <String, DateTime>{};
  bool _ready = false;

  bool submit(Object? raw) {
    final payload = NotificationPayload.decode(raw);
    if (payload == null || payload.isStale(_clock())) return false;
    _expireSeen();
    if (_seen.containsKey(payload.identity)) return false;
    _seen[payload.identity] = _clock();
    if (!_ready) {
      _pending.add(payload);
      return true;
    }
    return _dispatch(payload);
  }

  void markReady() {
    _ready = true;
    final pending = List<NotificationPayload>.from(_pending);
    _pending.clear();
    for (final payload in pending) {
      _dispatch(payload);
    }
  }

  void markNotReady({bool clearPending = false}) {
    _ready = false;
    if (clearPending) _pending.clear();
  }

  bool _dispatch(NotificationPayload payload) {
    final session = _sessionReader();
    if (session == null) return false;
    final decision = resolveNotificationNavigation(payload);
    if (decision == null || !decision.isAuthorized(session)) return false;
    _navigate(decision);
    return true;
  }

  void _expireSeen() {
    final cutoff = _clock().subtract(const Duration(days: 7));
    _seen.removeWhere((_, seenAt) => seenAt.isBefore(cutoff));
  }
}

int? _positiveInt(Object? value) {
  final parsed = int.tryParse(value?.toString() ?? '');
  return parsed != null && parsed > 0 ? parsed : null;
}
