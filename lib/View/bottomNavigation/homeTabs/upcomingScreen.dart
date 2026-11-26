// ignore_for_file: prefer_const_literals_to_create_immutables, must_be_immutable

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Components/alertmessage.dart';
import 'package:groovkin/Components/button.dart';
import 'package:groovkin/Components/cancelEventWidget.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/grayClrBgAppBar.dart';
import 'package:groovkin/Components/interestedWidget.dart';
import 'package:groovkin/Components/showCustomMap.dart';
import 'package:groovkin/Components/switchWidget.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/View/GroovkinManager/managerController.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/View/GroovkinUser/UserBottomView/userEventDetailsModel.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/eventController.dart';
import 'package:groovkin/analytics/listener_tracking.dart';
import 'package:groovkin/analytics/listener_tracking_api.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/pendingEventFlow/pendingDetailsScreen.dart';
import 'package:groovkin/main.dart';
import 'package:groovkin/utils/utils.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import 'package:groovkin/payment/event_acceptance_coordinator.dart';
import 'package:groovkin/payment/journey/payment_journey_widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../Components/t_section_button.dart';

class UpcomingScreen extends StatefulWidget {
  const UpcomingScreen({super.key});

  @override
  State<UpcomingScreen> createState() => _UpcomingScreenState();
}

class _UpcomingScreenState extends State<UpcomingScreen> {
  int reportedEventPreview = Get.arguments['reportedEventView'] ?? 1;

  int flowBtn = Get.arguments['notInterestedBtn'];

  String? appBarTitle = Get.arguments?['appBarTitle'];

  RxBool organizerGuestVal = false.obs;

  int eventId = Get.arguments['eventId'] ?? 1;

  bool isFromEventRequestPage =
      Get.arguments["isFromEventRequestPage"] ?? false;

  bool isComingFromNotifcation =
      Get.arguments["isComingFromNotification"] ?? false;

  int? _trackedNotificationEventId;

  final EventController _controller = Get.find();
  late AuthController _authController;
  late ManagerController _managercontroller;
  late HomeController _homeController;

  @override
  void initState() {
    if (Get.isRegistered<AuthController>()) {
      _authController = Get.find<AuthController>();
    } else {
      _authController = Get.put(AuthController());
    }
    if (Get.isRegistered<ManagerController>()) {
      _managercontroller = Get.find<ManagerController>();
    } else {
      _managercontroller = Get.put(ManagerController());
    }

    if (Get.isRegistered<HomeController>()) {
      _homeController = Get.find<HomeController>();
    } else {
      _homeController = Get.put(HomeController());
    }
    super.initState();
  }

  void _trackNotificationVisit(EventDetails detail) {
    if (!isComingFromNotifcation) return;
    if (API().sp.read("role") != "User") return;
    final args = Get.arguments;
    final rawId = args is Map ? args["eventId"] : null;
    final requested = rawId is int ? rawId : int.tryParse("${rawId ?? ''}");
    if (!listenerDetailMatchesRoute(
      loadedId: detail.id,
      requestedId: requested,
    )) {
      return;
    }
    if (_trackedNotificationEventId == detail.id) return;
    _trackedNotificationEventId = detail.id;
    recordMatchedListenerDetail(
      tracker: listenerAnalytics(),
      loadedId: detail.id,
      requestedId: requested,
      surface: ListenerSurface.direct,
      organizerUserId: detail.userId,
      saveDraft: detail.saveDraft,
      status: detail.status,
      isPublic: detail.isPublic,
    );
  }

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return GetBuilder<EventController>(
      initState: (v) {
        _controller.eventDetails(eventId: eventId);
      },
      builder: (controller) {
        final loaded = controller.eventDetail?.data;
        if (controller.eventDetailsLoader.value != false && loaded != null) {
          _trackNotificationVisit(loaded);
        }
        return controller.eventDetailsLoader.value == false
            ? const SizedBox.shrink()
            : Scaffold(
                appBar: PreferredSize(
                  preferredSize: const Size.fromHeight(
                    /*flowBtn==2 ?*/ kToolbarHeight * 1.1,

                    //     :flowBtn==3?
                    // kToolbarHeight*1.3
                    //     :kToolbarHeight*4.9
                  ),
                  child: Container(
                    decoration: const BoxDecoration(
                      image: DecorationImage(
                        image: AssetImage("assets/grayClor.png"),
                        fit: BoxFit.fill,
                      ),
                    ),
                    child: customAppBar(
                      onTap: () async {
                        _controller.duplicateValue.value = false;
                        _controller.update();
                        if (isFromEventRequestPage) {
                          await _controller.getAllEvents();

                          Get.back();
                        } else {
                          Get.back();
                        }
                      },
                      theme: theme,
                      text: isComingFromNotifcation
                          ? controller.eventDetail!.data!.status
                          : appBarTitle,
                      actions: [
                        reportedEventPreview == 3
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(right: 7.0),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onTap: () {
                                    if ((API().sp.read("role") ==
                                            "eventOrganizer") &&
                                        (appBarTitle == "Pending")) {
                                      _controller.assignValueForUpdate();
                                      _controller.showEditPreviewScreen.value =
                                          true;
                                      _controller.update();
                                    }
                                  },
                                  child: ((API().sp.read("role") ==
                                              "eventOrganizer") &&
                                          (appBarTitle == "Pending"))
                                      ? Row(
                                          children: [
                                            Text("Edit"),
                                            SizedBox(width: 10),
                                            Icon(Icons.edit),
                                          ],
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ),
                      ],
                      imagee: false,
                    ),
                  ),
                ),
                body: SafeArea(
                  child: controller.eventDetail!.data!.status == "pending" &&
                          appBarTitle != "Drafts"
                      ? pendingDetailsWidget(
                          theme,
                          controller,
                          context,
                          flowBtn,
                          eventId,
                          _managercontroller,
                          _authController,
                          _homeController,
                        )
                      : upcomingWidget(theme, context, controller),
                ),
                bottomNavigationBar: GetBuilder<EventController>(
                  builder: (controller) {
                    return controller.eventDetailsLoader.value == false
                        ? SafeArea(child: SizedBox())
                        : controller.eventDetail!.data!.status == "pending" &&
                                appBarTitle != "Drafts"
                            ? SafeArea(child: SizedBox())
                            : (API().sp.read("role") == "eventManager" &&
                                    (controller.eventDetail!.data!.status ==
                                            "completed" ||
                                        controller.eventDetail!.data!.status ==
                                            "acknowledged"))
                                ? SafeArea(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4.0,
                                        vertical: 3,
                                      ),
                                      child: CustomButton(
                                        text: "Download Event Details",
                                        onTap: () {
                                          downloadEventDetails(
                                              theme, context, controller);
                                        },
                                      ),
                                    ),
                                  )
                                : isComingFromNotifcation == true
                                    ? SafeArea(child: SizedBox())
                                    : API().sp.read("role") != "eventOrganizer"
                                        ? SafeArea(child: SizedBox())
                                        : SafeArea(
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 4.0,
                                                vertical: 3,
                                              ),
                                              child: CustomButton(
                                                borderClr: Colors.transparent,
                                                onTap: () {
                                                  if (appBarTitle != "Drafts") {
                                                    _controller
                                                            .publishingDraft =
                                                        false;
                                                    final eventId = _controller
                                                        .eventDetail?.data?.id;
                                                    if (eventId != null) {
                                                      _controller
                                                          .loadDuplicatePrefill(
                                                              eventId);
                                                    }
                                                    return;
                                                  } else {
                                                    _controller
                                                        .publishingDraft = true;
                                                    _controller.draftValue
                                                        .value = false;
                                                    _controller.duplicateValue
                                                        .value = false;
                                                  }
                                                  _controller
                                                      .showEditPreviewScreen
                                                      .value = false;
                                                  _controller
                                                      .assignValueForUpdate();
                                                },
                                                text: appBarTitle == "Drafts"
                                                    ? "Submit Draft Event"
                                                    : "Duplicate",
                                              ),
                                            ),
                                          );
                  },
                ),
              );
      },
    );
  }

  upcomingWidget(
    ThemeData theme,
    BuildContext context,
    EventController controller,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 0.0, vertical: 6),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12.0),
              child: Container(
                decoration: BoxDecoration(
                  color: DynamicColor.avatarBgClr.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: DynamicColor.grayClr.withValues(alpha: 0.6),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(6),
                          child: ImageIcon(
                            const AssetImage("assets/pin.png"),
                            color: theme.primaryColor,
                          ),
                        ),
                        Row(
                          children: [
                            if (_controller.eventDetail!.data!.user?.isDelete !=
                                null)
                              Utils.accountDelete(context),
                            const SizedBox(width: 5),
                            appBarTitle == ""
                                ? const SizedBox.shrink()
                                : Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                      horizontal: 18,
                                    ),
                                    decoration: const BoxDecoration(
                                      borderRadius: BorderRadius.only(
                                        topRight: Radius.circular(10),
                                        bottomLeft: Radius.circular(10),
                                      ),
                                      image: DecorationImage(
                                        image: AssetImage(
                                          "assets/topbtnGradent.png",
                                        ),
                                        fit: BoxFit.fill,
                                      ),
                                    ),
                                    child: Center(
                                      child: Text(
                                        // appBarTitle,
                                        controller.eventDetail!.data!.status!
                                            .toString(),
                                        style: poppinsRegularStyle(
                                          fontSize: 11,
                                          context: context,
                                          color: theme.scaffoldBackgroundColor,
                                        ),
                                      ),
                                    ),
                                  ),
                          ],
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap:
                          _controller.eventDetail!.data!.user?.isDelete != null
                              ? () {
                                  Utils.showToast();
                                }
                              : () {
                                  // Get.toNamed(Routes.eventOrganizerScreen,
                                  //     arguments: {
                                  //       "eventOrganizerValue": 3,
                                  //       'profileImg': "assets/eventOrganizer.png",
                                  //       "manager": sp.read("role"),
                                  //       "propertyView": true,
                                  //       "user": _controller.eventDetail?.data?.user
                                  //     });
                                },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8.0),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 25,
                              backgroundImage: NetworkImage(
                                _controller.eventDetail!.data!.bannerImage ==
                                        null
                                    ? dummyProfile
                                    : _controller.eventDetail!.data!
                                        .bannerImage!.mediaPath!,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(left: 8.0),
                              child: SizedBox(
                                width: Get.width / 1.7,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _controller.eventDetail!.data!.venue == null
                                        ? const SizedBox.shrink()
                                        : Text(
                                            _controller.eventDetail!.data!
                                                    .venue?.location
                                                    ?.trim() ??
                                                '',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: poppinsRegularStyle(
                                              fontSize: 12,
                                              context: context,
                                              color: theme.primaryColor,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                    Text(
                                      _controller
                                          .eventDetail!.data!.eventTitle!,
                                      style: poppinsRegularStyle(
                                        fontSize: 12,
                                        context: context,
                                        color: DynamicColor.lightRedClr,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 15),
                    ((API().sp.read("role") == "eventManager") &&
                            (appBarTitle == "On Going") &&
                            controller.eventDetail!.data!.isEventComplete!
                                    .value ==
                                0)
                        ? const SizedBox.shrink()
                        : SizedBox(
                            child: Column(
                              children: [
                                /// da organizer che kala ongoing event details goree
                                appBarTitle == "On Going" ||
                                        appBarTitle == "Past Event"
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8.0,
                                        ),
                                        child: CustomButton(
                                          heights: 33,
                                          widths: Get.width / 1.15,
                                          color1: DynamicColor.greenClr,
                                          color2: DynamicColor.greenClr,
                                          backgroundClr: false,
                                          borderClr: Colors.transparent,
                                          onTap: () {
                                            if ((API().sp.read("role") ==
                                                    "eventManager") &&
                                                (appBarTitle ==
                                                    "On Going" // "Past Event"
                                                )) {
                                              controller.acknowledgedEvent(
                                                eventId: controller
                                                    .eventDetail!.data!.id,
                                              );
                                            } else {
                                              if (controller.eventDetail!.data!
                                                      .isEventComplete!.value ==
                                                  0) {
                                                Get.toNamed(
                                                  Routes
                                                      .completeOnGoingEventsScreen,
                                                  arguments: {
                                                    "eventData": _controller
                                                        .eventDetail!.data!,
                                                  },
                                                );
                                              }
                                            }
                                            // Get.toNamed(Routes.upcomingScreen,
                                            //     arguments: {
                                            //       "reportedEventView": flowBtn==2?3: 1
                                            //     }
                                            // );
                                          },
                                          textClr: theme.primaryColor,
                                          text: ((API().sp.read("role") ==
                                                      "eventManager") &&
                                                  (appBarTitle ==
                                                      "On Going" /*"Past Event"*/))
                                              ? "Acknowledged Event"
                                              : controller
                                                          .eventDetail!
                                                          .data!
                                                          .isEventComplete!
                                                          .value ==
                                                      1
                                                  ? "Waiting for acknowledged"
                                                  : "Complete",
                                        ),
                                      )
                                    : appBarTitle == "Upcoming"
                                        ? Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8.0,
                                            ),
                                            child: Row(
                                              mainAxisAlignment: flowBtn == 2
                                                  ? MainAxisAlignment
                                                      .spaceBetween
                                                  : MainAxisAlignment.center,
                                              children: [
                                                CustomButton(
                                                  backgroundClr: false,
                                                  heights: 33,
                                                  widths: flowBtn == 2
                                                      ? Get.width / 2.4
                                                      : Get.width / 1.15,
                                                  onTap: () {
                                                    cancelEventWidget(
                                                      context: context,
                                                      theme: theme,
                                                      onTap: () {
                                                        Get.back();
                                                        Get.toNamed(
                                                          Routes.cancelReason,
                                                          arguments: {
                                                            "eventId": controller
                                                                .eventDetail!
                                                                .data!
                                                                .id,
                                                            "doubleBack": false,
                                                          },
                                                        );
                                                      },
                                                    );
                                                  },
                                                  borderClr: Colors.transparent,
                                                  color2: DynamicColor.redClr,
                                                  color1: DynamicColor.redClr,
                                                  fontSized: 13,
                                                  text: flowBtn == 2
                                                      ? "Not interested/decline"
                                                      : "Cancel",
                                                  // fontSized: 12,
                                                ),
                                                flowBtn == 2
                                                    ? CustomButton(
                                                        backgroundClr: false,
                                                        widths: flowBtn == 2
                                                            ? Get.width / 2.4
                                                            : Get.width / 1.15,
                                                        heights: 33,
                                                        onTap: () {
                                                          showDialog(
                                                            barrierColor: Colors
                                                                .transparent,
                                                            context: context,
                                                            barrierDismissible:
                                                                true,
                                                            builder: (
                                                              BuildContext
                                                                  context,
                                                            ) {
                                                              return AlertWidget(
                                                                height:
                                                                    kToolbarHeight *
                                                                        10,
                                                                container:
                                                                    Padding(
                                                                  padding:
                                                                      const EdgeInsets
                                                                          .symmetric(
                                                                    horizontal:
                                                                        8.0,
                                                                  ),
                                                                  child:
                                                                      DisclaimerView(
                                                                    onTap:
                                                                        () async {
                                                                      Get.back();
                                                                      final eventId = controller
                                                                          .eventDetail!
                                                                          .data!
                                                                          .id;
                                                                      if (eventId ==
                                                                          null) {
                                                                        return;
                                                                      }
                                                                      await EventAcceptanceCoordinator
                                                                          .startVmAcceptance(
                                                                              eventId);
                                                                    },
                                                                  ),
                                                                ),
                                                              );
                                                            },
                                                          );
                                                        },
                                                        borderClr:
                                                            Colors.transparent,
                                                        color2: DynamicColor
                                                            .greenClr,
                                                        color1: DynamicColor
                                                            .greenClr,
                                                        text: "Accept",
                                                        fontSized: 12,
                                                      )
                                                    : const SizedBox.shrink(),
                                              ],
                                            ),
                                          )
                                        : const SizedBox(),
                                appBarTitle == "Completed Event"
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8.0,
                                          vertical: 8,
                                        ),
                                        child: CustomButton(
                                          heights: 33,
                                          color2: DynamicColor.secondaryClr,
                                          color1: DynamicColor.secondaryClr,
                                          backgroundClr: false,
                                          onTap: () {
                                            final detail =
                                                controller.eventDetail?.data;
                                            final userId = API().sp.read(
                                                        "role") ==
                                                    "eventOrganizer"
                                                ? detail?.venue?.user?.id
                                                : detail?.user?.id;
                                            if (detail == null ||
                                                userId == null) {
                                              return;
                                            }
                                            Get.toNamed(
                                              Routes.counterScreen,
                                              arguments: {
                                                "textField": false,
                                                "acceptVal": false,
                                                "userId": userId,
                                                "eventId": detail.id,
                                              },
                                            );
                                          },
                                          borderClr: Colors.transparent,
                                          text: "See Counter",
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                                SizedBox(height: flowBtn == 2 ? 0 : 8),

                                /// da che kala organizer upcoming events details check kyee
                                ((appBarTitle == "Upcoming") &&
                                        (API().sp.read("role") ==
                                            "eventOrganizer"))
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8.0,
                                        ),
                                        child: CustomButton(
                                          heights: 33,
                                          widths: Get.width / 1.15,
                                          color1: DynamicColor.greenClr,
                                          color2: DynamicColor.greenClr,
                                          backgroundClr: false,
                                          borderClr: Colors.transparent,
                                          onTap: () {
                                            _controller.postponedAssign();
                                          },
                                          textClr: theme.primaryColor,
                                          text: "Reschedule",
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                                const SizedBox(height: 8),
                              ],
                            ),
                          ),
                  ],
                ),
              ),
            ),

            appBarTitle == "Completed Event"
                ? Align(
                    alignment: Alignment.centerRight,
                    child: interestedWidget(
                      theme: theme,
                      context: context,
                      text:
                          "Attended user ${controller.eventDetail!.data!.eventsGoingCount}",
                    ),
                  )
                : const SizedBox.shrink(),

            // Payment & Event Status (completion approve/counter, final
            // payment). Hides itself when the viewer isn't an event party.
            if (API().sp.read("role") != "User")
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: EventPaymentJourneySection(eventId: eventId),
              ),

            SizedBox(height: flowBtn == 3 ? 0 : 12),

            ///todo dalta counter button data
            SizedBox(height: flowBtn == 3 ? 0 : 10),

            // controller.venueImageList.isEmpty
            //     ? const SizedBox.shrink()
            //     : SizedBox(
            //         height: kToolbarHeight * 3,
            //         width: Get.width,
            //         child: ListView.builder(
            //           shrinkWrap: true,
            //           scrollDirection: Axis.horizontal,
            //           itemCount: controller.venueImageList.length,
            //           itemBuilder: (BuildContext context, index) {
            //             return Padding(
            //               padding: const EdgeInsets.symmetric(horizontal: 12.0),
            //               child: Container(
            //                 width: controller.venueImageList.length == 1
            //                     ? Get.width
            //                     : Get.width / 1.5,
            //                 decoration: BoxDecoration(
            //                   border: Border.all(color: theme.primaryColor),
            //                   image: controller.venueImageList[index]
            //                               .toString()
            //                               .split(".")
            //                               .last ==
            //                           "pdf"
            //                       ? null
            //                       : DecorationImage(
            //                           image: controller.venueImageList[index]
            //                                       .toString()
            //                                       .split(".")
            //                                       .last !=
            //                                   "mp4"
            //                               ? NetworkImage(
            //                                   controller.venueImageList[index]
            //                                       .toString(),
            //                                 )
            //                               : NetworkImage(
            //                                   controller.venueImageList[index]
            //                                       .toString(),
            //                                 ),
            //                           fit: BoxFit.fill,
            //                         ),
            //                 ),
            //                 child: controller.venueImageList[index]
            //                             .toString()
            //                             .split(".")
            //                             .last ==
            //                         "pdf"
            //                     ? GestureDetector(
            //                         onTap: () async {
            //                           if (Platform.isIOS) {
            //                             Get.to(() async {
            //                               Scaffold(
            //                                 backgroundColor: Colors.transparent,
            //                                 appBar: AppBar(
            //                                   title: const Text("PDF Viewer"),
            //                                 ),
            //                                 body: SfPdfViewer.network(
            //                                   controller.venueImageList[index]
            //                                       .toString(),
            //                                 ),
            //                               );
            //                             });
            //                           } else if (Platform.isAndroid) {
            //                             final Uri url = Uri.parse(
            //                               controller.venueImageList[index]
            //                                   .toString(),
            //                             );
            //                             if (!await launchUrl(
            //                               url,
            //                               mode: LaunchMode
            //                                   .externalApplication, // opens in browser
            //                             )) {
            //                               throw Exception(
            //                                 'Could not open ${controller.venueImageList[index].toString()}',
            //                               );
            //                             }
            //                           }
            //                         },
            //                         child: Container(
            //                           decoration: BoxDecoration(
            //                             color: DynamicColor.lightGrayClr
            //                                 .withValues(alpha: 0.2),
            //                             borderRadius: BorderRadius.circular(
            //                               8.0,
            //                             ),
            //                           ),
            //                           child: Center(
            //                             child: Icon(
            //                               Icons.picture_as_pdf,
            //                               color: Colors.red,
            //                             ),
            //                           ),
            //                         ),
            //                       )
            //                     : null,
            //               ),
            //             );
            //           },
            //         ),
            //       ),

            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 10.0, bottom: 10, left: 12),
                child: Text(
                  controller.eventDetail!.data!.eventTitle.toString(),
                  style: poppinsMediumStyle(
                    fontSize: 21,
                    color: theme.primaryColor,
                    context: context,
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            eventDateTime(
              text:
                  "${DateFormat('HH:mm').format(controller.eventDetail!.data!.startDateTime!)} to ${DateFormat('HH:mm').format(controller.eventDetail!.data!.endDateTime!)}",
              theme: theme,
              context: context,
              iconClr: DynamicColor.yellowClr,
            ),
            const SizedBox(height: 10),
            eventDateTime(
              theme: theme,
              context: context,
              img: "assets/calender.png",
              text: DateFormat.yMMMMEEEEd().format(
                controller.eventDetail!.data!.startDateTime!,
              ),
              iconClr: DynamicColor.yellowClr,
            ),
            const SizedBox(height: 10),
            controller.eventDetail!.data!.location == null
                ? const SizedBox.shrink()
                : eventDateTime(
                    theme: theme,
                    context: context,
                    icon: true,
                    text: "${controller.eventDetail!.data!.location}",
                    iconClr: DynamicColor.yellowClr,
                  ),
            controller.eventDetail!.data!.comment == null
                ? const SizedBox.shrink()
                : customWidget(
                    context,
                    theme,
                    title: "Event Comments",
                    value: controller.eventDetail!.data!.comment.toString(),
                  ),
            customWidget(
              context,
              theme,
              title: "Event About",
              value: controller.eventDetail!.data!.about.toString(),
            ),
            if (controller.eventDetail!.data!.themeOfEvent.toString() !=
                    "null" ||
                controller.eventDetail!.data!.themeOfEvent != null)
              customWidget(
                context,
                theme,
                title: "Event theme",
                value: controller.eventDetail!.data!.themeOfEvent.toString(),
              ),
            customWidget(
              context,
              theme,
              title: "Featuring",
              value: controller.eventDetail!.data!.featuring.toString(),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 10,
              ),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 10,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: DynamicColor.darkGrayClr,
                ),
                child: Column(
                  children: [
                    controller.eventDetail!.data!.services!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: Text(
                              "Service",
                              style: poppinsRegularStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                context: context,
                                underline: true,
                                color: theme.cardColor,
                              ),
                            ),
                          ),
                    controller.eventDetail!.data!.services!.isEmpty
                        ? const SizedBox.shrink()
                        : SizedBox(
                            height: kToolbarHeight,
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: ListView.builder(
                                padding: EdgeInsets.zero,
                                shrinkWrap: true,
                                scrollDirection: Axis.horizontal,
                                // physics: NeverScrollableScrollPhysics(),
                                itemCount: controller
                                    .eventDetail!.data!.services!.length,
                                itemBuilder: (BuildContext context, indx) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Chip(
                                      backgroundColor:
                                          DynamicColor.lightBlackClr,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      label: Text(
                                        controller.eventDetail!.data!
                                            .services![indx].eventItem!.name
                                            .toString(),
                                        style: poppinsRegularStyle(
                                          fontSize: 14,
                                          context: context,
                                          color: theme.cardColor,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                    const SizedBox(height: 10),
                    controller.eventDetail!.data!.hardwareProvide!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: Text(
                              "Hardware Provided",
                              style: poppinsRegularStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                context: context,
                                underline: true,
                                color: theme.cardColor,
                              ),
                            ),
                          ),
                    controller.eventDetail!.data!.hardwareProvide!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: ListView.builder(
                              padding: EdgeInsets.zero,
                              itemCount: controller
                                  .eventDetail!.data!.hardwareProvide!.length,
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemBuilder: (BuildContext context, index) {
                                final filterdItem = controller
                                    .eventDetail!
                                    .data!
                                    .hardwareProvide![index]
                                    .hardwareItems!
                                    .where((data) => data.selected == true)
                                    .toList();
                                if (filterdItem.isEmpty) return SizedBox();
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: Column(
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            "${"• "}",
                                            style: TextStyle(
                                              fontSize: 20,
                                              color: isDark(context)
                                                  ? theme.primaryColor
                                                  : DynamicColor.whiteClr,
                                            ),
                                          ),
                                          Text(
                                            controller.eventDetail!.data!
                                                .hardwareProvide![index].name
                                                .toString(),
                                            style: poppinsRegularStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              context: context,
                                              underline: true,
                                              color: isDark(context)
                                                  ? theme.primaryColor
                                                  : DynamicColor.whiteClr,
                                            ),
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: 10),
                                      SizedBox(
                                        height: kToolbarHeight,
                                        child: ListView.builder(
                                          padding: EdgeInsets.zero,
                                          scrollDirection: Axis.horizontal,
                                          itemBuilder: (context, index1) {
                                            return Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                              ),
                                              child: Chip(
                                                backgroundColor:
                                                    DynamicColor.lightBlackClr,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                label: Text(
                                                  filterdItem[index1]
                                                      .name
                                                      .toString(),
                                                  style: poppinsRegularStyle(
                                                    fontSize: 14,
                                                    context: context,
                                                    color: isDark(context)
                                                        ? theme.primaryColor
                                                        : DynamicColor.whiteClr,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                          itemCount: filterdItem.length,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                    controller.eventDetail!.data!.musicGenre!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: Text(
                              "Music Genre",
                              style: poppinsRegularStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                context: context,
                                underline: true,
                                color: theme.cardColor,
                              ),
                            ),
                          ),
                    controller.eventDetail!.data!.musicGenre!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: ListView.builder(
                              padding: EdgeInsets.zero,
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: controller
                                  .eventDetail!.data!.musicGenre!.length,
                              itemBuilder: (BuildContext context, index) {
                                final filteredItem = controller.eventDetail!
                                    .data!.musicGenre![index].musicGenreItems!
                                    .where((data) => data.selected == true)
                                    .toList();

                                if (filteredItem.isEmpty) return SizedBox();
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: Column(
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            "${"• "}",
                                            style: TextStyle(
                                              fontSize: 20,
                                              color: isDark(context)
                                                  ? theme.primaryColor
                                                  : DynamicColor.whiteClr,
                                            ),
                                          ),
                                          Text(
                                            controller.eventDetail!.data!
                                                .musicGenre![index].name
                                                .toString(),
                                            style: poppinsRegularStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                              context: context,
                                              underline: true,
                                              color: isDark(context)
                                                  ? theme.primaryColor
                                                  : DynamicColor.whiteClr,
                                            ),
                                          ),
                                        ],
                                      ),
                                      SizedBox(height: 10),
                                      SizedBox(
                                        height: kToolbarHeight,
                                        child: ListView.builder(
                                          padding: EdgeInsets.zero,
                                          scrollDirection: Axis.horizontal,
                                          itemCount: filteredItem.length,
                                          itemBuilder: (context, index1) {
                                            return Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                              ),
                                              child: Chip(
                                                backgroundColor:
                                                    DynamicColor.lightBlackClr,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                label: Text(
                                                  filteredItem[index1]
                                                      .name
                                                      .toString(),
                                                  style: poppinsRegularStyle(
                                                    fontSize: 14,
                                                    context: context,
                                                    color: isDark(context)
                                                        ? theme.primaryColor
                                                        : DynamicColor.whiteClr,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                    controller.eventDetail!.data!.eventMusicChoiceTags!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: Text(
                              "Music Choice",
                              style: poppinsRegularStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                context: context,
                                underline: true,
                                color: theme.cardColor,
                              ),
                            ),
                          ),
                    controller.eventDetail!.data!.eventMusicChoiceTags!.isEmpty
                        ? const SizedBox.shrink()
                        : SizedBox(
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: ListView.builder(
                                padding: EdgeInsets.zero,
                                itemCount: controller.eventDetail!.data!
                                    .eventMusicChoiceTags!.length,
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemBuilder: (BuildContext context, index) {
                                  final filterdItem = controller
                                      .eventDetail!
                                      .data!
                                      .eventMusicChoiceTags![index]
                                      .musicChoiceItems!
                                      .categoryItems!
                                      .where(
                                        (data) => data.userSelection == true,
                                      )
                                      .toList();
                                  if (filterdItem.isEmpty) return SizedBox();
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              "${"• "}",
                                              style: TextStyle(
                                                fontSize: 20,
                                                color: isDark(context)
                                                    ? theme.primaryColor
                                                    : DynamicColor.whiteClr,
                                              ),
                                            ),
                                            Text(
                                              controller
                                                  .eventDetail!
                                                  .data!
                                                  .eventMusicChoiceTags![index]
                                                  .musicChoiceItems!
                                                  .name
                                                  .toString(),
                                              style: poppinsRegularStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                context: context,
                                                underline: true,
                                                color: isDark(context)
                                                    ? theme.primaryColor
                                                    : DynamicColor.whiteClr,
                                              ),
                                            ),
                                          ],
                                        ),
                                        SizedBox(height: 10),
                                        SizedBox(
                                          height: kToolbarHeight,
                                          child: ListView.builder(
                                            padding: EdgeInsets.zero,
                                            scrollDirection: Axis.horizontal,
                                            shrinkWrap: true,
                                            itemBuilder: (context, index1) {
                                              return Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                ),
                                                child: Chip(
                                                  backgroundColor: DynamicColor
                                                      .lightBlackClr,
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                  ),
                                                  label: Text(
                                                    filterdItem[index1].name ??
                                                        "",
                                                    style: poppinsRegularStyle(
                                                      fontSize: 14,
                                                      context: context,
                                                      color: isDark(context)
                                                          ? theme.primaryColor
                                                          : DynamicColor
                                                              .whiteClr,
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                            itemCount: filterdItem.length,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );

                                  /*return ListView.builder(
                                    shrinkWrap: true,
                                    scrollDirection: Axis.horizontal,
                                    physics: NeverScrollableScrollPhysics(),
                                    itemCount: controller.eventDetail!.data!.eventMusicChoiceTags![index].eventTagItem!.categoryItems!.length,
                                    itemBuilder: (BuildContext context,indx){
                                      return Padding(
                                        padding: EdgeInsets.symmetric(horizontal: 6),
                                        child: Chip(
                                          backgroundColor: DynamicColor.lightBlackClr,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          label: Text(controller.eventDetail!.data!.eventMusicChoiceTags![index].eventTagItem!.categoryItems![indx].name.toString(),
                                            style: poppinsRegularStyle(
                                                fontSize: 14,
                                                context: context,
                                                color: theme.primaryColor,
                                            ),
                                          ),
                                        ),
                                      );
                                    });*/
                                },
                              ),
                            ),
                          ),
                    controller
                            .eventDetail!.data!.eventActivityChoiceTags!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: Text(
                              "Activity Choice",
                              style: poppinsRegularStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                context: context,
                                underline: true,
                                color: theme.cardColor,
                              ),
                            ),
                          ),
                    controller
                            .eventDetail!.data!.eventActivityChoiceTags!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: ListView.builder(
                              padding: EdgeInsets.zero,
                              itemCount: controller.eventDetail!.data!
                                  .eventActivityChoiceTags!.length,
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemBuilder: (BuildContext context, index) {
                                final filterdItem = controller
                                    .eventDetail!
                                    .data!
                                    .eventActivityChoiceTags![index]
                                    .activityChoiceItems!
                                    .categoryItems!
                                    .where(
                                      (data) => data.userSelection == true,
                                    )
                                    .toList();
                                if (filterdItem.isEmpty) return SizedBox();
                                return Column(
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          "${"• "}",
                                          style: TextStyle(
                                            fontSize: 20,
                                            color: isDark(context)
                                                ? theme.primaryColor
                                                : DynamicColor.whiteClr,
                                          ),
                                        ),
                                        Text(
                                          controller
                                              .eventDetail!
                                              .data!
                                              .eventActivityChoiceTags![index]
                                              .activityChoiceItems!
                                              .name
                                              .toString(),
                                          style: poppinsRegularStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            context: context,
                                            underline: true,
                                            color: isDark(context)
                                                ? theme.primaryColor
                                                : DynamicColor.whiteClr,
                                          ),
                                        ),
                                      ],
                                    ),
                                    SizedBox(
                                      height: kToolbarHeight,
                                      child: ListView.builder(
                                        padding: EdgeInsets.zero,
                                        scrollDirection: Axis.horizontal,
                                        itemBuilder: (context, index1) {
                                          return Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            child: Chip(
                                              backgroundColor:
                                                  DynamicColor.lightBlackClr,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              label: Text(
                                                filterdItem[index1]
                                                    .name
                                                    .toString(),
                                                style: poppinsRegularStyle(
                                                  fontSize: 14,
                                                  context: context,
                                                  color: isDark(context)
                                                      ? theme.primaryColor
                                                      : DynamicColor.whiteClr,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                        itemCount: filterdItem.length,
                                      ),
                                    ),
                                  ],
                                );
                                // return ListView.builder(
                                //     shrinkWrap: true,
                                //     scrollDirection: Axis.horizontal,
                                //     physics: NeverScrollableScrollPhysics(),
                                //     itemCount: controller.eventDetail!.data!.eventActivityChoiceTags![index].eventTagItem!.categoryItems!.length,
                                //     itemBuilder: (BuildContext context,indx){
                                //       return Padding(
                                //         padding: EdgeInsets.symmetric(horizontal: 6),
                                //         child: Chip(
                                //           backgroundColor: DynamicColor.lightBlackClr,
                                //           shape: RoundedRectangleBorder(
                                //             borderRadius: BorderRadius.circular(8),
                                //           ),
                                //           label: Text(controller.eventDetail!.data!.eventActivityChoiceTags![index].eventTagItem!.categoryItems![indx].name.toString(),
                                //             style: poppinsRegularStyle(
                                //                 fontSize: 14,
                                //                 context: context,
                                //                 color: theme.primaryColor,
                                //             ),
                                //           ),
                                //         ),
                                //       );
                                //     });
                              },
                            ),
                          ),
                    controller.eventDetail!.data!.hashtags!.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topLeft,
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      "${"• "}",
                                      style: TextStyle(
                                        fontSize: 20,
                                        color: isDark(context)
                                            ? theme.primaryColor
                                            : DynamicColor.whiteClr,
                                      ),
                                    ),
                                    Text(
                                      "Organizers Private Hashtags",
                                      style: poppinsRegularStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        context: context,
                                        underline: true,
                                        color: isDark(context)
                                            ? theme.primaryColor
                                            : DynamicColor.whiteClr,
                                      ),
                                    ),
                                  ],
                                ),
                                ListView.builder(
                                  padding: EdgeInsets.zero,
                                  itemCount: controller
                                      .eventDetail!.data!.hashtags!.length,
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemBuilder: (BuildContext context, index) {
                                    final items = controller
                                        .eventDetail!.data!.hashtags![index];
                                    return SizedBox(
                                      height: kToolbarHeight,
                                      child: ListView.builder(
                                        padding: EdgeInsets.zero,
                                        scrollDirection: Axis.horizontal,
                                        itemBuilder: (context, index1) {
                                          return Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            child: Chip(
                                              backgroundColor:
                                                  DynamicColor.lightBlackClr,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              label: Text(
                                                items.name.toString(),
                                                style: poppinsRegularStyle(
                                                  fontSize: 14,
                                                  context: context,
                                                  color: isDark(context)
                                                      ? theme.primaryColor
                                                      : DynamicColor.whiteClr,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                        itemCount: controller.eventDetail!.data!
                                            .hashtags!.length,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            controller.eventDetail!.data!.location == null
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12.0),
                        child: Text(
                          "Location",
                          style: poppinsMediumStyle(
                            fontWeight: FontWeight.w700,
                            color: DynamicColor.lightRedClr,
                            context: context,
                            fontSize: 17,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12.0),
                        child: Text(
                          controller.eventDetail!.data!.location.toString(),
                          style: poppinsMediumStyle(
                            color: theme.primaryColor,
                            context: context,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
            const SizedBox(height: 6),
            ((controller.eventDetail!.data!.latitude == null) &&
                    (controller.eventDetail!.data!.longitude == null))
                ? const SizedBox.shrink()
                : ShowCustomMap(
                    lat: double.parse(controller.eventDetail!.data!.latitude!),
                    lng: double.parse(controller.eventDetail!.data!.longitude!),
                  ),
            const SizedBox(height: 10),
            sp.read('role') == "eventManager"
                ? const SizedBox.shrink()
                : ((controller.eventDetail!.data!.profilePicture!.isEmpty) &&
                        (controller.venueImageList.isEmpty))
                    ? const SizedBox.shrink()
                    : Obx(
                        () => _authController.followingLoader.value == false
                            ? const SizedBox.shrink()
                            : controller.eventDetail!.data!.venue?.user ==
                                    null
                                ? (controller.eventDetail!.data!.venue
                                            ?.venueName
                                            ?.trim()
                                            .isNotEmpty ==
                                        true
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12),
                                        child: Text(
                                          controller.eventDetail!.data!.venue!
                                              .venueName!
                                              .trim(),
                                          style: poppinsMediumStyle(
                                            fontSize: 14,
                                            context: context,
                                            color: theme.primaryColor,
                                          ),
                                        ),
                                      )
                                    : const SizedBox.shrink())
                                : aboutEventCreator(
                                    isDelete: controller.eventDetail!.data!
                                                .venue!.user!.isDelete ==
                                            null
                                        ? false
                                        : true,
                                    text: controller.eventDetail!.data!.venue!
                                            .user!.profile?.about
                                            ?.toString() ??
                                        '',
                                    horizontalPadding: 12,
                                    theme: theme,
                                    context: context,
                                    image: controller.eventDetail!.data!.venue!
                                                .user!.profilePicture ==
                                            null
                                        ? groupPlaceholder
                                        : controller.eventDetail!.data!.venue!
                                            .user!.profilePicture!.mediaPath,
                                    organizerName: controller
                                        .eventDetail!.data!.venue!.user!.name
                                        .toString(),
                                    icons: Icons.add,
                                    followBg: DynamicColor.grayClr,
                                    textClr: theme.primaryColor,
                                    authController: _authController,
                                    followText: controller.eventDetail!.data!
                                                .venue!.user!.following ==
                                            null
                                        ? "Follow"
                                        : "Unfollow",
                                    onTap: () {
                                      if (controller.eventDetail!.data!.venue!
                                              .user!.following ==
                                          null) {
                                        _authController.followUser(
                                          userData: controller
                                              .eventDetail!.data!.venue!.user,
                                          fromAllUser: false,
                                        );
                                      } else {
                                        _authController.unfollow(
                                          userData: controller
                                              .eventDetail!.data!.venue!.user,
                                          fromAllUser: false,
                                        );
                                      }
                                      controller.update();
                                      // followBgClr.value = !followBgClr.value;
                                    },
                                  ),
                      ),
            sp.read('role') == "eventOrganizer" ||
                    controller.eventDetail!.data!.user == null
                ? const SizedBox.shrink()
                : Obx(
                    () => _authController.followingLoader.value == false
                        ? const SizedBox.shrink()
                        : ourGuestWidget(
                            isDelete:
                                controller.eventDetail!.data!.user!.isDelete ==
                                        null
                                    ? false
                                    : true,
                            horizontalPadding: 12,
                            networkImg: controller.eventDetail!.data!.user!
                                        .profilePicture ==
                                    null
                                ? groupPlaceholder
                                : controller.eventDetail!.data!.user!
                                    .profilePicture!.mediaPath!,
                            venueOwner: controller.eventDetail!.data!.user!.name
                                .toString(),
                            theme: theme,
                            context: context,
                            rowPadding: 0.0,
                            avatarPadding: 6,
                            rowVerticalPadding: 0.0,
                            followBgClr:
                                controller.eventDetail!.data!.user!.following !=
                                        null
                                    ? theme.primaryColor
                                    : DynamicColor.avatarBgClr,
                            textClr:
                                controller.eventDetail!.data!.user!.following ==
                                        null
                                    ? theme.cardColor
                                    : theme.scaffoldBackgroundColor,
                            followText:
                                controller.eventDetail!.data!.user!.following ==
                                        null
                                    ? "Follow"
                                    : "Unfollow",
                            followOnTap: () async {
                              if (controller
                                      .eventDetail!.data!.user!.following ==
                                  null) {
                                await _authController.followUser(
                                  userData: controller.eventDetail!.data!.user,
                                  fromAllUser: false,
                                );
                              } else {
                                await _authController.unfollow(
                                  userData: controller.eventDetail!.data!.user,
                                  fromAllUser: false,
                                );
                              }
                              await _controller.getAllEvents(loader: false);
                              controller.update();
                            },
                            onTap: () {},
                          ),
                  ),
            API().sp.read("role") == "eventOrganizer"
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      interestedWidget(
                        height: 36,
                        theme: theme,
                        context: context,
                        text:
                            "Interested users ${controller.eventDetail!.data!.eventsInterestedCount}",
                      ),
                      interestedWidget(
                        height: 36,
                        theme: theme,
                        context: context,
                        text:
                            "Ongoing users ${controller.eventDetail!.data!.eventsGoingCount}",
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
            const SizedBox(height: 20),
            if (controller.eventDetail!.data!.rating != null &&
                controller.eventDetail!.data!.rating!.isNotEmpty &&
                API().sp.read("role") == "eventManager")
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TSectionHeading(
                      title:
                          "Reviews (${controller.eventDetail!.data!.rating!.length})",
                      showActionButton: false,
                      onPressed: () {},
                    ),
                    IconButton(
                      onPressed: () {
                        Get.toNamed(Routes.ratingScreen);
                      },
                      icon: const Icon(Iconsax.arrow_right_3),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  List<String> testing = [
    "tes",
    "test",
    "test1",
    "test2",
    "test3",
    "test4",
    "test5",
    "test6",
    "test7",
    "test8",
    "test9",
    "test10",
    "tes",
    "test",
    "test1",
    "test2",
    "test3",
    "test4",
    "test5",
    "test6",
    "test7",
    "test8",
    "test9",
    "test10",
  ];

  pw.Widget upcomingPDfWidgets(
    ThemeData theme,
    pw.Context context,
    EventController controller,
    pw.Font roboto,
  ) {
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(horizontal: 0.0, vertical: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Padding(
            padding: pw.EdgeInsets.symmetric(horizontal: 12.0),
            child: pw.Column(
              children: [
                /// Event Status
                pw.Row(
                  children: [
                    pw.Text(
                      "Status",
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Spacer(),
                    pw.Text(
                      controller.eventDetail!.data!.status!.toString(),
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.normal,
                      ),
                    ),
                  ],
                ),

                /// Account delete check
                if (_controller.eventDetail!.data!.user?.isDelete != null)
                  pw.Row(
                    children: [
                      pw.Text(
                        "Account:",
                        style: pw.TextStyle(
                          fontSize: 15,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Spacer(),
                      pw.Text(
                        "Delete Account",
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.normal,
                        ),
                      ),
                    ],
                  ),

                /// Venue Location
                _controller.eventDetail!.data!.venue == null
                    ? pw.SizedBox.shrink()
                    : pw.Row(
                        children: [
                          pw.Text(
                            "Venue Location",
                            style: pw.TextStyle(
                              fontSize: 15,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                          pw.Spacer(),
                          pw.Text(
                            _controller.eventDetail!.data!.venue?.location
                                    ?.trim() ??
                                '',
                            maxLines: 2,
                            overflow: pw.TextOverflow.visible,
                            style: pw.TextStyle(
                              fontSize: 12,
                              fontWeight: pw.FontWeight.normal,
                            ),
                          ),
                        ],
                      ),

                /// Event Name
                pw.Row(
                  children: [
                    pw.Text(
                      "Event Name",
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Spacer(),
                    pw.Text(
                      _controller.eventDetail!.data!.eventTitle!,
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.normal,
                      ),
                    ),
                  ],
                ),

                // Start  Time
                pw.Row(
                  children: [
                    pw.Text(
                      "Start Time",
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Spacer(),
                    pw.Text(
                      DateFormat('HH:mm').format(
                        controller.eventDetail!.data!.startDateTime!,
                      ),
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.normal,
                      ),
                    ),
                  ],
                ),

                // End Time
                pw.Row(
                  children: [
                    pw.Text(
                      "End Time",
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Spacer(),
                    pw.Text(
                      DateFormat('HH:mm').format(
                        controller.eventDetail!.data!.endDateTime!,
                      ),
                      style: pw.TextStyle(
                        fontSize: 12,
                        fontWeight: pw.FontWeight.normal,
                      ),
                    ),
                  ],
                ),
                if (controller.eventDetail!.data!.comment != null)
                  // Event Comments
                  pw.Row(
                    children: [
                      pw.Text(
                        "Event Comments",
                        style: pw.TextStyle(
                          fontSize: 15,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Spacer(),
                      pw.Text(
                        controller.eventDetail!.data!.comment!,
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                if (controller.eventDetail!.data!.about != null)
                  // Event About
                  pw.Row(
                    children: [
                      pw.Text(
                        "Event About",
                        style: pw.TextStyle(
                          fontSize: 15,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Spacer(),
                      pw.Text(
                        controller.eventDetail!.data!.about!,
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                if (controller.eventDetail!.data!.themeOfEvent.toString() !=
                        "null" ||
                    controller.eventDetail!.data!.themeOfEvent != null)
                  // Event Theme
                  pw.Row(
                    children: [
                      pw.Text(
                        "Event Theme",
                        style: pw.TextStyle(
                          fontSize: 15,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Spacer(),
                      pw.Text(
                        controller.eventDetail!.data!.themeOfEvent!,
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.normal,
                        ),
                      ),
                    ],
                  ),
                if (controller.eventDetail!.data!.featuring != null ||
                    controller.eventDetail!.data!.featuring == "null")
                  // Event Theme
                  pw.Row(
                    children: [
                      pw.Text(
                        "Featuring",
                        style: pw.TextStyle(
                          fontSize: 15,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Spacer(),
                      pw.Text(
                        controller.eventDetail!.data!.featuring!,
                        style: pw.TextStyle(
                          fontSize: 12,
                          fontWeight: pw.FontWeight.normal,
                        ),
                      ),
                    ],
                  ),

                if (controller.eventDetail!.data!.services != null &&
                    controller.eventDetail!.data!.services!.isNotEmpty)
                  // Event Servies
                  pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        "Services",
                        style: pw.TextStyle(
                          fontSize: 15,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      pw.Spacer(),
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        mainAxisAlignment: pw.MainAxisAlignment.start,
                        children: controller.eventDetail!.data!.services!
                            .map(
                              (e) => pw.Row(
                                crossAxisAlignment:
                                    pw.CrossAxisAlignment.center,
                                mainAxisAlignment: pw.MainAxisAlignment.center,
                                children: [
                                  pw.Text(
                                    e.eventItem?.name ?? "",
                                    style: pw.TextStyle(fontSize: 12),
                                  ),
                                  pw.Align(
                                    alignment: pw.Alignment.bottomCenter,
                                    child: pw.Text(
                                      "  •",
                                      style: pw.TextStyle(
                                        fontSize: 15,
                                        font: roboto,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ),

                if (controller.eventDetail!.data!.hardwareProvide != null &&
                    controller.eventDetail!.data!.hardwareProvide!.isNotEmpty)
                  pw.SizedBox(height: 10),

                // Event Hardware
                pw.Row(
                  children: [
                    pw.Text(
                      "Hardware Provided",
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Spacer(),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      mainAxisAlignment: pw.MainAxisAlignment.start,
                      children: controller.eventDetail!.data!.hardwareProvide!
                          .map(
                            (e) => pw.Column(
                              children: [
                                pw.Row(
                                  crossAxisAlignment:
                                      pw.CrossAxisAlignment.center,
                                  mainAxisAlignment:
                                      pw.MainAxisAlignment.center,
                                  children: [
                                    pw.Text(
                                      e.name ?? "",
                                      style: pw.TextStyle(fontSize: 12),
                                    ),
                                    pw.Align(
                                      alignment: pw.Alignment.bottomCenter,
                                      child: pw.Text(
                                        "  •",
                                        style: pw.TextStyle(
                                          fontSize: 15,
                                          font: roboto,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),

                if (controller.eventDetail!.data!.musicGenre != null &&
                    controller.eventDetail!.data!.musicGenre!.isNotEmpty)
                  pw.SizedBox(height: 10),
                // Music Genre
                pw.Row(
                  children: [
                    pw.Text(
                      "Music Genre",
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Spacer(),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      mainAxisAlignment: pw.MainAxisAlignment.start,
                      children: controller.eventDetail!.data!.musicGenre!
                          .map(
                            (e) => pw.Column(
                              children: [
                                pw.Row(
                                  crossAxisAlignment:
                                      pw.CrossAxisAlignment.center,
                                  mainAxisAlignment:
                                      pw.MainAxisAlignment.center,
                                  children: [
                                    pw.Text(
                                      e.name ?? "",
                                      style: pw.TextStyle(fontSize: 12),
                                    ),
                                    pw.Align(
                                      alignment: pw.Alignment.bottomCenter,
                                      child: pw.Text(
                                        "  •",
                                        style: pw.TextStyle(
                                          fontSize: 15,
                                          font: roboto,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),

                if (controller.eventDetail!.data!.eventMusicChoiceTags !=
                        null &&
                    controller
                        .eventDetail!.data!.eventMusicChoiceTags!.isNotEmpty)
                  pw.SizedBox(height: 10),
                // Music Choice
                pw.Row(
                  children: [
                    pw.Text(
                      "Music Choice",
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Spacer(),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      mainAxisAlignment: pw.MainAxisAlignment.start,
                      children: controller
                          .eventDetail!.data!.eventMusicChoiceTags!
                          .map(
                            (e) => pw.Row(
                              crossAxisAlignment: pw.CrossAxisAlignment.center,
                              mainAxisAlignment: pw.MainAxisAlignment.center,
                              children: [
                                pw.Text(
                                  e.musicChoiceItems?.name ?? "",
                                  style: pw.TextStyle(fontSize: 12),
                                ),
                                pw.Align(
                                  alignment: pw.Alignment.bottomCenter,
                                  child: pw.Text(
                                    "  •",
                                    style: pw.TextStyle(
                                      fontSize: 15,
                                      font: roboto,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),

                if (controller.eventDetail!.data!.eventActivityChoiceTags !=
                        null &&
                    controller
                        .eventDetail!.data!.eventActivityChoiceTags!.isNotEmpty)
                  pw.SizedBox(height: 10),
                // Music Choice
                pw.Row(
                  children: [
                    pw.Text(
                      "Activity Choice",
                      style: pw.TextStyle(
                        fontSize: 15,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Spacer(),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      mainAxisAlignment: pw.MainAxisAlignment.start,
                      children: controller
                          .eventDetail!.data!.eventActivityChoiceTags!
                          .map(
                            (e) => pw.Row(
                              crossAxisAlignment: pw.CrossAxisAlignment.center,
                              mainAxisAlignment: pw.MainAxisAlignment.center,
                              children: [
                                pw.Text(
                                  e.activityChoiceItems?.name ?? "",
                                  style: pw.TextStyle(fontSize: 12),
                                ),
                                pw.Align(
                                  alignment: pw.Alignment.bottomCenter,
                                  child: pw.Text(
                                    "  •",
                                    style: pw.TextStyle(
                                      fontSize: 15,
                                      font: roboto,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                          .toList(),
                    ),
                  ],
                ),

                // // Rating
                // if (controller.eventDetail!.data!.rating != null &&
                //     controller.eventDetail!.data!.rating!.isNotEmpty)
                //   pw.Row(children: [
                //     pw.Text("Rating",
                //         style: pw.TextStyle(
                //             fontSize: 15, fontWeight: pw.FontWeight.bold)),
                //   ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  downloadEventDetails(
    ThemeData theme,
    BuildContext context,
    EventController controller,
  ) async {
    final pdf = pw.Document();
    final ttf = await rootBundle.load("assets/fonts/Roboto-Regular.ttf");
    final roboto = pw.Font.ttf(ttf);
    pdf.addPage(
      pw.Page(
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Center(
                child: pw.Text(
                  "Event Report",
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.SizedBox(height: 20),
              upcomingPDfWidgets(theme, context, controller, roboto),
            ],
          );
        },
      ),
    );

    // Save file to device

    var id = DateTime.now().millisecondsSinceEpoch;

    await downloadPdf("Venue_Events_Report$id.pdf", pdf);
  }

  Future<void> downloadPdf(String fileName, pw.Document pdf) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final fullPath = '${directory.path}/$fileName';
      final file = File(fullPath);
      await file.writeAsBytes(await pdf.save());
      await OpenFile.open(fullPath);
      bottomToast(text: "Pdf Downloaded Successfully!");
    } catch (e) {
      print(e);
      bottomToast(text: "Downloaded Failed!");
    }
  }

  showDownloadPdfNotification(int rand) async {
    FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
        FlutterLocalNotificationsPlugin();

    flutterLocalNotificationsPlugin.show(
      id: rand,
      title: "Groovkin",
      body: "Pdf Downloaded Successfully!",
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'DemoTestChannel',
          'High Importance Notifications',
          icon: '@mipmap/ic_launcher',
          enableVibration: false,
          importance: Importance.high,
          onlyAlertOnce: true,
          maxProgress: 100,
          channelShowBadge: false,
        ),
      ),
    );
  }

  eventDateTime({
    theme,
    context,
    text,
    img,
    bool icon = false,
    Color? iconClr,
    Color? iconBgClr,
    double? iconSize,
    Color? textClr,
    IconData? iconData,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: iconBgClr ?? theme.primaryColor,
            child: icon == false
                ? ImageIcon(
                    AssetImage(img ?? "assets/clock2.png"),
                    color: iconClr ?? DynamicColor.grayClr,
                    size: iconSize ?? 21,
                  )
                : Icon(
                    iconData ?? Icons.location_on_sharp,
                    color: iconClr ?? DynamicColor.grayClr,
                    size: iconSize ?? 21,
                  ),
          ),
          SizedBox(
            width: Get.width / 1.3,
            child: Padding(
              padding: const EdgeInsets.only(left: 6.0),
              child: Text(
                text ?? "04:00pm to 10:00pm",
                style: poppinsRegularStyle(
                  fontSize: 12,
                  context: context,
                  color: textClr ??
                      (isDark(context)
                          ? DynamicColor.whiteClr
                          : theme.primaryColor),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  customWidget(context, theme, {title, value}) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              title ?? "Event Comments",
              style: poppinsRegularStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                context: context,
                underline: true,
                color: theme.primaryColor,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: poppinsRegularStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                context: context,
                underline: true,
                color: isDark(context)
                    ? DynamicColor.whiteClr.withValues(alpha: 0.6)
                    : Colors.black,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
