import 'dart:async';
import 'dart:io';
import 'package:bot_toast/bot_toast.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:groovkin/billing/revenue_cat_gate.dart';
import 'package:groovkin/billing/native_billing_config.dart';
import 'package:groovkin/billing/native_billing_coordinator.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/View/authView/theme_controller.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/firebase/notification_services.dart';
import 'package:groovkin/firebase/fcm_token_manager.dart';
import 'package:groovkin/firebase_options.dart';
import 'package:groovkin/model/single_ton_data.dart';
import 'package:groovkin/payment/payment_deep_links.dart';
import 'package:groovkin/services/socket_io_class.dart';
import 'package:groovkin/payment/stripe_connect_controller.dart';
import 'package:groovkin/utils/constant.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

class StoreConfig {
  final Store store;
  final String apiKey;

  StoreConfig._interval({required this.store, required this.apiKey});
  static StoreConfig? instances;

  factory StoreConfig({required Store store, required String apiKey}) {
    return instances ??= StoreConfig._interval(store: store, apiKey: apiKey);
  }

  static StoreConfig get instance => StoreConfig.instances!;
}

Future<void> configureSDK() async {
  if (RevenueCatGate.block('configure')) return;
  if (!NativeBillingConfig.legacyRevenueCatSelected) return;
  await Purchases.setLogLevel(LogLevel.debug);
  PurchasesConfiguration configuration =
      PurchasesConfiguration(StoreConfig.instance.apiKey)
        ..appUserID = API().sp.read("userId").toString()
        ..purchasesAreCompletedBy = const PurchasesAreCompletedByRevenueCat();
  await Purchases.configure(configuration);
}

checkUserSubscriptionIsActive() async {
  if (RevenueCatGate.block('getCustomerInfo')) return;
  if (!NativeBillingConfig.legacyRevenueCatSelected) return;
  final HomeController homeController;
  final AuthController authController;

  if (Get.isRegistered<HomeController>()) {
    homeController = Get.find<HomeController>();
  } else {
    homeController = Get.put(HomeController(), permanent: true);
  }

  if (Get.isRegistered<AuthController>()) {
    authController = Get.find<AuthController>();
  } else {
    authController = Get.put(AuthController());
  }

  CustomerInfo customerInfo = await Purchases.getCustomerInfo();

  appData.entitlementIsActive =
      customerInfo.entitlements.all[entitlementID]?.isActive ?? false;

  authController.update();
  homeController.update();
}

bool isDark(BuildContext context) {
  return Theme.of(context).brightness == Brightness.dark;
}

Future<void> _initializeGoogleSignIn() async {
  if (Platform.isAndroid) {
    await GoogleSignIn.instance.initialize(
      serverClientId: googleWebClientId,
    );
  } else if (Platform.isIOS || Platform.isMacOS) {
    await GoogleSignIn.instance.initialize(
      clientId: googleIosClientId,
      serverClientId: googleWebClientId,
    );
  } else {
    await GoogleSignIn.instance.initialize();
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final startup = GroovkinEnvironment.installResolved(
    releaseMode: kReleaseMode,
    environmentName: const String.fromEnvironment(
      GroovkinEnvironment.defineName,
    ),
    stagingApiBase: const String.fromEnvironment(
      GroovkinEnvironment.stagingApiDefine,
    ),
    stagingSocketOrigin: const String.fromEnvironment(
      GroovkinEnvironment.stagingSocketDefine,
    ),
  );
  if (startup.blocked) {
    runApp(ConfigurationBlockedApp(
      message: startup.blockMessage ??
          'This build has no valid Groovkin environment.',
    ));
    return;
  }
  final environment = startup.environment;

  if (NativeBillingConfig.legacyRevenueCatSelected) {
    if (Platform.isIOS || Platform.isMacOS) {
      StoreConfig(apiKey: appleApiKey, store: Store.appStore);
    } else {
      StoreConfig(apiKey: googleApiKey, store: Store.playStore);
    }
  }

  if (environment.allowsFirebase) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    await _initializeGoogleSignIn();

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }
  SystemChrome.setPreferredOrientations(
      [DeviceOrientation.portraitDown, DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.edgeToEdge,
  );
  await GetStorage.init();
  if (NativeBillingConfig.nativeSelected) {
    await NativeBillingCoordinator.instance.initializeFromStoredSession();
  }
  Get.put(ThemeController());
  if (environment.allowsSockets) {
    SocketIoClass().start();
  }
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final NotificationService notificationService = NotificationService.instance;
  late AuthController authController;
  ThemeController themeController = Get.find<ThemeController>();

  Future<void> fetchSubscription() async {
    await configureSDK();
    checkUserSubscriptionIsActive();
    authController.restore();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    if (Get.isRegistered<AuthController>()) {
      authController = Get.find<AuthController>();
    } else {
      authController = Get.put(AuthController());
    }
    authController.bindRealtimeNotifications();

    print("Role :${API().sp.read("role")}");
    final role = API().sp.read("role") ?? "User"; // default role

    themeController.fetchUserTheme(role);
    if (API().sp.read("userId") != null) {
      if (NativeBillingConfig.legacyRevenueCatSelected &&
          GroovkinEnvironment.current.allowsRevenueCat) {
        fetchSubscription();
      }
      if (API().sp.read("token") != null &&
          GroovkinEnvironment.current.networkEnabled) {
        authController.ensureAuthenticatedProfile();
      }
    }

    if (GroovkinEnvironment.current.allowsFirebase) {
      unawaited(notificationService.initialize());
    }

    PaymentDeepLinkService.instance.init().then((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        PaymentDeepLinkService.instance.flushInitialLink();
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        GroovkinEnvironment.current.allowsFirebase) {
      unawaited(FcmTokenManager.instance.syncAuthenticatedSession());
    }
    if (state == AppLifecycleState.resumed &&
        NativeBillingConfig.nativeSelected) {
      NativeBillingCoordinator.instance.refresh();
    }
    if (state == AppLifecycleState.resumed &&
        Get.isRegistered<StripeConnectController>()) {
      final connect = Get.find<StripeConnectController>();
      if (connect.awaitingBrowserReturn) {
        connect.handleBrowserReturn();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Builder(builder: (context) {
      return GetBuilder<ThemeController>(builder: (controller) {
        return GetMaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Groovkin',
          theme: ThemeData(
            textSelectionTheme: TextSelectionThemeData(
              cursorColor: DynamicColor.yellowClr,
              selectionColor: DynamicColor.yellowClr,
              selectionHandleColor: DynamicColor.yellowClr,
            ),
            brightness: Brightness.light,
            primaryColor: const Color(0xff040305),
            cardColor: Colors.white,
            // primaryColor: const Color(0xffFFFFFF),
            // primaryColor: Colors.grey,
            scaffoldBackgroundColor: Colors.white,
            textTheme: const TextTheme(
                labelLarge: TextStyle(
                    color: Colors.white, fontFamily: 'poppinsMedium')),
          ),
          darkTheme: ThemeData(
            textSelectionTheme: TextSelectionThemeData(
              cursorColor: DynamicColor.yellowClr,
              selectionColor: DynamicColor.yellowClr,
              selectionHandleColor: DynamicColor.yellowClr,
            ),
            brightness: Brightness.dark,
            primaryColor: const Color(0xffFFFFFF),
            // primaryColor: Color(0xff040305),
            cardColor: Colors.white,
            scaffoldBackgroundColor: Colors.black,
            textTheme: const TextTheme(
              labelLarge:
                  TextStyle(color: Colors.white, fontFamily: 'poppinsMedium'),
            ),
          ),
          navigatorObservers: [BotToastNavigatorObserver()],
          routingCallback: (routing) {
            if (routing?.current != Routes.splashScreen) {
              notificationService.markNavigationReady();
            }
          },
          builder: (context, child) {
            child = ScrollConfiguration(
              behavior: MyBehavior(),
              child: EasyLoading.init(builder: BotToastInit())(context, child),
            );
            // child = SafeArea(top: false, child: child);
            return child;
          },
          // themeMode: ThemeMode.light,
          // themeMode: API().sp.read("apptheme") == ThemeMode.light.name
          //     ? ThemeMode.light
          //     : ThemeMode.dark,
          themeMode: controller.themeMode,
          // themeMode: ThemeMode.system,
          initialRoute: AppPages.initial,
          getPages: AppPages.routes,
        );
      });
    });
  }
}

class ConfigurationBlockedApp extends StatelessWidget {
  const ConfigurationBlockedApp({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Groovkin configuration blocked',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                Text(message),
                const SizedBox(height: 16),
                const Text(
                  'A debug or profile build does not contact production '
                  'unless GROOVKIN_ENV=production is set explicitly.\n\n'
                  'Use --dart-define=GROOVKIN_ENV=mock\n'
                  'or --dart-define=GROOVKIN_ENV=staging with '
                  '--dart-define=GROOVKIN_STAGING_API_BASE set to an '
                  'http(s) URL that is not the production Groovkin host.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MyBehavior extends ScrollBehavior {
  @override
  Widget buildOverscrollIndicator(
      BuildContext context, Widget child, ScrollableDetails details) {
    return child;
  }
}
