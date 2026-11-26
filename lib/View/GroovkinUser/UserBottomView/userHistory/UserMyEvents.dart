// ignore_for_file: prefer_const_literals_to_create_immutables

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Components/button.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/customEventWidget.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/analytics/listener_event_navigation.dart';
import 'package:groovkin/analytics/listener_tracking.dart';
import 'package:groovkin/View/bottomNavigation/event_feed_cache.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/organizerHomeModel/alleventsModel.dart';
import 'package:intl/intl.dart';

/// Venue is optional. An empty subtitle keeps the card without a made-up name.
String _venueSubtitle(EventData event) {
  final name = event.venue?.venueName?.trim();
  if (name == null || name.isEmpty) return '';
  return name;
}

/// Header body below the status bar: title, tab row, filter icon, and gaps.
/// The previous 140px slot was 18px shorter than those children, so the
/// header [Column] overflowed whenever the status bar did not add the slack.
const double _myEventsHeaderBodyHeight = 160;

class MyEventsScreen extends StatefulWidget {
  const MyEventsScreen({super.key});

  @override
  State<MyEventsScreen> createState() => _MyEventsScreenState();
}

class _MyEventsScreenState extends State<MyEventsScreen> {
  RxInt tabValue = 0.obs;
  RxBool showFilter = false.obs;

  @override
  void initState() {
    super.initState();
    tabValue.value = 0;
    homeController.selectedFilters.value = 0;
  }

  RxBool recommendedVal = false.obs;
  final HomeController homeController = Get.find<HomeController>();

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(_myEventsHeaderBodyHeight),
          child: SafeArea(
            bottom: false,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12.0),
                child: Center(
                  child: Text(
                    "My Events",
                    style: poppinsMediumStyle(
                      fontSize: 17,
                      color: theme.primaryColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(
                height: 10,
              ),
              TabBar(
                unselectedLabelStyle:
                    poppinsMediumStyle(fontSize: 14, context: context),
                labelStyle: poppinsMediumStyle(
                    fontSize: 14,
                    context: context,
                    color: DynamicColor.grayClr.withValues(alpha: 0.5)),
                labelPadding: const EdgeInsets.all(6),
                indicatorPadding: const EdgeInsets.all(10),
                indicatorColor: Colors.transparent,
                indicator: const BoxDecoration(color: Colors.white),
                onTap: (v) {
                  homeController.selectedFilters.value = 0;
                  homeController.cancelledVal.value = false;
                  homeController.recommendedVal.value = false;
                  tabValue.value = v;
                  showFilter.value = false;
                },
                padding: const EdgeInsets.symmetric(horizontal: 12.0),
                tabs: [
                  Tab(
                    child: Obx(
                      () => CustomButton(
                        borderClr: Colors.transparent,
                        color2: DynamicColor.lightBlackClr,
                        color1: DynamicColor.lightBlackClr,
                        backgroundClr: tabValue.value == 0 ? true : false,
                        text: "Upcoming",
                      ),
                    ),
                  ),
                  Tab(
                    child: Obx(
                      () => CustomButton(
                        borderClr: Colors.transparent,
                        backgroundClr: tabValue.value == 1 ? true : false,
                        color2: DynamicColor.lightBlackClr,
                        color1: DynamicColor.lightBlackClr,
                        text: "History",
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(
                height: 5,
              ),
              GestureDetector(
                onTap: () {
                  showFilter.value = !showFilter.value;
                  // Get.toNamed(Routes.searchFilterScreen);
                },
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10.0),
                    child: ImageIcon(
                      const AssetImage("assets/filterIcons.png"),
                      color: theme.primaryColor,
                    ),
                  ),
                ),
              )
            ],
            ),
          ),
        ),
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          child: Stack(
            alignment: Alignment.topRight,
            children: [
              const TabBarView(

                physics: NeverScrollableScrollPhysics(),
                children: [

                  UpcomingEvent(),
                  HistoryTab(),
                ],
              ),
              GetBuilder<HomeController>(builder: (controller) {
                return Obx(() => Visibility(
                      visible: showFilter.value,
                      child: GestureDetector(
                        onTap: () {
                          controller.selectedFilters.value = 0;
                        },
                        child: Container(
                          // height: tabValue.value == 0 ? 220 : 150,
                          width: Get.width / 2,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 12),
                          decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: DynamicColor.whiteClr),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              ..._buildFilterOptions(
                                context: context,
                                theme: theme,
                                controller: controller,
                                tabValue: tabValue.value,
                                showFilter: showFilter,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ));
              }),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildFilterOptions({
    required BuildContext context,
    required ThemeData theme,
    required HomeController controller,
    required int tabValue,
    required RxBool showFilter,
  }) {
    final upcomingOptions = <({String label, String? filter, int index})>[
      (label: "All Upcoming", filter: null, index: 0),
      (label: "This Week", filter: "this_week", index: 1),
      (label: "Next 7 Days", filter: "next_7_days", index: 2),
      (label: "1+ Month Away", filter: "one_month_plus", index: 3),
    ];
    final historyOptions = <({String label, String filter, int index})>[
      (label: "Recent (Last 7 Days)", filter: "recent", index: 0),
      (label: "Past Week", filter: "past_week", index: 1),
      (label: "Older Than 1 Month", filter: "older_than_month", index: 2),
    ];

    final options = tabValue == 0
        ? upcomingOptions
            .map((o) => (label: o.label, filter: o.filter, index: o.index))
            .toList()
        : historyOptions
            .map((o) =>
                (label: o.label, filter: o.filter as String?, index: o.index))
            .toList();

    return [
      for (var i = 0; i < options.length; i++) ...[
        if (i > 0) const SizedBox(height: 5),
        GestureDetector(
          onTap: () async {
            final option = options[i];
            controller.selectedFilters.value = option.index;
            showFilter.value = false;
            if (tabValue == 0) {
              await controller.getRecommended(
                url: "user-upcoming-events",
                filter: option.filter,
              );
              return;
            }
            if (controller.recommendedVal.value == true) {
              await controller.userPastEventHistory(filter: option.filter);
            }
            if (controller.cancelledVal.value == true) {
              await controller.cancelEventUserHistory(filter: option.filter);
            }
          },
          child: Container(
            width: Get.width,
            height: 35,
            padding: const EdgeInsets.only(left: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: controller.selectedFilters.value != options[i].index
                  ? Colors.transparent
                  : DynamicColor.yellowClr,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                options[i].label,
                style: poppinsMediumStyle(
                  fontSize: 14,
                  color: theme.scaffoldBackgroundColor,
                  context: context,
                ),
              ),
            ),
          ),
        ),
      ],
    ];
  }
}

///>>>>>>>>>>>>history tab

class HistoryTab extends StatefulWidget {
  const HistoryTab({super.key});

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  late HomeController controller;

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<HomeController>()) {
      controller = Get.find<HomeController>();
    } else {
      controller = Get.put(HomeController());
    }
  }

  // RxBool ongoingVal = false.obs;

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return GetBuilder<HomeController>(builder: (controller) {
      return SingleChildScrollView(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10.0),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: DynamicColor.darkGrayClr),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          "Past Events",
                          style: poppinsMediumStyle(
                            fontSize: 14,
                            context: context,
                            color: theme.primaryColor,
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            controller.selectedFilters.value = 0;
                            if (controller.recommendedVal.value == false) {
                              controller.userPastEventHistory(filter: "recent");
                              controller.recommendedVal.value = true;
                            } else {
                              controller.recommendedVal.value = false;
                              controller.update();
                            }
                            controller.update();
                          },
                          child: Icon(
                            controller.recommendedVal.value == false
                                ? Icons.keyboard_arrow_down
                                : Icons.keyboard_arrow_up_outlined,
                            size: 35,
                            color: theme.primaryColor,
                          ),
                        ),
                      ],
                    ),
                    controller.getUserHistoryLoader.value == false
                        ? const SizedBox.shrink()
                        : Visibility(
                            visible: controller.recommendedVal.value,
                            child:
                                controller.userPastHistory == null ||
                                        controller.userPastHistory!.data!.data!
                                            .isEmpty
                                    ? noData(theme: theme, context: context)
                                    : Column(
                                        children: [
                                          ListView.builder(
                                            itemCount: controller
                                                        .userPastHistory!
                                                        .data!
                                                        .data!
                                                        .length >
                                                    4
                                                ? 4
                                                : controller.userPastHistory!
                                                    .data!.data!.length,
                                            shrinkWrap: true,
                                            padding: EdgeInsets.zero,
                                            physics:
                                                const NeverScrollableScrollPhysics(),
                                            itemBuilder:
                                                (BuildContext context, index) {
                                              EventData singleEventData =
                                                  controller.userPastHistory!
                                                      .data!.data![index];
                                              return userCustomEvent(
                                                  isDelete: singleEventData
                                                              .user?.isDelete ==
                                                          null
                                                      ? false
                                                      : true,
                                                  dayy: DateFormat.MMM().format(
                                                      singleEventData
                                                          .startDateTime!),
                                                  datee:
                                                      "${singleEventData.startDateTime!.day}\n",
                                                  networkImg:
                                                      singleEventData.bannerImage == null
                                                          ? false
                                                          : true,
                                                  img: singleEventData
                                                      .bannerImage?.mediaPath
                                                      .toString(),
                                                  title: singleEventData.eventTitle
                                                      .toString(),
                                                  location:
                                                      singleEventData.location,
                                                  subtitle: _venueSubtitle(
                                                      singleEventData),
                                                  onTap: () {
                                                    openListenerEventDetails(
                                                      eventId:
                                                          singleEventData.id,
                                                      surface: ListenerSurface
                                                          .eventList,
                                                      organizerUserId:
                                                          singleEventData.userId,
                                                      saveDraft: singleEventData
                                                          .saveDraft,
                                                      status: singleEventData
                                                          .status,
                                                      isCancel: true,
                                                    );
                                                  },
                                                  context: context,
                                                  theme: theme);
                                            },
                                          ),
                                          CustomButton(
                                            onTap: () {
                                              Get.toNamed(
                                                  Routes
                                                      .viewAllRecommendedScreen,
                                                  arguments: {
                                                    "urlText": "past-events",
                                                    "appBarText":
                                                        "All Past Event"
                                                  });
                                            },
                                            borderClr: Colors.transparent,
                                            text: "View All ",
                                          ),
                                        ],
                                      ),
                          ),
                  ],
                ),
              ),
            ),
            const SizedBox(
              height: 10,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10.0),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    color: DynamicColor.darkGrayClr),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          "Cancelled Events",
                          style: poppinsMediumStyle(
                            fontSize: 14,
                            context: context,
                            color: theme.primaryColor,
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            controller.selectedFilters.value = 0;
                            if (controller.cancelledVal.value == false) {
                              controller.cancelEventUserHistory(
                                  filter: "recent");
                              controller.cancelledVal.value = true;
                            } else {
                              controller.cancelledVal.value = false;
                              controller.update();
                            }
                            controller.update();
                          },
                          child: Icon(
                            controller.cancelledVal.value == false
                                ? Icons.keyboard_arrow_down
                                : Icons.keyboard_arrow_up_outlined,
                            size: 35,
                            color: theme.primaryColor,
                          ),
                        ),
                      ],
                    ),
                    controller.cancelEventUserHistoryLoader.value == false
                        ? const SizedBox.shrink()
                        : Visibility(
                            visible: controller.cancelledVal.value,
                            child: controller.cancelEventData == null ||
                                    controller
                                        .cancelEventData!.data!.data!.isEmpty
                                ? noData(theme: theme, context: context)
                                : Column(
                                    children: [
                                      ListView.builder(
                                          itemCount: controller.cancelEventData!
                                                      .data!.data!.length >
                                                  4
                                              ? 4
                                              : controller.cancelEventData!
                                                  .data!.data!.length,
                                          shrinkWrap: true,
                                          padding: EdgeInsets.zero,
                                          physics:
                                              const NeverScrollableScrollPhysics(),
                                          itemBuilder:
                                              (BuildContext context, index) {
                                            EventData singleEventData =
                                                controller.cancelEventData!
                                                    .data!.data![index];
                                            return userCustomEvent(
                                                isDelete: singleEventData
                                                            .user?.isDelete ==
                                                        null
                                                    ? false
                                                    : true,
                                                dayy:
                                                    DateFormat
                                                            .MMM()
                                                        .format(
                                                            singleEventData
                                                                .startDateTime!),
                                                datee:
                                                    "${singleEventData.startDateTime!.day}\n",
                                                networkImg:
                                                    singleEventData.bannerImage == null
                                                        ? false
                                                        : true,
                                                img:
                                                    singleEventData
                                                        .bannerImage?.mediaPath
                                                        .toString(),
                                                title: singleEventData.eventTitle
                                                    .toString(),
                                                location:
                                                    singleEventData.location,
                                                subtitle: _venueSubtitle(
                                                    singleEventData),
                                                onTap: () {
                                                    openListenerEventDetails(
                                                      eventId:
                                                          singleEventData.id,
                                                      surface: ListenerSurface
                                                          .eventList,
                                                      organizerUserId:
                                                          singleEventData.userId,
                                                      saveDraft: singleEventData
                                                          .saveDraft,
                                                      status: singleEventData
                                                          .status,
                                                    );
                                                },
                                                context: context,
                                                theme: theme);
                                          }),
                                      CustomButton(
                                        onTap: () {
                                          Get.toNamed(
                                              Routes.viewAllRecommendedScreen,
                                              arguments: {
                                                "urlText": "cancelled-events",
                                                "appBarText": "All Past Event"
                                              });
                                        },
                                        borderClr: Colors.transparent,
                                        text: "View All ",
                                      ),
                                    ],
                                  ),
                          ),
                  ],
                ),
              ),
            ),
            const SizedBox(
              height: kToolbarHeight,
            )
          ],
        ),
      );
    });
  }
}

///>>>>>>>>>>>>>>>>>>>>>>>>>>>>> upComing
class UpcomingEvent extends StatefulWidget {
  const UpcomingEvent({super.key});

  @override
  State<UpcomingEvent> createState() => _UpcomingEventState();
}

class _UpcomingEventState extends State<UpcomingEvent> {
  late HomeController _controller;
  RxBool recommendedVal = true.obs;

  // HomeController _controller = Get.find();

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<HomeController>()) {
      _controller = Get.find<HomeController>();
    } else {
      _controller = Get.put(HomeController());
    }
  }

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return NotificationListener<ScrollNotification>(
      onNotification: (scrollNotification) {
        if (scrollNotification.metrics.pixels ==
            scrollNotification.metrics.maxScrollExtent) {
          final upcoming =
              _controller.feedPage(EventFeedCache.upcomingFeed);
          if (upcoming?.data?.nextPageUrl != null) {
            if (_controller.newsFeedWait == false) {
              _controller.newsFeedWait = true;
              Future.delayed(const Duration(seconds: 2), () {
                _controller.newsFeedWait = false;
              });
              _controller.getRecommended(
                url: EventFeedCache.upcomingFeed,
                fullUrl: upcoming!.data!.nextPageUrl,
              );
              return true;
            }
          }
          return false;
        }
        return false;
      },
      child: GetBuilder<HomeController>(initState: (v) {
        _controller.selectedFilters.value = 0;
        _controller.getRecommended(url: "user-upcoming-events");
      }, builder: (controller) {
        final upcomingRows =
            controller.feedPage(EventFeedCache.upcomingFeed)?.data?.data ??
                const <EventData>[];
        return controller.getRecommendedLoader.value == false
            ? const SizedBox.shrink()
            : upcomingRows.isEmpty
                ? API().sp.read("role") == "User"
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            controller.selectedFilters.value == 0
                                ? "No upcoming events yet. Events you mark as Going will show here."
                                : "No events in this filter. Try “All Upcoming” to see every Going event.",
                            style: poppinsMediumStyle(
                              fontSize: 16,
                              context: context,
                              color: theme.primaryColor,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : noData(context: context, theme: theme)
                : Align(
                    alignment: Alignment.topCenter,
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        12,
                        8,
                        12,
                        8 + MediaQuery.paddingOf(context).bottom,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: DynamicColor.darkGrayClr),
                        child: ListView.builder(
                            itemCount: upcomingRows.length,
                            shrinkWrap: true,
                            padding: EdgeInsets.zero,
                            physics: const NeverScrollableScrollPhysics(),
                            itemBuilder: (BuildContext context, index) {
                              EventData singleEventData = upcomingRows[index];
                              return userCustomEvent(
                                  isDelete:
                                      singleEventData.user?.isDelete == null
                                          ? false
                                          : true,
                                  dayy: DateFormat.MMM()
                                      .format(singleEventData.startDateTime!),
                                  datee:
                                      "${singleEventData.startDateTime!.day}\n",
                                  networkImg:
                                      singleEventData.bannerImage == null
                                          ? false
                                          : true,
                                  img: singleEventData.bannerImage?.mediaPath
                                      .toString(),
                                  title: singleEventData.eventTitle.toString(),
                                  location: singleEventData.location,
                                  subtitle: _venueSubtitle(singleEventData),
                                  onTap: () {
                                    openListenerEventDetails(
                                      eventId: singleEventData.id,
                                      surface: ListenerSurface.eventList,
                                      organizerUserId: singleEventData.userId,
                                      saveDraft: singleEventData.saveDraft,
                                      status: singleEventData.status,
                                    );
                                  },
                                  context: context,
                                  theme: theme);
                            }),
                      ),
                    ),
                  );
      }),
    );
  }
}

// ///Upcoming Event
//
// class UpComingEventView extends StatefulWidget {
//   UpComingEventView({Key? key,this.historyVal,this.selectedValue = 12}) : super(key: key);
//
//   bool? historyVal = true;
//   int selectedValue = 12;
//
//   @override
//   State<UpComingEventView> createState() => _UpComingEventViewState();
// }
//
// class _UpComingEventViewState extends State<UpComingEventView> {
//
//   String? status;
//
//   @override
//   void initState() {
//     // TODO: implement initState
//     super.initState();
//     if(widget.selectedValue == 0){
//       status = "upcoming";
//     }else if(widget.selectedValue == 3){
//       status = "Finished";
//     }else if (widget.selectedValue == 4){
//       status = "Cancel";
//     }
//   }
//
//   RxBool recommendedVal= false.obs;
//
//   @override
//   Widget build(BuildContext context) {
//     var theme = Theme.of(context);
//     return ListView.builder(itemBuilder: (BuildContext context,index){
//
//         GestureDetector(
//         onTap: (){
//           Get.toNamed(Routes.userEventDetailsScreen,
//           arguments: {
//             "notify": false,
//             "appBarTitle": "Event Preview",
//             "statusText": status,
//           }
//           );
//         },
//         child: Padding(
//           padding: EdgeInsets.symmetric(horizontal: 12.0,vertical: 8),
//           child: Column(
//             children: [
//               Container(
//                 height: kToolbarHeight*2.2,
//                 width: Get.width,
//                 decoration: BoxDecoration(
//                   image: DecorationImage(
//                     image: AssetImage("assets/event1.png"),
//                     fit: BoxFit.fill
//                   )
//                 ),
//                 child: Column(
//                   mainAxisAlignment: MainAxisAlignment.spaceBetween,
//                   children: [
//                     widget.historyVal==true?  Align(
//                       alignment: Alignment.topLeft,
//                       child: Container(
//                         width: 60,
//                         height: 23,
//                         decoration: BoxDecoration(
//                           color: DynamicColor.finishedTextClr,
//                             borderRadius: BorderRadius.only(
//                               topLeft: Radius.circular(6),
//                               bottomRight: Radius.circular(8),
//                             )
//                         ),
//                         child: Center(
//                           child: Text("Finished",
//                             style: poppinsRegularStyle(
//                               fontSize: 10,
//                               color: color: theme.primaryColor,
//                               context: context,
//                             ),
//                           ),
//                         ),
//                       ),
//                     ):SizedBox.shrink(),
//                     Padding(
//                       padding: EdgeInsets.only(right: 10),
//                       child: Align(
//                         alignment: Alignment.topRight,
//                         // child: Container(
//                         //   height: 45,
//                         //   width: 50,
//                         //   decoration: BoxDecoration(
//                         //       shape: BoxShape.circle,
//                         //       color: DynamicColor.darkGrayClr.withValues(0.6),
//                         //       border: Border.all(color: color: theme.primaryColor,)
//                         //   ),
//                         //   child: Column(
//                         //     mainAxisAlignment: MainAxisAlignment.center,
//                         //     children: [
//                         //       Text('17',style: poppinsRegularStyle(fontSize: 11,context: context,color: DynamicColor.pinkClr),),
//                         //       Text('june',
//                         //         style: poppinsRegularStyle(fontSize: 11,context: context,color: color: theme.primaryColor,
//                         //             fontWeight: FontWeight.w600),)
//                         //     ],
//                         //   ),
//                         // ),
//                         child: eventDateWidget(theme: theme),
//                       ),
//                     ),
//                     Padding(padding: EdgeInsets.symmetric(vertical: 6),
//                     child: locationWidget(verticalPadding:4,theme: theme,context: context, bgClr: DynamicColor.blackClr),
//                     )
//                   ],
//                 ),
//               ),
//               Container(
//                 width: double.infinity,
//                 padding: EdgeInsets.symmetric(vertical: 8),
//                 decoration: BoxDecoration(
//                   border: Border.all(color: DynamicColor.lightWhite),
//                   borderRadius: BorderRadius.circular(10),
//                   // borderRadius: BorderRadius.only(
//                   //   bottomRight: Radius.circular(8),
//                   //   bottomLeft: Radius.circular(8),
//                   // ),
//                   image: DecorationImage(
//                       image: AssetImage("assets/grayClor.png"),
//                       fit: BoxFit.fill
//                   ),
//                 ),
//                 child: Column(
//                   mainAxisAlignment: MainAxisAlignment.spaceEvenly,
//                   children: [
//                     Text("90’s Grunge and Bowling",
//                       style: poppinsMediumStyle(
//                           fontSize: 16,
//                           context: context,
//                           color: theme.primaryColor,
//                       ),
//                     ),
//                     Text("The Burning Cactus",
//                       style: poppinsMediumStyle(
//                           fontSize: 12,
//                           context: context,
//                           color: DynamicColor.grayClr
//                       ),
//                     )
//                   ],
//                 ),
//               )
//             ],
//           ),
//         ),
//       );
//     });
//   }
// }
