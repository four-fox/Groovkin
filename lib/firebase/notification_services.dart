import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/View/GroovkinManager/managerController.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/eventController.dart';
import 'package:groovkin/chatView/chatRoomModel.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/firebase/fcm_token_manager.dart';
import 'package:groovkin/firebase/notification_routing.dart';
import 'package:groovkin/firebase_options.dart';
import 'package:groovkin/payment/payment_deep_links.dart';
import 'package:groovkin/payment/stripe_connect_controller.dart';

const String kGroovkinNotificationChannelId = 'high_importance_channel';
const String kGroovkinNotificationChannelName = 'Groovkin notifications';
const String kNotificationPermissionRequestedKey =
    'notificationPermissionRequested';

const AndroidNotificationChannel _groovkinChannel = AndroidNotificationChannel(
  kGroovkinNotificationChannelId,
  kGroovkinNotificationChannelName,
  description: 'Important account, event, message, and payment updates.',
  importance: Importance.high,
  showBadge: true,
  playSound: true,
);

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  await NotificationService.processBackgroundMessage(message);
}

class NotificationContent {
  const NotificationContent({
    required this.title,
    required this.body,
    required this.hasRemoteNotification,
  });

  final String? title;
  final String? body;
  final bool hasRemoteNotification;

  bool get isVisible =>
      (title != null && title!.trim().isNotEmpty) ||
      (body != null && body!.trim().isNotEmpty);

  static NotificationContent fromRemoteMessage(RemoteMessage message) {
    final notification = message.notification;
    return NotificationContent(
      title: notification?.title ??
          message.data['title']?.toString() ??
          message.data['notification_title']?.toString(),
      body: notification?.body ??
          message.data['body']?.toString() ??
          message.data['notification_body']?.toString(),
      hasRemoteNotification: notification != null,
    );
  }
}

bool shouldShowBackgroundDataMessage(RemoteMessage message) {
  if (message.notification != null) return false;
  if (message.data['type']?.toString().trim().isEmpty ?? true) return false;
  return NotificationContent.fromRemoteMessage(message).isVisible;
}

class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  factory NotificationService() => instance;

  FirebaseMessaging? _firebaseMessaging;
  FirebaseMessaging get firebaseMessaging =>
      _firebaseMessaging ??= FirebaseMessaging.instance;

  final FlutterLocalNotificationsPlugin localNotificationsPlugin =
      FlutterLocalNotificationsPlugin();
  Future<void>? _initialization;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  final Map<String, DateTime> _visibleMessages = <String, DateTime>{};

  late final NotificationTapCoordinator _tapCoordinator =
      NotificationTapCoordinator(
    sessionReader: _readNotificationSession,
    navigate: _navigate,
  );

  Future<void> initialize() {
    return _initialization ??= _initializeOnce();
  }

  Future<void> _initializeOnce() async {
    await _initializeLocalNotifications();
    await firebaseMessaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    await requestNotificationPermission();

    _foregroundSubscription ??=
        FirebaseMessaging.onMessage.listen(_handleForegroundMessage);
    _openedSubscription ??=
        FirebaseMessaging.onMessageOpenedApp.listen(_handleRemoteTap);

    final localLaunch =
        await localNotificationsPlugin.getNotificationAppLaunchDetails();
    final localPayload = localLaunch?.notificationResponse?.payload;
    if (localLaunch?.didNotificationLaunchApp == true && localPayload != null) {
      _tapCoordinator.submit(localPayload);
    }

    final initialRemote = await firebaseMessaging.getInitialMessage();
    if (initialRemote != null) _handleRemoteTap(initialRemote);

    await FcmTokenManager.instance.start();
  }

  Future<AuthorizationStatus> requestNotificationPermission() async {
    final current = await firebaseMessaging.getNotificationSettings();
    if (current.authorizationStatus != AuthorizationStatus.notDetermined) {
      return current.authorizationStatus;
    }

    final storage = GetStorage();
    if (storage.read(kNotificationPermissionRequestedKey) == true) {
      return current.authorizationStatus;
    }
    try {
      final settings = await firebaseMessaging.requestPermission(
        sound: true,
        alert: true,
        badge: true,
        provisional: false,
      );
      await storage.write(kNotificationPermissionRequestedKey, true);
      return settings.authorizationStatus;
    } catch (_) {
      return current.authorizationStatus;
    }
  }

  Future<String?> getDeviceToken() async {
    if (!GroovkinEnvironment.current.allowsFirebase) return null;
    final settings = await firebaseMessaging.getNotificationSettings();
    final allowed =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
    if (!allowed) return null;
    return firebaseMessaging.getToken();
  }

  Future<void> _initializeLocalNotifications() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await localNotificationsPlugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null) _tapCoordinator.submit(payload);
      },
    );
    if (Platform.isAndroid) {
      await localNotificationsPlugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_groovkinChannel);
    }
  }

  Future<void> _handleForegroundMessage(RemoteMessage message) async {
    final content = NotificationContent.fromRemoteMessage(message);
    if (!content.isVisible || _wasAlreadyVisible(message)) return;

    // Apple displays notification payloads through the foreground
    // presentation options above. A local copy would be a duplicate.
    if ((Platform.isIOS || Platform.isMacOS) && content.hasRemoteNotification) {
      return;
    }
    await _showLocalNotification(message, content);
  }

  bool _wasAlreadyVisible(RemoteMessage message) {
    final now = DateTime.now().toUtc();
    _visibleMessages.removeWhere(
      (_, shownAt) => shownAt.isBefore(now.subtract(const Duration(days: 1))),
    );
    final identity = message.messageId ??
        message.data['notification_id']?.toString() ??
        '${message.data['type']}:${message.data['source_id']}:${message.sentTime?.millisecondsSinceEpoch}';
    if (_visibleMessages.containsKey(identity)) return true;
    _visibleMessages[identity] = now;
    return false;
  }

  Future<void> _showLocalNotification(
    RemoteMessage message,
    NotificationContent content,
  ) {
    final payload = serializeRemoteMessagePayload(message);
    final identity = message.messageId ??
        message.data['notification_id']?.toString() ??
        payload;
    return localNotificationsPlugin.show(
      id: identity.hashCode & 0x7fffffff,
      title: content.title ?? 'Groovkin',
      body: content.body ?? 'Tap to open',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          kGroovkinNotificationChannelId,
          kGroovkinNotificationChannelName,
          channelDescription:
              'Important account, event, message, and payment updates.',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: payload,
    );
  }

  static String serializeRemoteMessagePayload(RemoteMessage message) {
    return jsonEncode(<String, Object?>{
      'message_id': message.messageId,
      'sent_time_ms': message.sentTime?.millisecondsSinceEpoch,
      'data': Map<String, dynamic>.from(message.data),
      'notification': message.notification == null
          ? null
          : <String, Object?>{
              'title': message.notification?.title,
              'body': message.notification?.body,
            },
    });
  }

  static Future<void> processBackgroundMessage(RemoteMessage message) async {
    if (!shouldShowBackgroundDataMessage(message)) return;
    final plugin = FlutterLocalNotificationsPlugin();
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await plugin.initialize(settings: settings);
    if (Platform.isAndroid) {
      await plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(_groovkinChannel);
    }
    final content = NotificationContent.fromRemoteMessage(message);
    final payload = serializeRemoteMessagePayload(message);
    final identity = message.messageId ??
        message.data['notification_id']?.toString() ??
        payload;
    await plugin.show(
      id: identity.hashCode & 0x7fffffff,
      title: content.title ?? 'Groovkin',
      body: content.body ?? 'Tap to open',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          kGroovkinNotificationChannelId,
          kGroovkinNotificationChannelName,
          channelDescription:
              'Important account, event, message, and payment updates.',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: payload,
    );
  }

  void _handleRemoteTap(RemoteMessage message) {
    _tapCoordinator.submit(serializeRemoteMessagePayload(message));
  }

  void markNavigationReady() => _tapCoordinator.markReady();

  void markNavigationNotReady({bool clearPending = false}) =>
      _tapCoordinator.markNotReady(clearPending: clearPending);

  NotificationSession? _readNotificationSession() {
    final token = API().sp.read('token')?.toString().trim();
    final userId = API().sp.read('userId')?.toString().trim();
    final role = API().sp.read('role')?.toString().trim();
    if (token == null ||
        token.isEmpty ||
        userId == null ||
        userId.isEmpty ||
        role == null ||
        role.isEmpty) {
      return null;
    }
    return NotificationSession(userId: userId, role: role);
  }

  void _navigate(NotificationNavigationDecision decision) {
    switch (decision.kind) {
      case NotificationNavigationKind.paymentDeepLink:
        final deepLink = PaymentDeepLink.parse(decision.deepLink!);
        deepLink?.navigate();
      case NotificationNavigationKind.singleMessage:
        try {
          final user = User.fromJson(
            Map<String, dynamic>.from(decision.arguments['user']! as Map),
          );
          Get.toNamed(
            Routes.chatInnerScreen,
            arguments: <String, Object?>{'userData': user},
          );
        } catch (_) {
          return;
        }
      case NotificationNavigationKind.route:
        final route = decision.route;
        if (route == null) return;
        Get.toNamed(route, arguments: decision.arguments);
        if (route == Routes.connectOnboardingScreen &&
            Get.isRegistered<StripeConnectController>()) {
          Get.find<StripeConnectController>().handleDeepLinkReturn();
        }
    }
    _refreshAffectedControllers();
  }

  void _refreshAffectedControllers() {
    if (Get.isRegistered<EventController>()) {
      Get.find<EventController>().refreshListsAfterMutation();
    }
    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().update();
    }
    if (Get.isRegistered<ManagerController>()) {
      Get.find<ManagerController>().update();
    }
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    _foregroundSubscription = null;
    _openedSubscription = null;
    _initialization = null;
  }
}
