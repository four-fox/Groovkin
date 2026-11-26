import 'dart:async';
import 'dart:developer';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:app_settings/app_settings.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/eventController.dart';
import 'package:groovkin/View/bottomNavigation/settingView/allUnfollowerModel.dart';
import 'package:groovkin/auth/auth_platform.dart';
import 'package:groovkin/billing/native_billing_config.dart';
import 'package:groovkin/billing/native_billing_coordinator.dart';
import 'package:groovkin/billing/revenue_cat_gate.dart';
import 'package:groovkin/config/groovkin_environment.dart';
import 'package:groovkin/firebase/fcm_token_manager.dart';
import 'package:groovkin/firebase/notification_services.dart';
import 'package:groovkin/main.dart';
import 'package:groovkin/model/get_specific_artist_model.dart' as get_specific;
import 'package:groovkin/model/my_groovkin_model.dart' as groovkin;
import 'package:groovkin/model/notification_model.dart';
import 'package:groovkin/model/spotify_artist_genre_model.dart';
import 'package:groovkin/payment/stripe_config_service.dart';
import 'package:groovkin/utils/constant.dart';
import 'package:bot_toast/bot_toast.dart';
import 'package:dio/dio.dart' as form;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/CustomMultipart.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Components/Network/backend_error.dart';
import 'package:groovkin/Components/alertmessage.dart';
import 'package:groovkin/Components/button.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/View/GroovkinUser/survey/surveyModel.dart';
import 'package:groovkin/View/bottomNavigation/bottomNavigation.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/View/profile/profileModel.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import '../../model/invite_model.dart';
import '../../services/socket_io_class.dart';
import '../../model/single_ton_data.dart';
import '../../model/switch_model.dart';
import '../../auth/profile_zip.dart';
import '../../auth/session_cleanup.dart';
import '../../analytics/organizer_analytics_controller.dart';
import '../../auth/social_register_decision.dart';
import '../../location/location_contract.dart';
import '../../location/location_controller.dart';
import '../../location/location_dialog.dart';
import '../../utils/event_media.dart';
import '../../utils/backend_contract.dart';
import '../../utils/invite_code.dart';
import '../../utils/json_parsers.dart';
import '../../utils/search_radius.dart';
import '../GroovkinManager/venueDetailsModel.dart';
import '../GroovkinUser/UserBottomView/userBottomNav.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import '../bottomNavigation/homeTabs/organizerHomeModel/alleventsModel.dart';

enum ChangeRole { user, organizer, manager }

/// Locked portrait flyer crop ratio for create-event banners.
class _EventBannerAspectRatioPreset implements CropAspectRatioPresetData {
  const _EventBannerAspectRatioPreset();

  @override
  String get name => '3x4';

  @override
  (int, int)? get data => (3, 4);
}

class AuthController extends GetxController {
  String? accessToken;
  final RxInt unseenNotificationCount = 0.obs;

  /// True only after signup preflight passes. Login must not inherit it.
  bool attachRegistrationLocation = false;
  Future<bool>? _registrationGate;

  /// Role for the signup currently in progress. Null on the login screen.
  String? activeSignupRole;
  bool _signupInFlight = false;
  bool googleAuthBusy = false;
  final PendingSocialCredential pendingSocial = PendingSocialCredential();
  final ProfileLoadGate profileLoadGate = ProfileLoadGate();
  bool profileZipLoading = false;

  String? get socialPlatformToken {
    if (pendingSocial.isHeld) return pendingSocial.token;
    final stored = API().sp.read('accessToken');
    return stored?.toString();
  }

  @override
  void onInit() {
    super.onInit();
    onSessionRevoked = _handleSessionRevoked;
  }

  @override
  void onClose() {
    if (onSessionRevoked == _handleSessionRevoked) {
      onSessionRevoked = null;
    }
    super.onClose();
  }

  void _handleSessionRevoked() {
    FcmTokenManager.instance.onSessionRevoked();
    NotificationService.instance.markNavigationNotReady(clearPending: true);
    clearAuthenticatedProfile();
  }

  LocationAvailabilityController _ensureLocationController() {
    if (Get.isRegistered<LocationAvailabilityController>()) {
      return Get.find<LocationAvailabilityController>();
    }
    return Get.put(LocationAvailabilityController(), permanent: true);
  }

  /// A role button starts a new registration. Forward/back inside that role
  /// does not call this, so country, state, and ZIP stay put.
  void beginRoleRegistration(String storageRole) {
    activeSignupRole = storageRole;
    API().sp.write('currentRole', storageRole);
    API().sp.write('role', storageRole);
    _registrationGate = null;
    attachRegistrationLocation = false;
    _signupInFlight = false;
    pendingSocial.clear();
    API().sp.remove('emailSocial');
    API().sp.remove('nameSocial');
    API().sp.remove('accessToken');
    emailController.clear();
    passwordController.clear();
    confirmPasswordController.clear();
    firstNameController.clear();
    lastNameController.clear();
    displayNameController.clear();
    countryController.clear();
    stateController.clear();
    zipController.clear();
    inviteCodeController.clear();
    _ensureLocationController().resetRegistrationDraft();
    update();
  }

  void discardRegistrationDraft() {
    activeSignupRole = null;
    attachRegistrationLocation = false;
    _registrationGate = null;
    countryController.clear();
    stateController.clear();
    zipController.clear();
    if (Get.isRegistered<LocationAvailabilityController>()) {
      Get.find<LocationAvailabilityController>().resetRegistrationDraft();
    }
  }

  void clearPendingSocial() {
    pendingSocial.clear();
  }

  void clearAuthenticatedProfile() {
    profileLoadGate.invalidate();
    userData = null;
    profileZipLoading = false;
    clearCachedOrganizerAnalytics();
    _clearLegacyAnalyticsModels();
    update();
  }

  void _clearLegacyAnalyticsModels() {
    if (!Get.isRegistered<HomeController>()) return;
    final home = Get.find<HomeController>();
    home.analyticsModel = null;
    home.analyticsListModel = null;
    clearRegisteredHomeFeeds();
  }

  bool adoptAuthenticatedProfile(dynamic payload) {
    final details = userDetailsMap(payload);
    final id =
        details?['id']?.toString() ?? API().sp.read('userId')?.toString();
    profileLoadGate.start(id);
    final model = profileModelFromAuthPayload(payload);
    if (model == null) return false;
    userData = model;
    profileZipLoading = false;
    update();
    return true;
  }

  Future<void> ensureAuthenticatedProfile({bool showLoader = true}) async {
    final userId = API().sp.read('userId')?.toString();
    final token = API().sp.read('token');
    if (userId == null || userId.isEmpty || token == null) return;
    final zip = userData?.data?.profile?.zipCode?.toString().trim();
    if (profileLoadGate.userId == userId && zip != null && zip.isNotEmpty) {
      return;
    }
    final showLoading = showLoader && (zip == null || zip.isEmpty);
    if (showLoading && !profileZipLoading) {
      profileZipLoading = true;
      update();
    }
    await getProfile(userId: userId, showLoader: showLoader);
  }

  void _captureAuthenticatedProfile(dynamic payload) {
    final seeded = adoptAuthenticatedProfile(payload);
    if (!seeded) {
      // Profile refresh must not cover login with another global spinner.
      ensureAuthenticatedProfile(showLoader: false);
    }
  }

  void _assignRoleAfterAuth(
    dynamic payload, {
    required bool keepSelectedRole,
  }) {
    API().sp.remove('role');
    API().sp.remove('currentRole');
    _applyBackendRoles(payload);
    if (API().sp.read('role') == null) {
      final fallback = keepSelectedRole ? (activeSignupRole ?? 'User') : 'User';
      API().sp.write('role', fallback);
      API().sp.write('currentRole', fallback);
    }
  }

  void _openRoleHome(dynamic payload) {
    final data = parseMap(payload) ?? {};
    final details = parseMap(data['user_details']) ?? data;
    if (requiresProfileCompletion &&
        (API().sp.read('role') == 'User' || details['active_role'] == 'user')) {
      _bindControllersFromAuthPayload(payload);
      Get.offAllNamed(Routes.createProfile, arguments: {
        'socialType': API().sp.read('socialType'),
        'accessToken': socialPlatformToken,
        'isClear': false,
        'completeAfterSocial': true,
      });
      return;
    }
    if (API().sp.read('role') == 'User') {
      API().sp.write('isUserCreated', details['is_user_created']);
      if (details['is_user_created'] == 0) {
        Get.offAllNamed(Routes.surveyLifeStyleScreen, arguments: {
          'update': false,
        });
      } else {
        selectUserIndexxx.value = 0;
        Get.offAllNamed(Routes.userBottomNavigationNav);
      }
      return;
    }
    if (API().sp.read('role') == 'eventOrganizer') {
      API().sp.write('isEventCreated', details['is_event_created']);
      if (details['is_event_created'] == 0) {
        Get.offAllNamed(Routes.serviceScreen, arguments: {'addMoreService': 1});
      } else {
        selectIndexxx.value = 0;
        Get.offAllNamed(Routes.bottomNavigationView,
            arguments: {'indexValue': 0});
      }
      return;
    }
    selectIndexxx.value = 0;
    Get.offAllNamed(Routes.bottomNavigationView, arguments: {'indexValue': 0});
  }

  LocationAvailabilityController? get _locationController {
    if (!Get.isRegistered<LocationAvailabilityController>()) return null;
    return Get.find<LocationAvailabilityController>();
  }

  Future<bool> prepareRegistrationLocation(BuildContext context) {
    final inFlight = _registrationGate;
    if (inFlight != null) return inFlight;
    final future = _runRegistrationLocation(context);
    _registrationGate = future;
    return future.whenComplete(() {
      if (identical(_registrationGate, future)) {
        _registrationGate = null;
      }
    });
  }

  Future<bool> _runRegistrationLocation(BuildContext context) async {
    final location = _locationController;
    if (location == null || !location.catalogsReady) {
      attachRegistrationLocation = false;
      return true;
    }
    final result = await location.gateRegistration();
    _syncLocationTextFields();
    if (result.allowed) {
      attachRegistrationLocation = true;
      return true;
    }
    attachRegistrationLocation = false;
    if (context.mounted) {
      await showLocationMessage(context, result);
    }
    return false;
  }

  void _syncLocationTextFields() {
    final draft = _locationController?.draft;
    if (draft == null) return;
    if ((draft.countryName ?? '').isNotEmpty) {
      countryController.text = draft.countryName!;
    }
    if ((draft.stateName ?? '').isNotEmpty) {
      stateController.text = draft.stateName!;
    }
    if (draft.postalCode.isNotEmpty) {
      zipController.text = draft.postalCode;
    }
  }

  Map<String, String> _registrationLocationFields() {
    if (!attachRegistrationLocation) return const {};
    _syncLocationTextFields();
    return _locationController?.fieldsForSubmit(includeCodes: true) ?? const {};
  }

  bool _profileLocationChanged() {
    final location = _locationController;
    if (location?.confirmed != null) {
      return !location!.locationMatchesConfirmed;
    }
    final profile = userData?.data?.profile;
    if (profile == null) {
      return countryController.text.trim().isNotEmpty ||
          stateController.text.trim().isNotEmpty ||
          normalizePostal(zipController.text).isNotEmpty;
    }
    return countryController.text.trim() != (profile.country ?? '').trim() ||
        stateController.text.trim() != (profile.selectState ?? '').trim() ||
        normalizePostal(zipController.text) !=
            normalizePostal('${profile.zipCode ?? ''}');
  }

  Map<String, String> _profileLocationFields() {
    _syncLocationTextFields();
    final location = _locationController;
    if (location != null &&
        (location.draft.countryCode != null ||
            location.draft.postalCode.isNotEmpty)) {
      return location.fieldsForSubmit(
        includeCodes: location.draft.countryCode != null,
      );
    }
    return {
      if (stateController.text.trim().isNotEmpty)
        'select_state': stateController.text.trim(),
      if (countryController.text.trim().isNotEmpty)
        'country': countryController.text.trim(),
      if (normalizePostal(zipController.text).isNotEmpty)
        'zip_code': normalizePostal(zipController.text),
    };
  }

  Future<void> _presentRequestFailure(
    dynamic response, {
    required bool returnToLocation,
  }) async {
    final result = interpretLocationResponse(response);
    if (isLocationErrorCode(result.code)) {
      if (returnToLocation) {
        _locationController?.restoreConfirmed();
      }
      final dialogContext = Get.context;
      if (dialogContext != null && dialogContext.mounted) {
        await showLocationMessage(dialogContext, result);
      }
      if (returnToLocation && result.code != null) {
        return;
      }
      return;
    }
    if (API.toastsSilencedForTests) return;
    BotToast.showText(
      text: result.message.trim().isEmpty
          ? backendErrorMessage(response)
          : result.message,
    );
  }

  void bindRealtimeNotifications() {
    SocketIoClass().onNotificationCount = (count) {
      unseenNotificationCount.value = count;
      update();
      if (notificationModel != null) {
        getAllNotification(silent: true);
      }
    };
  }

  ///intro functionality
  final _index = 0.obs;
  RxInt indexValue = 0.obs;
  RxBool themeSwitchValue = false.obs;

  List<intro> introduction = [
    intro(
      title: "Event Attendee",
      body:
          "Groovkin is an innovative event management app designed to enhance your event experience as an attendee. Discover a wide range of events happening around you, from concerts and workshops to conferences and parties.",
      image: "assets/introo 1.jpg",
      btnText: "Next",
    ),
    intro(
      title: "Event Organizer",
      body:
          "Groovkin provides event organizers with a comprehensive platform to plan, organize, and execute successful events. As an event organizer, you can leverage the power of Groovkin to streamline your event management process.",
      image: "assets/introo 3.jpg",
      btnText: "Next",
    ),
    intro(
      title: "Venue Manager",
      body:
          "Groovkin offers property owners a seamless way to monetize their venues by connecting them with event organizers in need of suitable spaces. Whether you own a conference hall, a  venue.",
      image: "assets/introo 2.jpg",
      btnText: "Get Started",
    ),
  ];

  set index(value) => _index.value = value;
  get index => _index.value;

  RxInt radioValue = 6.obs;
  RxBool savingProfile = false.obs;
  RxBool savingSurvey = false.obs;
  List<int> allowedSearchRadii = List<int>.from(kDefaultSearchRadiiMiles);
  int searchRadiusMiles = 25;
  List<String> missingProfileFields = [];
  bool requiresProfileCompletion = false;

  ///quick survey condition Value

  RxBool hipHop = false.obs;
  RxBool soul = false.obs;
  RxBool rock = false.obs;
  RxBool african = false.obs;
  RxBool latin = false.obs;
  RxBool jazz = false.obs;
  RxBool country = false.obs;
  RxBool dance = false.obs;
  RxBool international = false.obs;

  /// quick survey of groovkin
  RxBool foodies = false.obs;
  RxBool sportFan = false.obs;
  RxBool gaming = false.obs;

  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();
  final aboutController = TextEditingController();
  final zipController = TextEditingController();
  final inviteCodeController = TextEditingController();
  final instagramController = TextEditingController();
  final twitterXController = TextEditingController();
  final youtubeController = TextEditingController();
  RxBool showPassword = true.obs;
  RxBool showConfirmPassword = true.obs;

  /// user register
  sigUp(context,
      {String? signUpPlatform, String? platformId, String? role}) async {
    if (_signupInFlight) return;
    _signupInFlight = true;
    final locationWasAttached = attachRegistrationLocation;
    try {
      if (attachRegistrationLocation && context is BuildContext) {
        final allowed = await prepareRegistrationLocation(context);
        if (!allowed) return;
      }
      List imageList = [];

      if (imageBytes != null) {
        var a = multiPartingImage(imageBytes);
        imageList.add(a);
      }

      final inviteCode = canonicalInviteCodeOrNull(inviteCodeController.text);
      final locationFields = _registrationLocationFields();
      var formData = form.FormData.fromMap({
        "first_name": firstNameController.text,
        "last_name": lastNameController.text,
        "email": emailController.text,
        "display_name": displayNameController.text,
        "birth_year": dobController.text,
        "phone_number": phoneNumController.text,
        "password": passwordController.text,
        if (referralCodeController.text.isNotEmpty)
          "referral_code": referralCodeController.text,
        if ((API().sp.read("role") == "eventManager") &&
            (companyNameController.text.isNotEmpty))
          "company_name": companyNameController.text,
        "password_confirmation": confirmPasswordController.text,
        if ((locationFields['select_state'] ?? '').trim().isNotEmpty)
          "select_state": locationFields['select_state'],
        if ((locationFields['country'] ?? '').trim().isNotEmpty)
          "country": locationFields['country'],
        if (locationFields['country_code'] != null)
          "country_code": locationFields['country_code'],
        if (locationFields['state_code'] != null)
          "state_code": locationFields['state_code'],
        if (locationFields['city'] != null) "city": locationFields['city'],
        if (role != null)
          "role": API().sp.read("role") == "User"
              ? "user"
              : API().sp.read("role") == "eventManager"
                  ? "venue_manager"
                  : "event_owner",
        if (role == null) "role": "user",
        "signup_platform": signUpPlatform,
        "platform_id": platformId,
        if (imageList.isNotEmpty) "image[]": imageList,
        if ((locationFields['zip_code'] ?? '').isNotEmpty)
          "zip_code": locationFields['zip_code'],
        "instagram_link": instagramController.text,
        "twitter_link": twitterXController.text,
        "youtube_link": youtubeController.text,
        "about": aboutController.text,
        if (inviteCode != null) "invite_code": inviteCode,
      });

      var response = await API().postApi(
        formData,
        "register",
        multiPart: imageList.isNotEmpty ? true : false,
        suppressErrorToast: true,
      );

      if (response == null) {
        BotToast.showText(text: kLocationNetworkMessage);
        return;
      }
      if (response.statusCode != 200) {
        if (signUpPlatform == 'google') {
          final decision = decideSocialRegister(
            response,
            locationWasAttached: locationWasAttached,
          );
          if (decision.needsLocation) {
            if (platformId != null && platformId.isNotEmpty) {
              pendingSocial.hold('google', platformId);
            }
            if (!locationWasAttached) {
              activeSignupRole = null;
              countryController.clear();
              stateController.clear();
              zipController.clear();
              _ensureLocationController().resetRegistrationDraft();
            }
            if (Get.currentRoute == Routes.googleRegistrationScreen) {
              await _presentRequestFailure(response, returnToLocation: false);
            } else {
              Get.toNamed(Routes.googleRegistrationScreen);
            }
            return;
          }
          if (decision.outcome == SocialRegisterOutcome.expiredCredential) {
            clearPendingSocial();
            BotToast.showText(text: decision.message);
            return;
          }
          if (decision.outcome == SocialRegisterOutcome.failed) {
            BotToast.showText(
              text: decision.message.isEmpty
                  ? kLocationNetworkMessage
                  : decision.message,
            );
            return;
          }
        }
        await _presentRequestFailure(response, returnToLocation: false);
        return;
      }

      if (response.statusCode == 200) {
        inviteCodeController.clear();
        if (response.data["data"]["user_details"]["signup_platform"] == "app") {
          if (response.data["data"]["user_details"]["otp_status"] == 0) {
            API().sp.write("email", emailController.text);
            _applyBackendRoles(response.data['data']);
            Get.offAllNamed(Routes.emailVerifiedOtpScreen);
          }
        } else {
          clearCachedOrganizerAnalytics();
          _clearLegacyAnalyticsModels();
          API().sp.write("socialType", signUpPlatform);
          _persistAuthUser(response.data['data']);
          _assignRoleAfterAuth(
            response.data['data'],
            keepSelectedRole: locationWasAttached,
          );
          configureSDK();
          _captureAuthenticatedProfile(response.data['data']);
          API().sp.write("isUserCreated",
              response.data['data']['user_details']['is_user_created']);
          if (requiresProfileCompletion) {
            _bindControllersFromAuthPayload(response.data['data']);
            emailController.text =
                API().sp.read("emailSocial") ?? emailController.text;
            if (displayNameController.text.isEmpty) {
              displayNameController.text =
                  API().sp.read("nameSocial")?.toString() ?? "";
            }
            update();
            final token = socialPlatformToken;
            clearPendingSocial();
            Get.offAllNamed(Routes.createProfile, arguments: {
              "socialType": API().sp.read("socialType"),
              "accessToken": token,
              "isClear": false,
              "completeAfterSocial": true,
            });
            return;
          }
          clearTextFields();
          final profile = response.data["data"]["user_details"]["profile"];
          if (profile != null && profile["id"] != null) {
            discardRegistrationDraft();
            clearPendingSocial();
            _openRoleHome(response.data['data']);
          } else {
            emailController.text = API().sp.read("emailSocial") ?? '';
            update();
            final token = socialPlatformToken;
            clearPendingSocial();
            Get.toNamed(Routes.createProfile, arguments: {
              "socialType": API().sp.read("socialType"),
              "accessToken": token,
              "isClear": false,
              "completeAfterSocial": true,
            });
          }
        }
      }
    } finally {
      _signupInFlight = false;
    }
  }

  verifyEmailOtp(String otp) async {
    try {
      String email = API().sp.read("email");
      var formData = {
        "email": email,
        "otp": otp,
      };

      var response = await API().postApi(
        formData,
        "verify-otp",
        suppressErrorToast: true,
      );

      if (response == null) return;
      if (response.statusCode != 200) {
        final result = interpretLocationResponse(response);
        if (isLocationErrorCode(result.code)) {
          final dialogContext = Get.context;
          if (dialogContext != null && dialogContext.mounted) {
            await showLocationMessage(dialogContext, result);
          }
          Get.offAllNamed(Routes.loginOrSignUpScreen);
        } else {
          BotToast.showText(
            text: result.message.trim().isEmpty
                ? backendErrorMessage(response)
                : result.message,
          );
        }
        return;
      }

      if (response.statusCode == 200) {
        if (response.data["data"]["user_details"]["signup_platform"] == "app") {
          clearCachedOrganizerAnalytics();
          _clearLegacyAnalyticsModels();
          _persistAuthUser(response.data['data']);
          configureSDK();
          _applyBackendRoles(response.data['data']);
          _captureAuthenticatedProfile(response.data['data']);
          clearTextFields();
          discardRegistrationDraft();
          if (API().sp.read("role") == "User") {
            API().sp.write("isUserCreated",
                response.data['data']['user_details']['is_user_created']);
            Get.offAllNamed(Routes.welComeScreen);
          } else if (API().sp.read("role") == "eventOrganizer") {
            API().sp.write("isEventCreated",
                response.data['data']['user_details']['is_event_created']);
            Get.offAllNamed(Routes.welComeScreen);
          } else {
            Get.offAllNamed(Routes.welComeScreen);

            // Get.offAllNamed(Routes.createCompanyProfileScreen,
            //   arguments: {
            //   "updationCondition": false,
            //     "skipBtnHide": false,
            //   }
            // );
          }
        }
      }
    } catch (e) {}
  }

  RxBool validatingInvite = false.obs;

  Future<bool> validateInviteCode({
    String? inviteCode,
    String? email,
    String? role,
    bool required = true,
  }) async {
    final raw = inviteCode ?? inviteCodeController.text;
    if (inviteCodeExceedsCanonicalLength(raw)) {
      BotToast.showText(text: kInviteCodeFormatError);
      return false;
    }
    final code = canonicalInviteCodeOrNull(raw);
    if (code != null) {
      inviteCodeController.text = code;
    }
    final selectedRole =
        role ?? backendRoleFromStorage(API().sp.read("role")?.toString());
    final selectedEmail = (email ?? emailController.text).trim();
    if (code == null || code.isEmpty) {
      if (!required) return true;
      BotToast.showText(
        text: messageForErrorCode('invite_required') ??
            'A valid invite code is required for this account type.',
      );
      return false;
    }
    if (!isCanonicalInviteCode(code)) {
      BotToast.showText(text: kInviteCodeFormatError);
      return false;
    }
    if (selectedRole == kRoleVenueManager && selectedEmail.isEmpty) {
      BotToast.showText(
        text: messageForErrorCode('invite_email_required') ??
            'Email is required.',
      );
      return false;
    }
    validatingInvite(true);
    update();
    try {
      final response = await API().postApi(
        {
          "invite_code": code,
          "role": selectedRole,
          "email": selectedEmail,
        },
        "validate-invite-code",
        auth: false,
      );
      if (isBackendSuccess(response)) {
        return true;
      }
      BotToast.showText(text: backendErrorMessage(response));
      return false;
    } catch (_) {
      BotToast.showText(
        text: 'Unable to validate invite code. Please try again.',
      );
      return false;
    } finally {
      validatingInvite(false);
      update();
    }
  }

  /// login function
  final loginEmailController = TextEditingController();
  final loginPasswordController = TextEditingController();
  RxBool loginShowPassword = true.obs;

  login() async {
    try {
      final formData = {
        "email": loginEmailController.text,
        "password": loginPasswordController.text,
      };

      final response = await API().postApi(formData, "login");
      if (response == null || response.statusCode != 200) return;

      final body = parseMap(response.data);
      if (body == null) {
        _loginFailure('The login response could not be read.');
        return;
      }
      if (body["message"] == "OTP has been sent to your email address.") {
        API().sp.write("email", loginEmailController.text);
        Get.offAllNamed(Routes.emailVerifiedOtpScreen);
        return;
      }

      final data = parseMap(body['data']);
      final details = parseMap(data?['user_details']);
      if (data == null || details == null || data['token'] == null) {
        _loginFailure('The login response did not include a session.');
        return;
      }

      clearAuthenticatedProfile();
      _persistAuthUser(data);
      API().sp.remove("currentRole");
      API().sp.remove("role");
      _captureAuthenticatedProfile(data);
      await configureSDK();
      _openLoginDestination(data, details);
      loginEmailController.clear();
      loginPasswordController.clear();
    } catch (_) {
      _loginFailure('Login could not be completed. Please try again.');
    } finally {
      closeApiLoading();
    }
  }

  void _loginFailure(String message) {
    if (API.toastsSilencedForTests) return;
    BotToast.showText(text: message);
  }

  void _openLoginDestination(
    Map<String, dynamic> data,
    Map<String, dynamic> details,
  ) {
    syncStoreAfterLogin();
    _applyBackendRoles(data);
    if (requiresProfileCompletion &&
        (API().sp.read("role") == "User" || details['active_role'] == 'user')) {
      _bindControllersFromAuthPayload(data);
      Get.offAllNamed(Routes.createProfile, arguments: {
        "socialType": API().sp.read("socialType") ?? details['signup_platform'],
        "accessToken": API().sp.read("accessToken"),
        "isClear": false,
        "completeAfterSocial": true,
      });
      return;
    }
    if (sp.read("role") == "User") {
      API().sp.write("isUserCreated", details['is_user_created']);
      if (details['is_user_created'] == 0) {
        Get.offAllNamed(Routes.surveyLifeStyleScreen, arguments: {
          "update": false,
        });
      } else {
        selectUserIndexxx.value = 0;
        Get.offAllNamed(Routes.userBottomNavigationNav);
      }
    } else if (sp.read("role") == "eventOrganizer") {
      API().sp.write("isEventCreated", details['is_event_created']);
      if (details['is_event_created'] == 0) {
        Get.offAllNamed(Routes.serviceScreen, arguments: {"addMoreService": 1});
      } else {
        selectIndexxx.value = 0;
        Get.offAllNamed(Routes.bottomNavigationView,
            arguments: {"indexValue": 0});
      }
    } else {
      selectIndexxx.value = 0;
      Get.offAllNamed(Routes.bottomNavigationView,
          arguments: {"indexValue": 0});
    }
  }

  /// todo forgot password functionality
  final forgotPassEmailController = TextEditingController();

  forgotPassword() async {
    var formData = form.FormData.fromMap({
      "email": forgotPassEmailController.text,
    });
    var response = await API().postApi(formData, "send-password-otp");
    if (response.statusCode == 200) {
      bottomToast(text: response.data["message"].toString());
      Get.toNamed(Routes.oTPScreen);
    }
  }

  /// New Password Screen
  final newPassController = TextEditingController();
  final newConfirmPassController = TextEditingController();
  final newPassOTPController = TextEditingController();

  newPassword() async {
    var formData = form.FormData.fromMap({
      "email": forgotPassEmailController.text,
      "otp": newPassOTPController.text,
      "password": newPassController.text,
      "password_confirmation": newConfirmPassController.text,
    });
    var response = await API().postApi(formData, "reset-password");
    if (response.statusCode == 200) {
      BotToast.showText(text: "Reset Password Successfully");
      Get.offAllNamed(Routes.loginScreen);
    }
  }

  /// Roles password
  final oldPasswordController = TextEditingController();
  final newPasswordController = TextEditingController();
  final newConfirmPasswordController = TextEditingController();

  changePassword(context, theme) async {
    var formData = form.FormData.fromMap({
      "old_password": oldPasswordController.text,
      "password": newPasswordController.text,
      "password_confirmation": newConfirmPasswordController.text,
    });
    var response = await API().postApi(formData, "change-password");
    if (response.statusCode == 200) {
      showDialog(
          barrierColor: Colors.transparent,
          context: context,
          barrierDismissible: true,
          builder: (BuildContext context) {
            return AlertWidget(
                height: kToolbarHeight * 5,
                bgColor: true,
                container: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    const Image(image: AssetImage("assets/sucses.png")),
                    Text(
                      "Successfully change\nPassword",
                      textAlign: TextAlign.center,
                      style: poppinsMediumStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: theme.scaffoldBackgroundColor,
                          context: context),
                    ),
                    CustomButton(
                      borderClr: Colors.transparent,
                      color1: DynamicColor.blackClr,
                      color2: DynamicColor.blackClr,
                      widths: 120,
                      heights: 35,
                      onTap: () {
                        Get.back();
                        Get.back();
                        Get.back();
                      },
                      text: "Done",
                    ),
                  ],
                ));
          });
    }
  }

  /// todo forgot password functionality

  /// clear signUp and create profile fields
  bool _isMissingProfileValue(dynamic value) {
    if (value == null) return true;
    return value.toString().trim().isEmpty || value.toString() == "null";
  }

  bool _isRequiredProfileField(String field) {
    const required = {'display_name', 'zip_code', 'select_state'};
    return required.contains(field);
  }

  bool evaluateProfileCompletion({
    dynamic userDetails,
    dynamic profile,
  }) {
    final details = parseMap(userDetails) ?? {};
    final profileMap = parseMap(profile) ?? parseMap(details['profile']) ?? {};

    missingProfileFields = parseStringList(
      details['missing_profile_fields'] ?? profileMap['missing_profile_fields'],
    );
    final completionFields = parseStringList(
      details['profile_completion_fields'] ??
          profileMap['profile_completion_fields'],
    );

    if (details.containsKey('requires_profile_completion') ||
        profileMap.containsKey('requires_profile_completion')) {
      requiresProfileCompletion = parseBool(
        details['requires_profile_completion'] ??
            profileMap['requires_profile_completion'],
      );
    } else if (details.containsKey('is_complete_profile') ||
        profileMap.containsKey('is_complete_profile')) {
      requiresProfileCompletion = !parseBool(
        details['is_complete_profile'] ?? profileMap['is_complete_profile'],
        fallback: true,
      );
    } else if (missingProfileFields.isNotEmpty) {
      requiresProfileCompletion =
          missingProfileFields.any(_isRequiredProfileField);
    } else {
      requiresProfileCompletion = _isMissingProfileValue(
            details['name'] ?? profileMap['display_name'],
          ) ||
          _isMissingProfileValue(profileMap['zip_code']) ||
          _isMissingProfileValue(profileMap['select_state']);
    }

    if (completionFields.isNotEmpty && !requiresProfileCompletion) {
      requiresProfileCompletion = completionFields.any((field) {
        if (!_isRequiredProfileField(field)) return false;
        if (field == 'display_name') {
          return _isMissingProfileValue(details['name']) &&
              _isMissingProfileValue(profileMap['display_name']);
        }
        return _isMissingProfileValue(profileMap[field]);
      });
    }

    API().sp.write("requiresProfileCompletion", requiresProfileCompletion);
    API().sp.write("isCompleteProfile", requiresProfileCompletion ? 0 : 1);
    return requiresProfileCompletion;
  }

  void _persistAuthUser(dynamic payload) {
    final data = parseMap(payload) ?? {};
    final details = parseMap(data['user_details']) ?? data;
    if (data['token'] != null) {
      API().sp.write("token", data['token']);
    }
    if (details['id'] != null) {
      API().sp.write("userId", details['id']);
    }
    if (details['signup_platform'] != null) {
      API().sp.write("signupPlatform", details['signup_platform']);
    }
    evaluateProfileCompletion(userDetails: details);
    _applySearchRadiusFromPayload(details);
    SocketIoClass().syncSession();
    if (GroovkinEnvironment.current.allowsFirebase) {
      unawaited(FcmTokenManager.instance.onAuthenticated());
    }
  }

  void _applyBackendRoles(dynamic payload) {
    final data = parseMap(payload) ?? {};
    final details = parseMap(data['user_details']) ?? data;
    final active = parseString(details['active_role'] ?? data['active_role']);
    final mappedActive = storageRoleFromBackend(active);
    if (mappedActive != null) {
      API().sp.write('role', mappedActive);
    }
    final current =
        parseString(details['current_role'] ?? data['current_role']);
    final mappedCurrent = storageRoleFromBackend(current);
    if (mappedCurrent != null) {
      API().sp.write('currentRole', mappedCurrent);
    }
  }

  void _applySearchRadiusFromPayload(dynamic payload) {
    final data = parseMap(payload) ?? {};
    final profile = parseMap(data['profile']) ?? {};
    allowedSearchRadii = parseAllowedSearchRadii(
      data['allowed_search_radii_miles'] ??
          profile['allowed_search_radii_miles'] ??
          API().sp.read('allowedSearchRadii'),
    );
    searchRadiusMiles = sanitizeSearchRadius(
      data['search_radius_miles'] ??
          profile['search_radius_miles'] ??
          API().sp.read('searchRadiusMiles'),
      allowed: allowedSearchRadii,
    );
    API().sp.write('allowedSearchRadii', allowedSearchRadii);
    API().sp.write('searchRadiusMiles', searchRadiusMiles);
    if (Get.isRegistered<HomeController>()) {
      Get.find<HomeController>().syncSearchRadius(
        searchRadiusMiles,
        allowed: allowedSearchRadii,
        persist: false,
      );
    }
  }

  void _bindControllersFromAuthPayload(dynamic payload) {
    final data = parseMap(payload) ?? {};
    final details = parseMap(data['user_details']) ?? data;
    final profile = parseMap(details['profile']);
    if (!_isMissingProfileValue(details['name'])) {
      displayNameController.text = details['name'].toString();
    }
    if (!_isMissingProfileValue(details['email'])) {
      emailController.text = details['email'].toString();
    }
    _bindControllersFromProfileMap(profile);
  }

  void _bindControllersFromProfileMap(dynamic profile) {
    if (profile is! Map) return;
    if (!_isMissingProfileValue(profile["first_name"])) {
      firstNameController.text = profile["first_name"].toString();
    }
    if (!_isMissingProfileValue(profile["last_name"])) {
      lastNameController.text = profile["last_name"].toString();
    }
    if (!_isMissingProfileValue(profile["display_name"])) {
      displayNameController.text = profile["display_name"].toString();
    }
    if (!_isMissingProfileValue(profile["phone_number"])) {
      phoneNumController.text = profile["phone_number"].toString();
    }
    if (!_isMissingProfileValue(profile["birth_year"])) {
      dobController.text = profile["birth_year"].toString();
    }
    if (!_isMissingProfileValue(profile["about"])) {
      aboutController.text = profile["about"].toString();
    }
    if (!_isMissingProfileValue(profile["zip_code"] ?? profile["zip"])) {
      zipController.text = (profile["zip_code"] ?? profile["zip"]).toString();
    }
    if (!_isMissingProfileValue(profile["select_state"])) {
      stateController.text = profile["select_state"].toString();
    }
    if (!_isMissingProfileValue(profile["country"])) {
      countryController.text = profile["country"].toString();
    } else if (countryController.text.isEmpty) {
      countryController.text = "United States";
    }
    if (Get.isRegistered<LocationAvailabilityController>()) {
      Get.find<LocationAvailabilityController>().applySaved(
        countryName: countryController.text,
        stateName: stateController.text,
        postalCode: zipController.text,
        city: profile["city"]?.toString(),
        countryCode: profile["country_code"]?.toString(),
        stateCode: profile["state_code"]?.toString(),
      );
    }
  }

  Future<void> continueAfterSocialProfileSave() async {
    if (requiresProfileCompletion) {
      Get.offAllNamed(Routes.createProfile, arguments: {
        "socialType": API().sp.read("socialType"),
        "accessToken": API().sp.read("accessToken"),
        "isClear": false,
        "completeAfterSocial": true,
      });
      return;
    }
    if (API().sp.read("isUserCreated") == 0) {
      Get.offAllNamed(Routes.surveyLifeStyleScreen, arguments: {
        "update": false,
      });
      return;
    }
    selectUserIndexxx.value = 0;
    Get.offAllNamed(Routes.userBottomNavigationNav);
  }

  clearTextFields() async {
    imageBytes = null;
    firstNameController.clear();
    lastNameController.clear();
    emailController.clear();
    displayNameController.clear();
    dobController.clear();
    phoneNumController.clear();
    passwordController.clear();
    confirmPasswordController.clear();
    stateController.clear();
    countryController.clear();
    referralCodeController.clear();
    companyNameController.clear();
    zipController.clear();
    youtubeController.clear();
    twitterXController.clear();
    instagramController.clear();
    aboutController.clear();
    inviteCodeController.clear();
    attachRegistrationLocation = false;
  }

  /// todo create profile functionality

  String initialCountry = 'NG';
  final dobController = TextEditingController();

  ///Upload Profile Pic

  String? imageBytes;
  XFile? files;
  final ImagePicker _picker = ImagePicker();
  File? profileImage;
  RxBool imageLoaders = true.obs;

  /// Create-event banner size rules (portrait flyer 3:4).
  /// Minimum / maximum pixel bounds for the cropped banner.
  static const int eventBannerMinWidth = 600;
  static const int eventBannerMinHeight = 800;
  static const int eventBannerMaxWidth = 2400;
  static const int eventBannerMaxHeight = 3200;
  static const double eventBannerAspectRatio = 3 / 4;

  cameraImage(context, source, {String? type}) async {
    try {
      imageLoaders(false);
      final isEventBanner = type == 'event';
      files = await _picker.pickImage(
        source: source,
        imageQuality: isEventBanner ? 85 : 50,
        // Cap pick size at the max only — do not shrink below the minimum.
        maxWidth: isEventBanner ? eventBannerMaxWidth.toDouble() : null,
        maxHeight: isEventBanner ? eventBannerMaxHeight.toDouble() : null,
      );
      if (files == null) {
        imageLoaders(true);
        update();
        return;
      }

      if (isEventBanner) {
        final header = await readEventFileHeader(files!.path);
        final verdict = classifyEventFile(
          path: files!.path,
          mimeType: files!.mimeType,
          header: header,
          purpose: EventMediaPurpose.banner,
        );
        if (verdict.isVideo) {
          files = null;
          imageBytes = null;
          imageLoaders(true);
          update();
          bottomToast(text: eventVideoRejectedMessage);
          return;
        }
      }

      CroppedFile? file;
      if (isEventBanner) {
        final sourceError =
            await _eventBannerDimensionError(files!.path, forSource: true);
        if (sourceError != null) {
          bottomToast(text: sourceError);
          imageLoaders(true);
          update();
          return;
        }

        file = await ImageCropper().cropImage(
          sourcePath: files!.path,
          // Crop is locked to portrait flyer 3:4.
          aspectRatio: const CropAspectRatio(ratioX: 3, ratioY: 4),
          maxWidth: eventBannerMaxWidth,
          maxHeight: eventBannerMaxHeight,
          compressQuality: 85,
          uiSettings: [
            AndroidUiSettings(
              toolbarTitle: 'Crop banner (3:4)',
              lockAspectRatio: true,
              hideBottomControls: true,
              initAspectRatio: const _EventBannerAspectRatioPreset(),
              aspectRatioPresets: const [
                _EventBannerAspectRatioPreset(),
              ],
            ),
            IOSUiSettings(
              title: 'Crop banner (3:4)',
              aspectRatioLockEnabled: true,
              resetAspectRatioEnabled: false,
              aspectRatioPickerButtonHidden: true,
              aspectRatioLockDimensionSwapEnabled: false,
              minimumAspectRatio: eventBannerAspectRatio,
              aspectRatioPresets: const [
                _EventBannerAspectRatioPreset(),
              ],
            ),
          ],
        );
        if (file == null) {
          imageLoaders(true);
          update();
          return;
        }
        final cropError = await _eventBannerDimensionError(file.path);
        if (cropError != null) {
          bottomToast(text: cropError);
          imageLoaders(true);
          update();
          return;
        }
        await imageValidator(file.path);
      } else {
        file = await ImageCropper().cropImage(
          sourcePath: files!.path,
        );
        if (file != null) {
          imageBytes = file.path;
        } else {
          imageBytes = files!.path;
        }
        imageLoaders(true);
        update();
      }
    } catch (e) {
      imageLoaders(true);
      update();
      // BotToast.showText(text: e.toString());
    }
  }

  /// Validates banner dimensions + 3:4 crop. Returns an error, or null if OK.
  ///
  /// For [forSource], only checks that the image is large enough to crop a
  /// 600×800 portrait region. After crop, min/max and 3:4 are enforced.
  Future<String?> _eventBannerDimensionError(
    String path, {
    bool forSource = false,
  }) async {
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width;
      final height = frame.image.height;
      frame.image.dispose();

      if (width < eventBannerMinWidth || height < eventBannerMinHeight) {
        return forSource
            ? 'Banner too small. Choose an image at least $eventBannerMinWidth × $eventBannerMinHeight pixels (portrait flyer, 3:4).'
            : 'Invalid banner dimensions. Minimum is $eventBannerMinWidth × $eventBannerMinHeight pixels (portrait flyer, 3:4).';
      }
      if (!forSource &&
          (width > eventBannerMaxWidth || height > eventBannerMaxHeight)) {
        return 'Banner too large. Maximum is $eventBannerMaxWidth × $eventBannerMaxHeight pixels.';
      }
      if (!forSource && height > 0) {
        final ratio = width / height;
        // Allow a tiny decode/compress tolerance around exact 3:4.
        if ((ratio - eventBannerAspectRatio).abs() > 0.03) {
          return 'Crop must be 3:4 portrait flyer shape.';
        }
      }
      return null;
    } catch (_) {
      // If decode fails, let the backend validator decide.
      return null;
    }
  }

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> get profile
  ProfileModel? userData;
  RxBool getProfileLoader = true.obs;

  Future<void>? _profileInFlight;
  String? _profileInFlightUser;

  getProfile({userId, bool showLoader = true}) {
    final id = userId?.toString();
    if (_profileInFlight != null && _profileInFlightUser == id) {
      return _profileInFlight!;
    }
    final epoch = profileLoadGate.epoch;
    profileLoadGate.start(id);
    final future = _loadProfile(id, epoch, showLoader);
    _profileInFlight = future;
    _profileInFlightUser = id;
    return future.whenComplete(() {
      if (identical(_profileInFlight, future)) {
        _profileInFlight = null;
        _profileInFlightUser = null;
      }
    });
  }

  Future<void> _loadProfile(String? userId, int epoch, bool showLoader) async {
    getProfileLoader(false);
    try {
      final response = await API().getApi(
        url: "user-profile/$userId",
        isLoader: showLoader,
      );
      if (!profileLoadGate.accepts(epoch: epoch, userId: userId)) return;
      if (response != null && response.statusCode == 200) {
        userData = ProfileModel.fromJson(response.data);
        evaluateProfileCompletion(
          userDetails: response.data['data'],
          profile: response.data['data']?['profile'],
        );
        _applySearchRadiusFromPayload(response.data['data']);
      }
    } catch (_) {
      if (!profileLoadGate.accepts(epoch: epoch, userId: userId)) return;
    } finally {
      if (profileLoadGate.accepts(epoch: epoch, userId: userId)) {
        getProfileLoader(true);
        profileZipLoading = false;
        update();
      }
    }
  }

  imageValidator(String img) async {
    final formData =
        form.FormData.fromMap({"banner_image": multiPartingImage(img)});
    final response =
        await API().imagePostApi(formData, "validate-event-banner");
    if (response != null && response.statusCode == 200) {
      imageBytes = img;
    }
    imageLoaders(true);
    update();
  }

  profileDataBind({bool scrollToZip = false}) async {
    firstNameController.text = userData!.data!.profile!.firstName.toString();
    lastNameController.text = userData!.data!.profile!.lastName.toString();
    displayNameController.text = userData!.data!.name.toString();
    companyNameController.text =
        userData!.data!.profile!.companyName.toString();
    emailController.text = userData!.data!.email.toString();
    aboutController.text = userData?.data?.profile?.about ?? "";
    dobController.text = userData?.data?.profile?.birthYear ?? "";
    phoneNumController.text = userData!.data!.profile!.phoneNumber.toString();
    if (userData!.data!.profile!.selectState != null) {
      stateController.text = userData!.data!.profile!.selectState.toString();
    }
    if (userData!.data!.profile!.country != null) {
      countryController.text = userData!.data!.profile!.country.toString();
    }

    final zip = userData!.data!.profile!.zipCode;
    if (zip != null && zip.toString().trim().isNotEmpty) {
      zipController.text = zip.toString();
    }
    searchRadiusMiles = sanitizeSearchRadius(
      userData!.data!.searchRadiusMiles ??
          userData!.data!.profile!.searchRadiusMiles ??
          searchRadiusMiles,
      allowed: userData!.data!.allowedSearchRadiiMiles,
    );
    allowedSearchRadii = userData!.data!.allowedSearchRadiiMiles.isEmpty
        ? List<int>.from(kDefaultSearchRadiiMiles)
        : userData!.data!.allowedSearchRadiiMiles;
    if (userData!.data!.socialLink != null) {
      if (userData!.data!.socialLink!.instagram != null) {
        instagramController.text =
            userData!.data!.socialLink!.instagram.toString();
      }
      if (userData!.data!.socialLink!.twitter != null) {
        twitterXController.text =
            userData!.data!.socialLink!.twitter.toString();
      }
      if (userData!.data!.socialLink!.youtube != null) {
        youtubeController.text = userData!.data!.socialLink!.youtube.toString();
      }
    }

    Get.toNamed(
      Routes.profileScreen,
      arguments: scrollToZip ? {'scrollToZip': true} : null,
    );
  }

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> toDo create profile functionality

  final firstNameController = TextEditingController();
  final lastNameController = TextEditingController();
  final displayNameController = TextEditingController();
  final companyNameController = TextEditingController();
  final referralCodeController = TextEditingController();
  final phoneNumController = TextEditingController();
  final countryController = TextEditingController();
  final stateController = TextEditingController();
  String? numberAssign = "+1";

  createProfile({userId, bool continueOnboarding = false}) async {
    if (savingProfile.value) return;
    savingProfile(true);
    update();
    try {
      List imageList = [];
      if (imageBytes != null) {
        var a = multiPartingImage(imageBytes);
        imageList.add(a);
      }
      _syncLocationTextFields();
      final zip = normalizePostal(zipController.text);
      final existingZip = userData?.data?.profile?.zipCode?.toString().trim();
      final sendLocation = _profileLocationChanged();
      final payload = <String, dynamic>{
        "first_name": firstNameController.text,
        "last_name": lastNameController.text,
        "display_name": displayNameController.text,
        "phone_number": phoneNumController.text,
        "birth_year": dobController.text,
        "about": aboutController.text,
        if ((API().sp.read("role") == "eventManager") &&
            (companyNameController.text.isNotEmpty))
          "company_name": companyNameController.text,
        if (sendLocation) ..._profileLocationFields(),
        if (imageList.isNotEmpty) "image[]": imageList,
        if (instagramController.text.isNotEmpty)
          "instagram_link": instagramController.text,
        if (twitterXController.text.isNotEmpty)
          "twitter_link": twitterXController.text,
        if (youtubeController.text.isNotEmpty)
          "youtube_link": youtubeController.text,
        "search_radius_miles": searchRadiusMiles,
      };
      if (sendLocation &&
          (payload["zip_code"]?.toString().trim().isEmpty ?? true)) {
        if (zip.isNotEmpty) {
          payload["zip_code"] = zip;
        } else if (existingZip != null && existingZip.isNotEmpty) {
          payload["zip_code"] = existingZip;
        }
      }
      var formData = form.FormData.fromMap(payload);
      var response = await API().postApi(
        formData,
        "update-profile/$userId",
        suppressErrorToast: true,
      );
      if (response == null) return;
      if (response.statusCode == 200) {
        _persistAuthUser(response.data['data'] ?? response.data);
        await getProfile(userId: userId);
        if (Get.isRegistered<HomeController>()) {
          final home = Get.find<HomeController>();
          await home.syncSearchRadius(
            searchRadiusMiles,
            allowed: allowedSearchRadii,
            persist: false,
          );
          await home.invalidateRecommendations();
          await home.getEventNearByMe();
          await home.getTopRatedEvent();
        }
        if (continueOnboarding) {
          await continueAfterSocialProfileSave();
          return;
        }
        Get.back();
      } else {
        await _presentRequestFailure(response, returnToLocation: true);
      }
    } finally {
      savingProfile(false);
      update();
    }
  }

  Future<bool> persistSearchRadius(int miles) async {
    final previous = searchRadiusMiles;
    final sanitized = sanitizeSearchRadius(miles, allowed: allowedSearchRadii);
    final userId = API().sp.read("userId");
    if (userId == null) return false;
    final response = await API().postApi(
      form.FormData.fromMap({"search_radius_miles": sanitized}),
      "update-profile/$userId",
    );
    if (response != null && response.statusCode == 200) {
      _applySearchRadiusFromPayload(
          response.data['data'] ?? response.data['user_details']);
      API().sp.write('searchRadiusMiles', sanitized);
      return true;
    }
    searchRadiusMiles = previous;
    update();
    return false;
  }

  ///>>>>>>>>>>>>>>>>>>>>> edit profile

  // editProfile() async {
  //   var formData = form.FormData.fromMap({
  //     "firstName": firstNameController.text,
  //     "lastName": lastNameController.text,
  //     "UserName": displayNameController.text,
  //   });
  // }

  // Todo Logout
  Future<void> logout() async {
    NotificationService.instance.markNavigationNotReady(clearPending: true);
    if (GroovkinEnvironment.current.allowsFirebase) {
      await FcmTokenManager.instance.beforeLogout();
    }
    try {
      await API().postApi(
        {},
        "logout",
        showProgress: false,
        suppressErrorToast: true,
      ).timeout(const Duration(seconds: 5));
    } catch (_) {
      // Logout is local-first after best-effort server/token revocation. An
      // offline API must not retain the account on this device indefinitely.
    }
    try {
      await StripeConfigService().resetCustomer();
    } catch (_) {}
    SocketIoClass().disconnect();
    clearAuthenticatedProfile();
    discardRegistrationDraft();
    clearPendingSocial();
    await NativeBillingCoordinator.instance.clearSession();
    await API().sp.erase();
    await API().sp.write("intro", true);
    Get.offAllNamed(Routes.loginSelection);
  }

  /// Google sessions sign out of Google and Firebase only in production.
  /// Staging and mock return before either SDK.
  Future<void> signOutLinkedProviders() async {
    if (API().sp.read('socialType')?.toString() != 'google') return;
    if (AuthEnvironmentGuard.block('firebaseSignOut')) return;
    final platform = AuthPlatform.current;
    if (platform.onGoogleSignOut != null) {
      await platform.onGoogleSignOut!();
    } else {
      await GoogleSignIn.instance.signOut();
    }
    if (platform.onFirebaseSignOut != null) {
      await platform.onFirebaseSignOut!();
    } else {
      await firebase_auth.FirebaseAuth.instance.signOut();
    }
  }

  /// Settings logout. Email sessions keep the existing API logout.
  Future<void> logoutFromSettings() async {
    await signOutLinkedProviders();
    await logout();
    await logOutRevenuecat();
  }

  /// toDo create profile functionality

  /// todo survey functionality
  RxBool getLifeStyleLoader = true.obs;

  List<CategoryItem> musicGenre = [];
  SurveyModel? surveyData;

  getLifeStyle({
    surveyType,
    bool mygrookinHit = false,

    /// Create-event music genre step: never inherit registration/profile ticks.
    bool startEmptyForEvent = false,
  }) async {
    getLifeStyleLoader(false);
    var response =
        await API().getApi(url: "show-category-with-items?type=$surveyType");
    if (response.statusCode == 200) {
      clearLists();
      surveyData = SurveyModel.fromJson(response.data);

      if (mygrookinHit == true) {
        myGroovkinLifeStyle(myGroockingMusicListing);
        return;
      }

      final EventController eventController =
          Get.isRegistered<EventController>()
              ? Get.find<EventController>()
              : Get.put(EventController());

      final isEditingExistingEvent = eventController.isPersistedEventEdit;

      if (isEditingExistingEvent) {
        // Edit existing event: bind that event's genres (not EO profile).
        List musicGenreId = [];

        for (var action in eventController.eventDetail!.data!.musicGenre!) {
          for (var data in action.musicGenreItems ?? []) {
            if (data.selected == true) {
              musicGenreId.add(data.id);
            }
          }
        }
        for (var element in surveyData!.data!) {
          for (var ele in element.categoryItems!) {
            if (musicGenreId.contains(ele.id)) {
              element.showItems!.value = true;
              ele.selectedItem!.value = true;
              itemsList.add(ele);
            } else {
              ele.selectedItem!.value = false;
            }
          }
        }
      } else if (startEmptyForEvent) {
        // New event create: never inherit registration/profile ticks
        // (API may return selected:true from the EO profile).
        _clearSurveySelections();
      }
      if (mygrookinHit != true) {
        getLifeStyleLoader(true);
        update();
      }
    }
  }

  void _clearSurveySelections() {
    itemsList.clear();
    final surveys = surveyData?.data ?? [];
    for (final element in surveys) {
      for (final ele in element.categoryItems ?? []) {
        ele.selectedItem?.value = false;
      }
    }
  }

  var musicGenereIds = [];
  var musicGenereCategoryIds = [];

  myGroovkinLifeStyle(List<groovkin.MusicGenre> data) {
    musicGenereIds.clear();
    musicCategory.clear();
    musicGenereCategoryIds.clear();

    for (var action in data) {
      musicGenereIds.add(action.id);
      for (var actions in action.categoryItems!) {
        musicGenereCategoryIds.add(actions.id);
        musicCategory.add(actions);
      }
    }

    for (var action in surveyData!.data!) {
      musicGenereIds.contains(action.id)
          ? action.showItems!.value = true
          : action.showItems!.value = false;

      for (var actions in action.categoryItems!) {
        for (var data in musicCategory) {
          musicCategory.contains(data)
              ? data.selectedItem!.value = true
              : data.selectedItem!.value = false;
        }
        musicGenereCategoryIds.contains(actions.id)
            ? actions.selectedItem!.value = true
            : actions.selectedItem!.value = false;
      }
    }
    print(surveyData!.data);
    getLifeStyleLoader(true);
    update();
  }

  List<CategoryItem> itemsList = [];
  List catTemList = [];
  surveyAddFtn({CategoryItem? items, value, SurveyObject? surveyObj}) async {
    items!.selectedItem!.value = value;
    if (value == true) {
      itemsList.add(items);
    } else {
      itemsList.remove(items);
    }
    if (Get.isRegistered<EventController>()) {
      final eventController = Get.find<EventController>();
      if (eventController.eventDetail != null) {
        eventController.musicGenreChanged = true;
      }
    }
    update();
  }

  clearLists() async {
    itemsList.clear();
    catTemList.clear();
  }

  makeMethodHit({navigation}) async {
    if (savingSurvey.value) return;
    for (var element in itemsList) {
      if (catTemList.contains(element.categoryId)) {
      } else {
        catTemList.add(element.categoryId);
      }
    }
    await surveyPost(navigation: navigation);
  }

  surveyPost({navigation}) async {
    if (savingSurvey.value) return;
    savingSurvey(true);
    update();
    try {
      form.FormData data = form.FormData();
      int? indexVal = -1;
      for (var i = 0; i <= catTemList.length; i++) {
        if (i != catTemList.length) {
          data.fields.add(MapEntry(
              'categories[$i][category_id]', catTemList[i].toString()));
        }
      }
      for (var element in surveyData!.data!) {
        if (catTemList.contains(element.id)) {
          indexVal = indexVal! + 1;
        }
        for (var a = 0; a <= element.categoryItems!.length; a++) {
          if (a != element.categoryItems!.length) {
            if (element.categoryItems![a].selectedItem!.value == true) {
              data.fields.add(MapEntry('categories[$indexVal][item_ids][]',
                  element.categoryItems![a].id.toString()));
            }
          }
        }
      }

      var response = await API().postApi(data, "create-quick-survey");
      if (response.statusCode == 200) {
        if (Get.isRegistered<HomeController>()) {
          await Get.find<HomeController>().invalidateRecommendations();
          await Get.find<HomeController>().getEventNearByMe();
        }
        clearLists();
        if (navigation == "survey") {
          Get.offAllNamed(Routes.linkYourAccountSurveyScreen);
        } else {
          API().sp.write('isUserCreated', 1);
          Get.offAllNamed(Routes.userBottomNavigationNav);
        }
      }
    } finally {
      savingSurvey(false);
      update();
    }
  }

  /// todo survey functionality

  /// todo organizer flow have services

  RxBool getAllServiceLoader = true.obs;
  List<SurveyObject> serviceListing = [];
  List myGroovkinServiceListing = [];
  List<groovkin.HardwareProvided> myGroovkingHardwareListing = [];
  List<groovkin.MusicGenre> myGroockingMusicListing = [];
  List<SurveyObject> hardwareListing = [];
  List<SurveyObject> lifeStyleListing = [];

  getAllService({type, bool mygrookinHit = false}) async {
    getAllServiceLoader(false);
    final query = eventCreateCatalogQuery(
      type: type.toString(),
      eventId: Get.isRegistered<EventController>()
          ? Get.find<EventController>().eventDetail?.data?.id
          : null,
      isPersistedEdit: Get.isRegistered<EventController>() &&
          Get.find<EventController>().isPersistedEventEdit &&
          !mygrookinHit,
    );
    if (mygrookinHit) {
      query.remove('context');
      query.remove('event_id');
    }
    var response = await API().getApi(
      url: "show-event-with-sub-items",
      queryParameters: query,
    );
    if (response.statusCode == 200) {
      surveyData = SurveyModel.fromJson(response.data);
      if (type == "services") {
        serviceListing.clear();
        serviceList.clear();
        for (var element in surveyData!.data!) {
          serviceListing.add(element);
        }
        if (mygrookinHit == true) {
          myGroovkinListFtn(myGroovkinServiceListing);
        }
        final EventController eventController = Get.find();
        if (eventController.isPersistedEventEdit) {
          List serviceLista = [];
          for (var action in eventController.eventDetail!.data!.services!) {
            serviceLista.add(action.eventItemId);
          }
          for (var service in serviceListing) {
            if (serviceLista.contains(service.id)) {
              service.showItems!.value = true;
              serviceList.add(service);
            } else {
              service.showItems!.value = false;
            }
          }
        } else if (!mygrookinHit) {
          serviceList.clear();
          for (var service in serviceListing) {
            service.showItems!.value = false;
          }
        }
      } else if (type == "hardware_provided") {
        hardwareListing.clear();
        eventItemsList.clear();
        for (var element in surveyData!.data!) {
          hardwareListing.add(element);
        }
        if (mygrookinHit == true) {
          myGroovkinHardwareListFtn(myGroovkingHardwareListing);
          return;
        }

        final EventController eventController = Get.find();
        if (eventController.isPersistedEventEdit) {
          List<String> temp = [];
          for (var element
              in eventController.eventDetail!.data!.hardwareProvide!) {
            for (var data in element.hardwareItems!) {
              if (data.selected == true) {
                temp.add(data.id.toString());
              }
            }
          }
          for (var action in hardwareListing) {
            for (var items in action.categoryItems!) {
              if (temp.contains(items.id.toString())) {
                action.showItems!.value = true;
                items.selectedItem!.value = true;
                eventItemsList.add(items);
              } else {
                items.selectedItem!.value = false;
              }
            }
          }
        } else if (!mygrookinHit) {
          eventItemsList.clear();
          for (var action in hardwareListing) {
            action.showItems!.value = false;
            for (var items in action.categoryItems ?? []) {
              items.selectedItem?.value = false;
            }
          }
        }
      } else {
        lifeStyleItemsList.clear();
        lifeStyleListing.clear();
        for (var element in surveyData!.data!) {
          lifeStyleListing.add(element);
        }
        final EventController eventController = Get.find();
        if (eventController.isPersistedEventEdit) {
          List musicGenreId = [];
          for (var action in eventController.eventDetail!.data!.musicGenre!) {
            action.musicGenreItems!.map((data) => musicGenreId.add(data.id));
          }
          for (var element in surveyData!.data!) {
            for (var ele in element.categoryItems!) {
              if (musicGenreId.contains(ele.id)) {
                element.showItems!.value = true;
                ele.selectedItem!.value = true;
                itemsList.add(ele);
              } else {
                ele.selectedItem!.value = false;
              }
            }
          }
        }
      }

      if (mygrookinHit != true) {
        getAllServiceLoader(true);
        update();
      }
    }
  }

  // Todo MyGroovking List Hardware Data
  List hardwareListId = [];
  List hardwareCategoryId = [];

  List<groovkin.CategoryItem> hardwareCategory = [];
  List<groovkin.CategoryItem> musicCategory = [];

  void myGroovkinHardwareListFtn(List<groovkin.HardwareProvided> data) {
    // Clear previous lists
    hardwareListId.clear();
    hardwareCategoryId.clear();
    hardwareCategory.clear();

    for (var action in data) {
      hardwareListId.add(action.id);
      for (var actions in action.categoryItems) {
        hardwareCategoryId.add(actions.id);
        hardwareCategory.add(actions);
      }
    }

    for (var action in hardwareListing) {
      hardwareListId.contains(action.id)
          ? action.showItems!.value = true
          : action.showItems!.value = false;

      for (var actions in action.categoryItems!) {
        for (var data in hardwareCategory) {
          hardwareCategory.contains(data)
              ? data.selectedItem!.value = true
              : data.selectedItem!.value = false;
        }
        hardwareCategoryId.contains(actions.id)
            ? actions.selectedItem!.value = true
            : actions.selectedItem!.value = false;
      }
    }

    getAllServiceLoader(true);
    update();
  }

  // Todo MyGroovKin List Service Data
  List serviceLista = [];

  myGroovkinListFtn(List data) {
    serviceLista.clear();

    for (var action in data) {
      serviceLista.add(action.eventItemId);
    }

    for (var action in serviceListing) {
      serviceLista.contains(action.id)
          ? action.showItems!.value = true
          : action.showItems!.value = false;
    }
    getAllServiceLoader(true);
    update();
  }

  updateGroovkinService() async {
    form.FormData formData = form.FormData();

    for (var data in serviceLista) {
      formData.fields.add(MapEntry('service_id[]', data.toString()));
    }

    print(formData);

    var response = await API().postApi(formData, "edit-services");
    if (response.statusCode == 200) {}
  }

  Future<void> updateInsurance() async {
    form.FormData formData = form.FormData();
    formData.fields
        .add(MapEntry("is_insurance", insuranceVal.value.toString()));
    var response = await API().postApi(formData, "edit-insurance");
    if (response.statusCode == 200) {}
  }

  myGroovkingServiceToggleFuc(items) {
    items!.showItems!.value = !items.showItems!.value;
    if (items.showItems!.value == true) {
      serviceLista.add(items.id);
    } else {
      serviceLista.remove(items.id);
    }
    update();
  }

  List<SurveyObject> serviceList = [];
  serviceAddFtn({SurveyObject? items, value, SurveyObject? surveyObj}) async {
    items!.showItems!.value = !items.showItems!.value;
    if (items.showItems!.value == true) {
      serviceList.add(items);
    } else {
      serviceList.remove(items);
    }
    update();
  }

  ///organizer add hardware provided by you
  List<CategoryItem> eventItemsList = [];
  hardwareFunction(
      {SurveyObject? items, value, CategoryItem? serviceObj}) async {
    serviceObj!.selectedItem!.value = value;
    if (serviceObj.selectedItem!.value == true) {
      eventItemsList.add(serviceObj);
    } else {
      eventItemsList.remove(serviceObj);
    }
    update();
  }

  myGroovkingMusicGenerFunction(
      {CategoryItem? items, value, SurveyObject? surveyObj}) async {
    items!.selectedItem!.value = value;
    if (items.selectedItem!.value == true) {
      musicGenereCategoryIds.add(items.id);
      musicCategory.add(groovkin.CategoryItem(
        id: items.id!,
        name: items.name ?? "",
        type: items.type ?? "",
        createdAt: items.createdAt ?? "",
        updatedAt: items.updatedAt ?? "",
        categoryId: items.categoryId,
        eventId: items.eventId,
        selectedItem: RxBool(value),
      ));
    } else {
      musicGenereIds.remove(items.id);
      for (var data in musicCategory) {
        if (data.id == items.id) {
          data.selectedItem!.value = false;
        }
      }
      musicCategory.removeWhere((data) => data.id == items.id);
    }
    update();
  }

  // Future myGroovkinMusicGenreUpdate() async {
  //   form.FormData data = form.FormData();
  //   int? id = -1;
  //   int index = -1;
  //   for (var i = 0; i < musicCategory.length; i++) {
  //     if (i != musicCategory.length) {
  //       if (id != musicCategory[i].categoryId) {
  //         index += 1;
  //         data.fields.add(MapEntry('music_genre[$index][music_genre_id]',
  //             musicCategory[i].categoryId.toString()));
  //       }
  //     }
  //     if (musicCategory[i].selectedItem!.value == true) {
  //       id = musicCategory[i].categoryId;
  //       data.fields.add(MapEntry('music_genre[$index][music_genre_item_ids][]',
  //           musicCategory[i].id.toString()));
  //     }
  //   }
  //   print(data);
  //   final response = await API().postApi(data, "edit-music-genre");
  //   if (response.statusCode == 200) {}
  // }

  Future myGroovkinMusicGenreUpdate() async {
    form.FormData data = form.FormData();

    Map<int, List<groovkin.CategoryItem>> grouped = {};

    for (var item in musicCategory) {
      if (item.selectedItem?.value == true) {
        grouped.putIfAbsent(item.categoryId!, () => []);
        grouped[item.categoryId]!.add(item);
      }
    }

    int index = 0;

    grouped.forEach((categoryId, items) {
      data.fields.add(MapEntry(
          'music_genre[$index][music_genre_id]', categoryId.toString()));

      for (var item in items) {
        data.fields.add(MapEntry(
            'music_genre[$index][music_genre_item_ids][]', item.id.toString()));
      }
      index++;
    });

    print(data);
    final response = await API().postApi(data, "edit-music-genre");

    if (response.statusCode == 200) {}
  }

  myGroovkinhardwareFunction(
      {SurveyObject? items, value, CategoryItem? serviceObj}) async {
    serviceObj!.selectedItem!.value = value;
    if (serviceObj.selectedItem!.value == true) {
      hardwareCategoryId.add(serviceObj.id);
      hardwareCategory.add(
        groovkin.CategoryItem(
          categoryId: serviceObj.categoryId,
          selectedItem: RxBool(value),
          id: serviceObj.id!,
          name: serviceObj.name ?? "",
          type: serviceObj.type ?? "",
          eventId: serviceObj.eventId,
          createdAt: serviceObj.createdAt ?? "",
          updatedAt: serviceObj.updatedAt ?? "",
        ),
      );
    } else {
      hardwareCategoryId.remove(
          serviceObj.id); // Update `selectedItem` to `false` before removal

      for (var data in hardwareCategory) {
        if (data.id == serviceObj.id) {
          data.selectedItem!.value = false; // Set `selectedItem` to false
        }
      }
      hardwareCategory.removeWhere((data) => data.id == serviceObj.id);
    }
    update();
  }

  // Future updateGroovkinghardware() async {
  //   form.FormData data = form.FormData();
  //   int? id = -1;
  //   int index = -1;

  //   for (var i = 0; i < hardwareCategory.length; i++) {
  //     if (i != hardwareCategory.length) {
  //       if (id != hardwareCategory[i].eventId) {
  //         index += 1;
  //         data.fields.add(MapEntry('events[$index][event_id]',
  //             hardwareCategory[i].eventId.toString()));
  //       }
  //     }

  //     if (hardwareCategory[i].selectedItem!.value == true) {
  //       id = hardwareCategory[i].eventId;
  //       data.fields.add(MapEntry(
  //           'events[$index][item_ids][]', hardwareCategory[i].id.toString()));
  //     }
  //   }

  //   print(data);

  //   final response = await API().postApi(data, "edit-hardware-provides");

  //   if (response.statusCode == 200) {}
  // }

  Future updateGroovkinghardware() async {
    form.FormData data = form.FormData();

    // Group by eventId
    Map<int, List<groovkin.CategoryItem>> grouped = {};

    for (var item in hardwareCategory) {
      if (item.selectedItem?.value == true) {
        grouped.putIfAbsent(item.eventId!, () => []);
        grouped[item.eventId]!.add(item);
      }
    }

    int index = 0;
    grouped.forEach((eventId, items) {
      // add event_id once
      data.fields.add(MapEntry('events[$index][event_id]', eventId.toString()));

      // add all item_ids under same index
      for (var item in items) {
        data.fields.add(
          MapEntry('events[$index][item_ids][]', item.id.toString()),
        );
      }
      index++;
    });

    print(data.fields);

    final response = await API().postApi(data, "edit-hardware-provides");

    if (response.statusCode == 200) {
      print("Hardware updated ✅");
    }
  }

  ///organizer add life style provided by you
  List<CategoryItem> lifeStyleItemsList = [];
  lifeStyleFunction(
      {SurveyObject? items, value, CategoryItem? serviceObj}) async {
    serviceObj!.selectedItem!.value = value;
    if (serviceObj.selectedItem!.value == true) {
      lifeStyleItemsList.add(serviceObj);
    } else {
      lifeStyleItemsList.remove(serviceObj);
    }
    update();
  }

  RxInt insuranceVal = 0.obs;

  createEvent() async {
    form.FormData data = form.FormData();
    List<CategoryItem> serviceListPosted = [];
    List<CategoryItem> serviceListPostedd = [];
    serviceListPosted.addAll(eventItemsList);
    serviceListPostedd.addAll(itemsList);
    int? indexVal = -1;
    for (var i = 0; i <= serviceList.length; i++) {
      if (i != serviceList.length) {
        data.fields
            .add(MapEntry('service_id[$i]', serviceList[i].id.toString()));
      }
    }

    // int? indexVals = -1;
    // print(eventItemsList.length);
    // for (var i = 0; i <= eventItemsList.length; i++) {
    //   if (i != eventItemsList.length) {
    //     indexVals = indexVals! + 1;
    //     if (eventItemsList[i].selectedItem!.value == true) {
    //       data.fields.add(MapEntry(
    //           'events[$indexVals][item_ids]', eventItemsList[i].id.toString()));
    //     }
    //   }
    // }
    //
    // int? itemIndex = -1;
    // for (var i = 0; i < itemsList.length; i++) {
    //   if (i != itemsList.length) {
    //     itemIndex = itemIndex! + 1;
    //     if (itemsList[i].selectedItem!.value == true) {
    //       data.fields.add(MapEntry(
    //           "music_genre[$itemIndex][${itemsList[i].id}]",
    //           itemsList[i].id.toString()));
    //     }
    //   }
    // }

    data.fields.add(MapEntry('is_insurance', insuranceVal.value.toString()));

    int? iiid = -1;
    for (var a = 0; a <= serviceListPosted.length; a++) {
      if (a != serviceListPosted.length) {
        if (iiid != serviceListPosted[a].eventId) {
          indexVal = indexVal! + 1;
          data.fields.add(MapEntry('events[$indexVal][event_id]',
              serviceListPosted[a].eventId.toString()));
        }
        if (serviceListPosted[a].selectedItem!.value == true) {
          iiid = serviceListPosted[a].eventId;
          data.fields.add(MapEntry('events[$indexVal][item_ids][]',
              serviceListPosted[a].id.toString()));
        }
      }
    }

    int? indexVal2 = -1;
    int? iiidd = -1;
    for (var a = 0; a <= serviceListPostedd.length; a++) {
      if (a != serviceListPostedd.length) {
        if (iiidd != serviceListPostedd[a].categoryId) {
          indexVal2 = indexVal2! + 1;
          data.fields.add(MapEntry('music_genre[$indexVal2][music_genre_id]',
              serviceListPostedd[a].categoryId.toString()));
        }
        if (serviceListPostedd[a].selectedItem!.value == true) {
          iiidd = serviceListPostedd[a].categoryId;
          data.fields.add(MapEntry(
              'music_genre[$indexVal2][music_genre_item_ids][]',
              serviceListPostedd[a].id.toString()));
        }
      }
    }

    // print(data);

    var response = await API().postApi(data, "add-event");
    if (response.statusCode == 200) {
      bottomToast(text: response.data['message']);
      API().sp.write("isEventCreated", 1);
      selectIndexxx.value = 0;
      Get.offAllNamed(
        Routes.bottomNavigationView,
        arguments: {"indexValue": 0},
      );
    }
  }

  // todo organizer flow have services

// todo get current location

  geo.Position? position;

  Future<void> getCurrentLocation([bool getZipCode = false]) async {
    bool serviceEnabled = await geo.Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      await AppSettings.openAppSettings(type: AppSettingsType.location);
      return;
    }

    geo.LocationPermission permission = await geo.Geolocator.checkPermission();

    if (permission == geo.LocationPermission.denied) {
      permission = await geo.Geolocator.requestPermission();
      if (permission == geo.LocationPermission.denied) {
        print("Location permission denied");
        return;
      }
    }

    if (permission == geo.LocationPermission.deniedForever) {
      await AppSettings.openAppSettings(type: AppSettingsType.location);
      return;
    } // If we reach here, we have permission

    geo.Position position = await geo.Geolocator.getCurrentPosition(
      locationSettings: const geo.LocationSettings(
        accuracy: geo.LocationAccuracy.high,
      ),
    );

    this.position = position;
    update();
  }

  // todo Change Role
  ChangeRole? changeRole;
  RxBool switchProfileLoader = false.obs;

  bool canSwitchToRole(ChangeRole changeRole) {
    final origin = API().sp.read("currentRole");
    if (origin == "eventOrganizer") {
      return changeRole == ChangeRole.user ||
          changeRole == ChangeRole.organizer;
    }
    if (origin == "eventManager") {
      return changeRole == ChangeRole.user || changeRole == ChangeRole.manager;
    }
    return false;
  }

  changeRoles(ChangeRole changeRole) async {
    if (!canSwitchToRole(changeRole)) {
      return;
    }
    this.changeRole = changeRole;
    switchProfile();
    update();
  }

  String checkUserRole(ChangeRole changeRole) {
    switch (changeRole) {
      case ChangeRole.user:
        return "user";
      case ChangeRole.manager:
        return "venue_manager";
      case ChangeRole.organizer:
        return "event_owner";
    }
  }

  bool switchProfileLoading = false;

  setSwitchProfileLoading(bool loading) {
    switchProfileLoading = loading;
    update();
  }

  switchProfile() async {
    String userType = checkUserRole(changeRole!);
    print(userType);
    setSwitchProfileLoading(true);
    log("user role :: ${userType}");
    dynamic dd = {
      "role": userType,
    };

    var formData = form.FormData.fromMap(dd);

    final response = await API().postApi(formData, "switch-profile");
    if (response.statusCode == 200) {
      clearCachedOrganizerAnalytics();
      _clearLegacyAnalyticsModels();
      inviteCodeController.clear();
      final data = SwitchProfile.fromJson(response.data);
      if (data.data?.token != null) {
        API().sp.write("token", data.data!.token);
      }
      if (data.data?.profile?.userId != null) {
        API().sp.write("userId", data.data!.profile!.userId);
      }
      if (GroovkinEnvironment.current.allowsFirebase) {
        unawaited(FcmTokenManager.instance.onAuthenticated());
      }
      SocketIoClass().syncSession();
      _applyBackendRoles(response.data['data']);
      if (parseString(data.data?.activeRole) == null) {
        final fallback = storageRoleFromBackend(userType);
        if (fallback != null) API().sp.write('role', fallback);
      }
      await NativeBillingCoordinator.instance.syncFromStoredSession();
      final appliedRole =
          API().sp.read("role") ?? storageRoleFromBackend(userType);
      String userTypeInital = appliedRole ?? userType;
      if (appliedRole == "eventOrganizer") {
        if (data.data!.isEventCreated == 0) {
          Get.offAllNamed(Routes.welComeScreen, arguments: {
            "userType": userTypeInital,
          });
        } else {
          selectIndexxx.value = 0;
          Get.offAllNamed(Routes.bottomNavigationView);
        }
      } else if (appliedRole == "eventManager") {
        selectIndexxx.value = 0;
        Get.offAllNamed(Routes.bottomNavigationView);
      } else {
        if (data.data!.isUserCreated == 0) {
          Get.offAllNamed(Routes.welComeScreen, arguments: {
            "userType": userTypeInital,
          });
        } else {
          selectUserIndexxx.value = 0;
          Get.offAllNamed(Routes.userBottomNavigationNav);
        }
      }
    }
    setSwitchProfileLoading(false);
  }

  // Todo Delete Account

  deleteAccount() async {
    int userId = await API().sp.read("userId");
    NotificationService.instance.markNavigationNotReady(clearPending: true);
    if (GroovkinEnvironment.current.allowsFirebase) {
      await FcmTokenManager.instance.beforeLogout();
    }
    final response = await API().postApi({}, "delete-account/$userId");
    if (response.statusCode == 200) {
      SocketIoClass().disconnect();
      clearAuthenticatedProfile();
      discardRegistrationDraft();
      clearPendingSocial();
      await API().sp.erase();
      await NativeBillingCoordinator.instance.clearSession();
      await API().sp.write("intro", true);
      Get.offAllNamed(Routes.loginScreen);
    } else {
      NotificationService.instance.markNavigationReady();
      if (GroovkinEnvironment.current.allowsFirebase) {
        unawaited(FcmTokenManager.instance.onAuthenticated());
      }
    }
  }

  // Todo Report

  Future reportAccount(
      {required String type, required int sourceId, String? message}) async {
    try {
      var formData = form.FormData.fromMap({
        "type": type,
        "source_id": sourceId,
        if (message != null) "reason": message,
      });
      final response = await API().postApi(formData, "report");
      if (response.statusCode == 200) {
        BotToast.showText(
          text: "Report has been Send",
          contentColor: Colors.black,
        );
      }
    } catch (e) {
      print(e);
    }
  }

  InviteUiState inviteUiState = InviteUiState.idle;
  InviteRecord? lastCreatedInvite;
  String? inviteError;
  String selectedInviteType = kInviteTypeRegularUser;
  final regularUserInviteEmailController = TextEditingController();
  final venueManagerInviteEmailController = TextEditingController();
  List<InviteRecord> inviteHistory = [];

  void selectInviteType(String type) {
    selectedInviteType = type;
    inviteUiState = InviteUiState.idle;
    inviteError = null;
    update();
  }

  void resetInviteUi() {
    inviteUiState = InviteUiState.idle;
    lastCreatedInvite = null;
    inviteError = null;
    regularUserInviteEmailController.clear();
    venueManagerInviteEmailController.clear();
    inviteHistory.clear();
    selectedInviteType = kInviteTypeRegularUser;
    update();
  }

  Future<void> loadInviteHistory() async {
    final response = await API().getApi(url: "invites", isLoader: false);
    if (isBackendSuccess(response)) {
      inviteHistory = parseInviteList(response.data);
    }
    update();
  }

  Future<void> createRegularUserInvite({String? email}) async {
    await _createInvite(
      url: "invites/regular-user",
      body: {
        if ((email ?? regularUserInviteEmailController.text).trim().isNotEmpty)
          "email": (email ?? regularUserInviteEmailController.text).trim(),
      },
    );
  }

  Future<void> createVenueManagerInvite({String? email}) async {
    final value = (email ?? venueManagerInviteEmailController.text).trim();
    if (value.isEmpty) {
      inviteUiState = InviteUiState.failure;
      inviteError = messageForErrorCode('invite_email_required');
      BotToast.showText(text: inviteError!);
      update();
      return;
    }
    await _createInvite(
      url: "invites/venue-manager",
      body: {"email": value},
    );
  }

  Future<void> _createInvite({
    required String url,
    required Map<String, dynamic> body,
  }) async {
    inviteUiState = InviteUiState.loading;
    inviteError = null;
    update();
    final response = await API().postApi(body, url);
    if (isBackendSuccess(response)) {
      lastCreatedInvite = parseInviteRecord(response.data);
      inviteUiState = InviteUiState.success;
      await loadInviteHistory();
    } else {
      lastCreatedInvite = null;
      inviteUiState = InviteUiState.failure;
      inviteError = backendErrorMessage(response);
    }
    update();
  }

  /// following and unfollow
  RxBool getAllUnfollowingLoader = true.obs;
  AllUnFollowUserModel? allUnFollower;
  bool getAllUnfollowingWait = false;
  TextEditingController allFollowUserController = TextEditingController();

  getAllUnfollowing({nextUrl}) async {
    getAllUnfollowingLoader(false);
    var response = await API()
        .getApi(url: "nonfollowed", fullUrl: nextUrl, queryParameters: {
      "search": allFollowUserController.text,
    });

    if (response.statusCode == 200) {
      if (nextUrl == null) {
        allUnFollower = AllUnFollowUserModel.fromJson(response.data);
        getAllUnfollowingWait = false;
      } else {
        allUnFollower!.data!.data!
            .addAll(AllUnFollowUserModel.fromJson(response.data).data!.data!);
        allUnFollower!.data!.nextPageUrl =
            AllUnFollowUserModel.fromJson(response.data).data!.nextPageUrl;
        getAllUnfollowingWait = false;
      }
      getAllUnfollowingLoader(true);
      update();
    }
  }

  ///follow user
  RxBool followingLoader = true.obs;
  followUser(
      {User? userData,
      bool fromAllUser = true,
      bool fromRequestEvent = false,
      EventsListModel? eventListModel}) async {
    followingLoader(false);
    var formData = form.FormData.fromMap({
      "follower_id": userData!.id,
      "type": userData.role ?? userData.roles!.first,
    });
    var response = await API().postApi(formData, "follow");
    if (response.statusCode == 200) {
      if (fromAllUser == true) {
        allUnFollower!.data!.data!.remove(userData);
      } else {
        if (fromRequestEvent && eventListModel != null) {
          for (var event in eventListModel.data!.data) {
            if (event.user?.id == userData.id) {
              event.user!.following = Following(
                id: -12,
                userId: -2,
                followerId: -12,
                type: "",
                status: "",
                createdAt: "",
                updatedAt: "",
              );
            }
          }
        } else {
          userData.following = Following(
            id: -12,
            userId: -2,
            followerId: -12,
            type: "",
            status: "",
            createdAt: "",
            updatedAt: "",
          );
        }
      }
      followingLoader(true);
      update();
      if (Get.isRegistered<HomeController>()) {
        await Get.find<HomeController>().invalidateRecommendations();
      }
    }
  }

  /// >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> unfollow
  unfollow(
      {User? userData,
      bool fromAllUser = true,
      bool fromRequestEvent = false,
      EventsListModel? eventListModel}) async {
    followingLoader(false);
    var formData = form.FormData.fromMap({"follower_id": userData!.id});
    var response = await API().postApi(formData, "unfollow");
    if (response.statusCode == 200) {
      if (fromAllUser == true) {
        allUnFollower!.data!.data!.remove(userData);
      } else {
        if (fromRequestEvent && eventListModel != null) {
          for (var event in eventListModel.data!.data) {
            if (event.user!.id == userData.id) {
              event.user!.following = null;
            }
          }
        } else {
          userData.following = null;
        }
      }
      followingLoader(true);
      update();
      if (Get.isRegistered<HomeController>()) {
        await Get.find<HomeController>().invalidateRecommendations();
      }
    }
  }

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> get all follower
  RxBool getAllFollowersLoader = true.obs;
  getAllFollowers({type}) async {
    getAllFollowersLoader(false);
    var response = await API().getApi(url: "followers?type=$type");
    if (response.statusCode == 200) {
      getAllFollowersLoader(true);
    }
  }

  ///>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> get all followings
  bool getAllFollowersWait = false;
  getAllFollowings({nextUrl, userType, apiHit = "Followings"}) async {
    if (nextUrl == null) {
      getAllUnfollowingLoader(false);
    } else {
      nextUrl = "$nextUrl&type=$userType";
    }
    var response = apiHit == "Followings"
        ? await API().getApi(
            url: "followings?type=$userType",
            fullUrl: nextUrl,
            isLoader: nextUrl != null ? false : true)
        : await API().getApi(
            url: "followers?type=$userType",
            fullUrl: nextUrl,
            isLoader: nextUrl != null ? false : true);
    if (response.statusCode == 200) {
      if (nextUrl == null) {
        allUnFollower = AllUnFollowUserModel.fromJson(response.data);
        getAllFollowersWait = false;
      } else {
        allUnFollower!.data!.data!
            .addAll(AllUnFollowUserModel.fromJson(response.data).data!.data!);
        allUnFollower!.data!.nextPageUrl =
            AllUnFollowUserModel.fromJson(response.data).data!.nextPageUrl;
        getAllFollowersWait = false;
      }
      getAllUnfollowingLoader(true);
      update();
    }
  }

  // Todo Get Notificaion
  RxInt page = 1.obs;
  RxBool isNotificationLoading = false.obs;
  bool notificationWait = false;

  changePage(int pageNumber) {
    page.value = pageNumber;
  }

  NotificationModel? notificationModel;

  Future<dynamic> getAllNotification(
      {fullUrl, String url = 'notifications', bool silent = false}) async {
    if (!silent) isNotificationLoading.value = true;
    final response = await API().getApi(
      url: "notifications",
      fullUrl: fullUrl,
      isLoader: silent ? false : true,
    );
    if (response.statusCode == 200) {
      if (fullUrl == null) {
        notificationModel = NotificationModel.fromJson(response.data);
      } else {
        notificationModel!.data!.datas!
            .addAll(NotificationModel.fromJson(response.data).data!.datas!);
        notificationModel!.data!.nextPageUrl =
            NotificationModel.fromJson(response.data).data!.nextPageUrl;
        notificationWait = false;
      }
    }
    if (!silent) isNotificationLoading.value = false;
    update();
  }

  // Todo Verify Email After Sign Up

  String? otpVerifyController;

  setOtpController(String otp) {
    otpVerifyController = otp;
    update();
  }

  Future<dynamic> verifyEmail() async {
    if ((otpVerifyController?.length ?? 0) < 4) {
      BotToast.showText(text: "Invalid Otp!");
      return;
    }
  }

  Future<String?> _googleAccessToken(GoogleSignInAccount account) async {
    final authorization = await account.authorizationClient
            .authorizationForScopes(googleSignInScopes) ??
        await account.authorizationClient.authorizeScopes(googleSignInScopes);
    return authorization.accessToken;
  }

  String _googleSignInErrorMessage(GoogleSignInException error) {
    return switch (error.code) {
      GoogleSignInExceptionCode.canceled => 'Sign in canceled',
      GoogleSignInExceptionCode.clientConfigurationError =>
        'Google Sign-In is misconfigured. Check Firebase OAuth settings.',
      _ => error.description ?? 'Google Sign-In failed (${error.code})',
    };
  }

  // Todo Social Sign IN
  Future<dynamic> googleSignIn() async {
    if (googleAuthBusy || _signupInFlight) return null;
    if (AuthEnvironmentGuard.block('google')) {
      BotToast.showText(text: unavailableInTestEnvironment);
      return null;
    }
    final onGoogle = AuthPlatform.current.onGoogle;
    if (onGoogle != null) {
      await onGoogle();
      return null;
    }
    googleAuthBusy = true;
    try {
      EasyLoading.show();

      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        BotToast.showText(text: 'Google Sign-In is not supported here.');
        return null;
      }

      GoogleSignInAccount googleSignInAccount;
      try {
        googleSignInAccount = await GoogleSignIn.instance.authenticate(
          scopeHint: googleSignInScopes,
        );
      } on GoogleSignInException catch (error) {
        if (error.code != GoogleSignInExceptionCode.canceled) {
          BotToast.showText(text: _googleSignInErrorMessage(error));
        }
        return null;
      }

      final GoogleSignInAuthentication googleSignInAuthentication =
          googleSignInAccount.authentication;
      final idToken = googleSignInAuthentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        BotToast.showText(text: 'Google Sign-In failed: missing ID token.');
        return null;
      }

      final accessToken = await _googleAccessToken(googleSignInAccount);
      final platformToken = accessToken ?? idToken;

      final credential = firebase_auth.GoogleAuthProvider.credential(
        accessToken: accessToken,
        idToken: idToken,
      );

      final firebase_auth.UserCredential userCredential = await firebase_auth
          .FirebaseAuth.instance
          .signInWithCredential(credential);

      if (userCredential.user != null) {
        if (userCredential.user!.displayName.toString().contains(" ")) {
          firstNameController.text =
              userCredential.user!.displayName.toString().split(" ")[0];
          lastNameController.text =
              userCredential.user!.displayName.toString().split(" ")[1];
        } else {
          firstNameController.text =
              userCredential.user!.displayName.toString();
        }
        emailController.text =
            userCredential.user!.email ?? googleSignInAccount.email;
        displayNameController.text = userCredential.user!.displayName ??
            googleSignInAccount.displayName ??
            '';
        API().sp.write("emailSocial", userCredential.user!.email ?? "");
        API().sp.write("nameSocial", userCredential.user!.displayName ?? "");
        pendingSocial.hold('google', platformToken);
        update();

        await firebase_auth.FirebaseAuth.instance.signOut();
        await GoogleSignIn.instance.signOut();
        final registrationRole = attachRegistrationLocation
            ? (activeSignupRole ?? API().sp.read('role')?.toString())
            : null;
        if (!attachRegistrationLocation) {
          activeSignupRole = null;
        }
        await sigUp(
          Get.context,
          signUpPlatform: "google",
          platformId: platformToken,
          role: registrationRole,
        );
      }
    } catch (e, stackTrace) {
      log('googleSignIn failed', stackTrace: stackTrace);
      BotToast.showText(text: 'Google Sign-In failed. Please try again.');
    } finally {
      googleAuthBusy = false;
      EasyLoading.dismiss();
    }
    return null;
  }

  void selectPendingSignupRole(String storageRole) {
    activeSignupRole = storageRole;
    API().sp.write('role', storageRole);
    API().sp.write('currentRole', storageRole);
    update();
  }

  Future<void> completePendingGoogleRegistration(BuildContext context) async {
    if (googleAuthBusy || _signupInFlight) return;
    googleAuthBusy = true;
    try {
      if (!pendingSocial.isHeld || pendingSocial.platform != 'google') {
        BotToast.showText(
          text: 'Google sign-in expired. Please continue with Google again.',
        );
        cancelGoogleOnboarding();
        return;
      }
      if (activeSignupRole == null) {
        BotToast.showText(text: 'Select an account type.');
        return;
      }
      API().sp.write('role', activeSignupRole);
      API().sp.write('currentRole', activeSignupRole);
      final allowed = await prepareRegistrationLocation(context);
      if (!allowed || !context.mounted) return;
      final isUser = activeSignupRole == 'User';
      final hasInvite = inviteCodeController.text.trim().isNotEmpty;
      if (!isUser || hasInvite) {
        final valid = await validateInviteCode(required: !isUser);
        if (!valid) return;
      }
      await sigUp(
        context,
        signUpPlatform: 'google',
        platformId: pendingSocial.token,
        role: activeSignupRole,
      );
    } finally {
      googleAuthBusy = false;
    }
  }

  void cancelGoogleOnboarding() {
    clearPendingSocial();
    attachRegistrationLocation = false;
    _registrationGate = null;
    Get.offAllNamed(Routes.loginScreen);
  }

  // Todo Facebook Sign In
  Future<void> loginWithFacebook() async {
    if (AuthEnvironmentGuard.block('facebook')) {
      BotToast.showText(text: unavailableInTestEnvironment);
      return;
    }
    final onFacebook = AuthPlatform.current.onFacebook;
    if (onFacebook != null) {
      await onFacebook();
      return;
    }
    try {
      final LoginResult loginResult = await FacebookAuth.instance.login(
        permissions: [
          'email',
          'public_profile',
        ],
      );

      if (loginResult.status == LoginStatus.success) {
        final AccessToken? accessToken = loginResult.accessToken;
        if (accessToken != null) {
          final validCredential = firebase_auth.FacebookAuthProvider.credential(
              accessToken.tokenString);

          final firebase_auth.UserCredential userCredential =
              await firebase_auth.FirebaseAuth.instance
                  .signInWithCredential(validCredential);

          final firebase_auth.User? user = userCredential.user;

          if (user != null) {
            if (userCredential.user!.displayName.toString().contains(" ")) {
              firstNameController.text =
                  userCredential.user!.displayName.toString().split(" ")[0];
              lastNameController.text =
                  userCredential.user!.displayName.toString().split(" ")[1];
            } else {
              firstNameController.text =
                  userCredential.user!.displayName.toString();
            }
            emailController.text = userCredential.user!.email!;
            displayNameController.text = userCredential.user!.displayName!;
            API().sp.write("emailSocial", userCredential.user!.email!);
            // API().sp.write("nameSocial", userCredential.user!.displayName!);
            API()
                .sp
                .write("accessToken", userCredential.credential!.accessToken);

            // Get.toNamed(Routes.createProfile, arguments: {
            //   "socialType": "facebook",
            //   "accessToken": API().sp.read("accessToken"),
            //   "isClear": false,
            // });

            sigUp(
              Get.context,
              signUpPlatform: "facebook",
              platformId: userCredential.credential!.accessToken,
            );
          }
        }
      }
    } catch (e) {
      print("Error $e");
    }
  }

  // Todo Apple Sign In
  Future<dynamic> appleSignIn() async {
    if (AuthEnvironmentGuard.block('apple')) {
      BotToast.showText(text: unavailableInTestEnvironment);
      return null;
    }
    final onApple = AuthPlatform.current.onApple;
    if (onApple != null) {
      await onApple();
      return null;
    }
    try {
      EasyLoading.show();

      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
      );

      final firebase_auth.OAuthCredential authCredential =
          firebase_auth.OAuthProvider("apple.com").credential(
        accessToken: credential.authorizationCode,
        idToken: credential.identityToken,
      );

      final firebase_auth.UserCredential userCredential = await firebase_auth
          .FirebaseAuth.instance
          .signInWithCredential(authCredential);

      if (userCredential.user != null) {
        emailController.text = userCredential.user!.email!;
        API().sp.write("emailSocial", userCredential.user!.email!);
        // API().sp.write("nameSocial", userCredential.user!.displayName!);
        API().sp.write("accessToken", userCredential.credential!.accessToken);

        // Get.toNamed(Routes.createProfile, arguments: {
        //   "socialType": "apple",
        //   "accessToken": API().sp.read("accessToken"),
        // });

        sigUp(Get.context,
            signUpPlatform: "apple",
            platformId: userCredential.credential!.accessToken);
      }
    } catch (e) {
      EasyLoading.dismiss();
    } finally {
      EasyLoading.dismiss();
    }
    // userCredential.credential
  }

  /// Spotify & ITUNES Genre API
  // SpotifyMusicGenre? spotifyMusicGenre;
  // RxBool isSpotify = false.obs;
  // Future<dynamic> getSpotifyMusicGenreAPI() async {
  //   isSpotify(true);
  //   final response = await API().getApi(
  //       fullUrl:
  //           "https://itunes.apple.com/search?term=music&entity=album&limit=1000");
  //   if (response.statusCode == 200) {
  //     spotifyMusicGenre = SpotifyMusicGenre.fromJson(jsonDecode(response.data));
  //     isSpotify(false);
  //     update();
  //   }
  //   isSpotify(false);
  //   update();
  // }

  // Get Spotify Artist Genre
  SpotifyArtistGenreModel? spotifyArtistGenreModel;
  RxBool isArtistLoading = false.obs;

  set setIsArtistLoading(bool loading) {
    isArtistLoading.value = loading;
    update();
  }

  List<dynamic> filteredGenres = [];

  Future<dynamic> getSpotifyArtistGenre() async {
    setIsArtistLoading = true;
    try {
      final response = await API().getApi(
        fullUrl: "https://api.spotify.com/v1/me/top/artists",
        isFromSpotify: true,
      );

      if (response.statusCode == 200) {
        spotifyArtistGenreModel =
            SpotifyArtistGenreModel.fromJson(response.data);
        if (spotifyArtistGenreModel!.items!.isNotEmpty) {
          filteredGenres.clear();
          final Set<String> seenGenres = {};
          for (var item in spotifyArtistGenreModel!.items!) {
            for (var genre in item.genres!) {
              if (!seenGenres.contains(genre)) {
                seenGenres.add(genre);
                filteredGenres.add({
                  'name': genre,
                  'selected': false.obs, // make it observable
                });
              }
            }
          }
          update();
        }
      }
    } catch (e) {
      rethrow;
    } finally {
      setIsArtistLoading = false;
    }
  }

  RxBool addArtistLoading = false.obs;
  set setAddArtistLoading(bool loading) {
    addArtistLoading.value = loading;
    update();
  }

  Future<dynamic> addSpotifyArtistGenre() async {
    try {
      setAddArtistLoading = true;
      final formData = form.FormData();
      for (var genre in filteredGenres) {
        if (genre['selected'].value == true) {
          formData.fields.add(MapEntry('music_genre[]', genre['name']));
        }
      }

      formData.fields.add(const MapEntry("type", "spotify"));
      final response = await API().postApi(formData, "add-music-genre");
      if (response.statusCode == 200) {
        Get.offAllNamed(
          Routes.userBottomNavigationNav,
          // arguments: {
          //   "indexValue": 0
          // }
        );
        BotToast.showText(
          text: "Genre Add Succesfully!",
          contentColor: Colors.black,
        );
      }
    } catch (e) {
      rethrow;
    }
  }

  get_specific.GetSpecificArtistGenre? getSpecificArtistGenreModel;
  RxBool isSpecificArtistLoading = false.obs;

  set setSpecificArtistLoading(bool loading) {
    isSpecificArtistLoading.value = loading;
    update();
  }

  Future<dynamic> getSpecificArtistGenre({fullUrl}) async {
    setSpecificArtistLoading = true;

    try {
      final resposne = await API()
          .getApi(url: "get-music-genre", fullUrl: fullUrl, queryParameters: {
        "type": "spotify",
      });

      if (resposne.statusCode == 200) {
        if (fullUrl == null) {
          getSpecificArtistGenreModel =
              get_specific.GetSpecificArtistGenre.fromJson(resposne.data);
        } else {
          getSpecificArtistGenreModel!.data!.data!.addAll(
              get_specific.GetSpecificArtistGenre.fromJson(resposne.data)
                  .data!
                  .data!);
          getSpecificArtistGenreModel!.data!.nextPageUrl =
              get_specific.GetSpecificArtistGenre.fromJson(resposne.data)
                  .data!
                  .nextPageUrl;
        }
        update();
      }
    } catch (e) {
      rethrow;
    } finally {
      setSpecificArtistLoading = false;
    }
  }

  /// Subsction Work  By Revenue Cat
  ///
  RxInt selected = 0.obs;

  /// Store identity after login. Staging and mock skip RevenueCat entirely.
  void syncStoreAfterLogin() {
    if (NativeBillingConfig.nativeSelected) {
      NativeBillingCoordinator.instance.syncFromStoredSession();
      return;
    }
    if (!NativeBillingConfig.legacyRevenueCatSelected) return;
    if (!GroovkinEnvironment.current.allowsRevenueCat) return;
    restore();
    logInWithRevenueCat();
    checkUserSubscriptionIsActive();
  }

  logInWithRevenueCat() async {
    if (RevenueCatGate.block('logIn')) return;
    try {
      final loginResult =
          await Purchases.logIn(API().sp.read("userId").toString());
      // Optionally check if anonymous user was merged
      if (loginResult.created) {
        print("New user created in RevenueCat");
      } else {
        print("Existing user logged in");
      }
    } on PlatformException catch (e) {
      BotToast.showText(
        text: e.message ?? "Unknown error",
      );
    }
  }

  completePurchase(CustomerInfo customerInfo) async {
    if (RevenueCatGate.block('logIn')) return;
    // Get the entitlement you configured in RevenueCat dashboard (example: "premium")
    final entitlement = customerInfo.entitlements.active["premium"];

    if (entitlement == null) {
      BotToast.showText(text: "No active subscription found");
      return;
    }

    final productId = entitlement.productIdentifier;
    // Save locally if needed
    await sp.write("identifier", productId);

    // Determine plan type
    int planType = 0;
    if (productId.toLowerCase().contains("monthly")) {
      planType = 1;
    } else if (productId.toLowerCase().contains("yearly")) {
      planType = 2;
    }
    // Optional: log in with RevenueCat userId
    await Purchases.logIn(customerInfo.originalAppUserId);
    // Send to your API

    final data = {"id": planType};
    final response = await API().postApi(data, "subscription");
    if (response.statusCode == 200) {
      BotToast.showText(text: "Subscription Purchased");
    }
  }

  restore() async {
    if (RevenueCatGate.block('restore')) return;
    try {
      // BotToast.showLoading();
      if (API().sp.read("userId") != null) {
        try {
          Purchases.logIn(API().sp.read("userId").toString()).then(
            (value) async {
              if (value.customerInfo.entitlements.all[entitlementID] != null) {
                if (value.customerInfo.entitlements.all[entitlementID]!
                        .isActive ==
                    true) {
                  await Purchases.restorePurchases();
                  if (kDebugMode) {
                    log("Restore Purchased!");
                  }
                  final time = DateTime.parse(value.customerInfo.entitlements
                          .all[entitlementID]!.expirationDate!)
                      .toLocal()
                      .difference(DateTime.now().toLocal())
                      .inMinutes;
                  if (time >= 0) {
                    checkSub("Subscription Is Not Expired!");
                  } else {
                    checkSub("Subscription expired");
                  }
                } else {
                  checkSub("No Active Subscription");
                }
              } else {
                checkSub("No Active Subscription");
              }
            },
          ).onError(
            (error, stackTrace) {
              // BotToast.closeAllLoading();
            },
          );
        } catch (e) {
          // BotToast.closeAllLoading();
        }
        // checkUserSubscriptionIsActive();
      }
      // BotToast.closeAllLoading();
    } on PlatformException {
      rethrow;
    }
  }

  checkSub(String text) {
    BotToast.closeAllLoading();
    BotToast.showText(
      text: text,
    );
  }

  logOutRevenuecat() async {
    appData.entitlementIsActive = false;
    if (RevenueCatGate.block('logOut')) return;
    if (!NativeBillingConfig.legacyRevenueCatSelected) {
      return;
    }
    customerInfo = null;
    update();
    try {
      await Purchases.logOut();
      appData.appUserID = await Purchases.appUserID;
    } on PlatformException catch (e) {
      print(e);
      // BotToast.showText(
      //   text: e.message ?? "Unknown error",
      // );
    }
  }

  CustomerInfo? customerInfo;

  Future<void> initPlatformState() async {
    if (RevenueCatGate.block('getCustomerInfo')) return;
    try {
      CustomerInfo customerInfo = await Purchases.getCustomerInfo();
      this.customerInfo = customerInfo;
      EntitlementInfo? entitlement =
          customerInfo.entitlements.all[entitlementID];
      appData.entitlementIsActive = entitlement?.isActive ?? false;
      update();
      Future.delayed(const Duration(seconds: 3), () {
        update();
      });
    } catch (e) {
      rethrow;
    }
    update();
  }
}

class AuthBinding implements Bindings {
  @override
  void dependencies() {
    Get.lazyPut<AuthController>(() => AuthController());
  }
}

class intro {
  final image, title, body, btnText;

  intro({this.image, this.title, this.body, this.btnText});
}
