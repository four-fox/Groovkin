import 'package:flutter/material.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/switchWidget.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/discovery/discovery_widgets.dart';
import 'package:groovkin/utils/utils.dart';

bool _eventMetaVisible(dynamic reasons, dynamic badge, dynamic distance) {
  for (final value in [reasons, badge, distance]) {
    if (value != null && value.toString().trim().isNotEmpty) return true;
  }
  return false;
}

/// custom Event Widget
userCustomEvent(
    {GestureTapCallback? onTap,
    theme,
    context,
    img,
    title,
    subtitle,
    location,
    recommendationText,
    badgeText,
    distanceText,
    bool networkImg = false,
    datee,
    dayy,
    isDelete}) {
  return GestureDetector(
    // Opaque so taps on empty/padding areas of the tile register too;
    // default deferToChild made the row feel like it needed two taps.
    behavior: HitTestBehavior.opaque,
    onTap: (isDelete != null && isDelete == true)
        ? () {
            Utils.showToast();
          }
        : onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      // color: isDelete ? DynamicColor.disabledColor : Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isDelete != null && isDelete == true)
            Utils.accountDelete(context),
          const SizedBox(
            height: 10,
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 23,
                backgroundImage: networkImg == false
                    ? AssetImage(img ?? "assets/eventPreview.png")
                    : NetworkImage(img) as ImageProvider,
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 6.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title ?? "90’s Grunge and Bowling",
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: poppinsRegularStyle(
                          fontSize: 12,
                          context: context,
                          color: theme.cardColor,
                        ),
                      ),
                      Text(
                        subtitle ?? "The Burning Cactus",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: poppinsRegularStyle(
                            fontSize: 13,
                            context: context,
                            color: DynamicColor.grayClr),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ImageIcon(
                            const AssetImage("assets/location.png"),
                            color: DynamicColor.grayClr,
                          ),
                          Expanded(
                            child: Text(
                              location ?? "Herkimer County Fairgrounds",
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: poppinsRegularStyle(
                                fontSize: 12,
                                context: context,
                                color: theme.cardColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_eventMetaVisible(
                        recommendationText,
                        badgeText,
                        distanceText,
                      ))
                        DiscoveryMetaLines(
                          badge: badgeText?.toString(),
                          reasons: recommendationText?.toString(),
                          distance: distanceText?.toString(),
                        ),
                    ],
                  ),
                ),
              ),
              eventDateWidget(
                date: datee,
                day: dayy,
                theme: theme,
                context: context,
                bgClr: theme.primaryColor,
                textClr: theme.scaffoldBackgroundColor,
              ),
            ],
          ),
          Divider(
            color: theme.primaryColor,
          ),
        ],
      ),
    ),
  );
}
