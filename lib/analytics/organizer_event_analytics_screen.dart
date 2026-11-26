import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/grayClrBgAppBar.dart';
import 'package:groovkin/analytics/advanced_analytics_screen.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';
import 'package:groovkin/analytics/organizer_analytics_view.dart';

class OrganizerEventAnalyticsScreen extends StatefulWidget {
  const OrganizerEventAnalyticsScreen({
    super.key,
    required this.eventId,
    this.gateway,
    this.advancedUnlocked = false,
    this.advancedGateway,
  });

  final int eventId;
  final OrganizerAnalyticsGateway? gateway;

  /// Only decides whether the entry point is shown. The advanced screen asks
  /// Laravel again before loading anything.
  final bool advancedUnlocked;
  final AdvancedAnalyticsGateway? advancedGateway;

  @override
  State<OrganizerEventAnalyticsScreen> createState() =>
      _OrganizerEventAnalyticsScreenState();
}

class _OrganizerEventAnalyticsScreenState
    extends State<OrganizerEventAnalyticsScreen> {
  late final EventAnalyticsController _controller;

  @override
  void initState() {
    super.initState();
    _controller = EventAnalyticsController(
      eventId: widget.eventId,
      gateway: widget.gateway,
    );
    _controller.addListener(_rebuild);
    _controller.load();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _openAdvanced() {
    Get.to(
      () => AdvancedEventScreen(
        eventId: widget.eventId,
        gateway: widget.advancedGateway,
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeListener(_rebuild);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: customAppBar(
        theme: Theme.of(context),
        text: 'Event analytics',
      ),
      body: OrganizerEventAnalyticsView(
        controller: _controller,
        onOpenAdvanced: widget.advancedUnlocked ? _openAdvanced : null,
      ),
    );
  }
}
