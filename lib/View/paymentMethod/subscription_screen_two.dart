import 'dart:developer';
import 'dart:io';
import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/button.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/View/authView/autController.dart';
import 'package:groovkin/View/bottomNavigation/homeController.dart';
import 'package:groovkin/billing/revenue_cat_gate.dart';
import 'package:groovkin/utils/constant.dart';
import 'package:intl/intl.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../model/single_ton_data.dart';

class SubscriptionScreenTwo extends StatefulWidget {
  const SubscriptionScreenTwo({super.key});

  @override
  State<SubscriptionScreenTwo> createState() => _SubscriptionScreenTwoState();
}

class _SubscriptionScreenTwoState extends State<SubscriptionScreenTwo> {
  late AuthController controller;

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<AuthController>()) {
      controller = Get.find<AuthController>();
    } else {
      controller = Get.put(AuthController());
    }
    controller.restore();
    controller.initPlatformState();
  }

  @override
  Widget build(BuildContext context) {
    return GetBuilder<AuthController>(
      builder: (controller) {
        return SubscriptionClass(
          customerInfo: controller.customerInfo,
        );
      },
    );
  }
}

class SubscriptionClass extends StatefulWidget {
  final CustomerInfo? customerInfo;
  const SubscriptionClass({super.key, this.customerInfo});

  @override
  State<SubscriptionClass> createState() => _SubscriptionClassState();
}

class _SubscriptionClassState extends State<SubscriptionClass> {
  late AuthController controller;
  late HomeController homeController;

  Offerings? _offerings;
  List<Package> availablePackages = [];
  RxString? productId = "".obs;

  List<SubscriptionModel> subscriptionList = [
    SubscriptionModel(
      price: '\$2.99',
      plan: 'Monthly Plan',
      trial: '7 Days Free Trial',
      isSelected: true.obs,
    ),
    SubscriptionModel(
      price: '\$29.99',
      plan: 'Annual Plan',
      trial: '7 Days Free Trial',
      isSelected: false.obs,
    ),
  ];

  void fetchData() async {
    if (RevenueCatGate.block('getOfferings')) return;
    Offerings? offerings;
    try {
      offerings = await Purchases.getOfferings();
      log(offerings.current!.availablePackages.toString());
    } on PlatformException catch (e) {
      if (kDebugMode) {
        print(e);
      }
    } on SocketException catch (e) {
      if (kDebugMode) {
        print(e);
      }
    }

    if (!mounted) return;
    setState(() {
      if (offerings != null) {
        _offerings = offerings;
        availablePackages.addAll(_offerings!.current!.availablePackages);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<AuthController>()) {
      controller = Get.find<AuthController>();
    } else {
      controller = Get.put(AuthController());
    }
    if (Get.isRegistered<HomeController>()) {
      homeController = Get.find<HomeController>();
    } else {
      homeController = Get.put(HomeController());
    }
    fetchData();
  }

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          children: [
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemBuilder: (context, index) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GestureDetector(
                    onTap: () {
                      for (var i = 0; i < subscriptionList.length; i++) {
                        subscriptionList[i].isSelected.value = false;
                      }

                      subscriptionList[index].isSelected.value = true;
                      controller.selected.value = index;
                    },
                    child: Obx(
                      () => Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          gradient: LinearGradient(
                            colors: [
                              DynamicColor.darkGrayClr.withValues(alpha: 0.7),
                              DynamicColor.darkGrayClr,
                              DynamicColor.darkGrayClr.withValues(alpha: 0.2),
                              DynamicColor.darkGrayClr.withValues(alpha: 0.5),
                            ],
                            begin: Alignment.bottomLeft,
                            end: Alignment.topCenter,
                          ),
                          // color: Colors.grey[200],
                          // color: DynamicColor.darkGrayClr.withValues(0.7),
                          border: Border.all(
                            color:
                                subscriptionList[index].isSelected.value == true
                                    ? DynamicColor.yellowClr
                                    : Colors.grey,
                            width: 2,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Column(
                            children: [
                              Text(
                                subscriptionList[index].price,
                                style: poppinsRegularStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(
                                height: 10,
                              ),
                              Text(
                                // subscriptionList[index].trial,
                                subscriptionList[index].plan,
                                style: poppinsRegularStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontStyle: FontStyle.italic,
                                  fontWeight: FontWeight.w300,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
              itemCount: subscriptionList.length,
            ),
            const SizedBox(
              height: 15,
            ),
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: CustomButton(
                    borderClr: Colors.transparent,
                    color1: DynamicColor.blackClr,
                    color2: DynamicColor.blackClr,
                    onTap: () async {
                      if (RevenueCatGate.block('purchase')) return;
                      final entitlement =
                          widget.customerInfo?.entitlements.all[entitlementID];
                      if (entitlement?.isActive == true) {
                        return;
                      }
                      if (Platform.isAndroid) {
                        BotToast.showLoading();
                        final purchaseResult = await Purchases.purchase(
                                PurchaseParams.subscriptionOption(_offerings!
                                    .current!.availablePackages.reversed
                                    .toList()[controller.selected.value]
                                    .storeProduct
                                    .subscriptionOptions![0]))
                            .then((value) {
                          BotToast.closeAllLoading();
                          return value;
                        }).onError((error, _) {
                          if (error is PlatformException) {
                            BotToast.showText(
                                text: error.message ?? "Purchased Cancel");
                          }
                          BotToast.closeAllLoading();
                          throw Exception(error.toString());
                        });
                        final customerInfo = purchaseResult.customerInfo;

                        final isPro = customerInfo.entitlements.active
                            .containsKey(entitlementID);

                        if (isPro) {
                          appData.entitlementIsActive = customerInfo
                                  .entitlements.all[entitlementID]?.isActive ??
                              false;
                          controller.completePurchase(customerInfo);
                          controller.initPlatformState();
                          controller.update();
                        }
                      } else {
                        BotToast.showLoading();
                        final purchaseResult = await Purchases.purchase(
                                PurchaseParams.package(
                                    _offerings!.current!.availablePackages[
                                        controller.selected.value]))
                            .then((value) {
                          BotToast.closeAllLoading();
                          return value;
                        }).onError((error, _) {
                          BotToast.showText(text: "Purchased Cancel");
                          BotToast.closeAllLoading();
                          throw Exception(error.toString());
                        });
                        final customerInfo = purchaseResult.customerInfo;

                        final isPro = customerInfo.entitlements.active
                            .containsKey(entitlementID);

                        if (isPro) {
                          appData.entitlementIsActive = customerInfo
                                  .entitlements.all[entitlementID]?.isActive ??
                              false;
                          BotToast.closeAllLoading();
                          controller.completePurchase(customerInfo);
                          controller.initPlatformState();
                          controller.update();
                        }
                      }
                    },
                    style: poppinsMediumStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: theme.primaryColor,
                    ),
                    text: getSubscriptionText(widget.customerInfo),
                  ),
                ),
                const SizedBox(
                  height: 10,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  child: CustomButton(
                    borderClr: Colors.transparent,
                    color1: DynamicColor.blackClr,
                    color2: DynamicColor.blackClr,
                    onTap: () {
                      controller.restore();
                    },
                    style: poppinsMediumStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: theme.primaryColor,
                    ),
                    text: "Restore Subscription",
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String getSubscriptionText(CustomerInfo? info) {
    final entitlement = info?.entitlements.all[entitlementID];

    if (entitlement != null && entitlement.isActive == true) {
      return "Already Subscribed";
    } else if (entitlement != null &&
        entitlement.periodType == PeriodType.trial) {
      return "Start Trial";
    }

    //  else if (info != null && info.entitlements.all.isEmpty) {
    //   return "Start Trial";
    // }

    else {
      return "Subscribe";
    }
  }
}

class SubscriptionModel {
  String price;
  String plan;
  String trial;
  RxBool isSelected;

  SubscriptionModel({
    required this.price,
    required this.plan,
    required this.trial,
    required this.isSelected,
  });
}

class SubscrptionScreenCheck extends StatefulWidget {
  const SubscrptionScreenCheck({super.key});

  @override
  State<SubscrptionScreenCheck> createState() => _SubscrptionScreenCheckState();
}

class _SubscrptionScreenCheckState extends State<SubscrptionScreenCheck> {
  CustomerInfo? _customerInfo;
  // Offerings? _offerings;
  late HomeController homeController;
  RxString? productId = "".obs;

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<HomeController>()) {
      homeController = Get.find<HomeController>();
    } else {
      homeController = Get.put(HomeController());
    }
    // fetchData();
    initPlatform();
  }

  getSubInfo() {
    if (_customerInfo != null) {
      if (Platform.isAndroid) {
        productId!.value = _customerInfo!.activeSubscriptions.isNotEmpty &&
                _customerInfo!.activeSubscriptions[0] ==
                    "rc_premium_month:monthly"
            ? "Monthly"
            : "Yearly";
      } else {
        productId!.value = _customerInfo!.activeSubscriptions.isNotEmpty &&
                _customerInfo!.activeSubscriptions[0] == "rc_monthly"
            ? "Monthly"
            : "Yearly";
      }
    }
  }

  initPlatform() async {
    if (RevenueCatGate.block('getCustomerInfo')) return;
    CustomerInfo customerInfo = await Purchases.getCustomerInfo();
    _customerInfo = customerInfo;
    getSubInfo();
    EntitlementInfo? entitlementInfo =
        customerInfo.entitlements.all[entitlementID];
    appData.entitlementIsActive = entitlementInfo?.isActive ?? false;
    Future.delayed(const Duration(seconds: 1), () {
      homeController.update();
    });
    setState(() {});
  }

  // fetchData() async {
  //   Offerings? offerings;
  //   try {
  //     offerings = await Purchases.getOfferings();
  //   } on PlatformException catch (e) {
  //     if (kDebugMode) {
  //       print(e);
  //     }
  //   } on SocketException catch (e) {
  //     if (kDebugMode) {
  //       print(e);
  //     }
  //   }
  //   if (!mounted) return;
  //   setState(() {
  //     if (offerings != null) {
  //       _offerings = offerings;
  //     }
  //   });
  // }

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        centerTitle: true,
        title: Text(
          "Active Subscription",
          style: poppinsMediumStyle(
            fontSize: 17,
            context: context,
            color: theme.primaryColor,
          ),
        ),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(
                height: 20,
              ),
              Text(
                'Subscription Details',
                textAlign: TextAlign.center,
                style: poppinsMediumStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: DynamicColor.whiteClr,
                ),
              ),
              const SizedBox(
                height: 20,
              ),
              Container(
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  border: Border.all(color: DynamicColor.whiteClr),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(
                        height: 10,
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              'Subscription Type :',
                              textAlign: TextAlign.start,
                              style: poppinsMediumStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: DynamicColor.blackClr,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              productId!.value == "Yearly"
                                  ? 'Yearly Plan'
                                  : "Monthly Plan",
                              textAlign: TextAlign.end,
                              style: poppinsMediumStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w400,
                                color: DynamicColor.blackClr,
                              ),
                            ),
                          ),
                        ],
                      ),
                      _customerInfo == null
                          ? const SizedBox.shrink()
                          : const SizedBox(
                              height: 10,
                            ),
                      _customerInfo == null
                          ? const SizedBox.shrink()
                          : Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Start Date :',
                                    textAlign: TextAlign.start,
                                    style: poppinsMediumStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: DynamicColor.blackClr,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    DateFormat("MMMM dd, yyyy").format(
                                        DateTime.parse(
                                            _customerInfo!.requestDate)),
                                    textAlign: TextAlign.end,
                                    style: poppinsMediumStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w400,
                                      color: DynamicColor.blackClr,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                      _customerInfo == null
                          ? const SizedBox.shrink()
                          : const SizedBox(
                              height: 10,
                            ),
                      _customerInfo == null
                          ? const SizedBox.shrink()
                          : Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'End Date :',
                                    textAlign: TextAlign.start,
                                    style: poppinsMediumStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: DynamicColor.blackClr,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    _customerInfo!.latestExpirationDate == null
                                        ? "Not Available"
                                        : DateFormat("MMMM dd, yyyy").format(
                                            DateTime.parse(_customerInfo!
                                                .latestExpirationDate!)),
                                    textAlign: TextAlign.end,
                                    style: poppinsMediumStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w400,
                                      color: DynamicColor.blackClr,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                      _customerInfo == null
                          ? const SizedBox.shrink()
                          : const SizedBox(
                              height: 10,
                            ),
                      _customerInfo == null
                          ? const SizedBox.shrink()
                          : Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Price :',
                                    textAlign: TextAlign.start,
                                    style: poppinsMediumStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: DynamicColor.blackClr,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    productId!.value == "Yearly"
                                        ? "\$29.99"
                                        : "\$2.99",
                                    textAlign: TextAlign.end,
                                    style: poppinsMediumStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w400,
                                      color: DynamicColor.blackClr,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ],
                  ),
                ),
              ),
              const SizedBox(
                height: 30,
              ),
              Center(
                child: Text(
                  'Current Plan',
                  textAlign: TextAlign.center,
                  style: poppinsMediumStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: DynamicColor.whiteClr,
                  ),
                ),
              ),
              const SizedBox(
                height: 10,
              ),
              Center(
                child: Text(
                  'Subscriptions can be cancelled anytime',
                  textAlign: TextAlign.center,
                  style: poppinsMediumStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w300,
                    color: DynamicColor.whiteClr,
                  ),
                ),
              ),
              const SizedBox(
                height: 20,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: CustomButton(
                  borderClr: Colors.transparent,
                  color1: DynamicColor.blackClr,
                  color2: DynamicColor.blackClr,
                  onTap: () {
                    if (Platform.isAndroid) {
                      print(productId!.value);
                      launchUrl(
                          Uri.parse(
                              'https://play.google.com/store/account/subscriptions?sku=${sp.read("identifier")}&package=com.gologonow.groovkin'),
                          mode: LaunchMode.externalApplication);
                    } else {
                      showCupertinoDialog(
                          context: context,
                          builder: (context) {
                            return CupertinoAlertDialog(
                              title: const Text('Cancel Subscription'),
                              content: Text(
                                  'To Cancel Your ${productId!.value} Subscription \nGo To Settings > Your Account > Subscription'),
                              actions: <Widget>[
                                CupertinoDialogAction(
                                  onPressed: () {
                                    Navigator.pop(context);
                                  },
                                  child: const Text('OK'),
                                ),
                              ],
                            );
                          });
                    }
                  },
                  style: poppinsMediumStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: theme.primaryColor,
                  ),
                  text: "Cancel Subscription",
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
