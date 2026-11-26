import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/grayClrBgAppBar.dart';
import 'package:groovkin/analytics/advanced_analytics_screen.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';
import 'package:groovkin/analytics/organizer_analytics_view.dart';
import 'package:groovkin/analytics/organizer_event_analytics_screen.dart';
import 'package:groovkin/market_intelligence/market_intelligence_screen.dart';

class AnalyticPortalScreen extends StatefulWidget {
  const AnalyticPortalScreen({
    super.key,
    this.gateway,
    this.advancedGateway,
    this.onEventSelected,
    this.onOpenAdvanced,
  });

  final OrganizerAnalyticsGateway? gateway;
  final AdvancedAnalyticsGateway? advancedGateway;
  final ValueChanged<int>? onEventSelected;
  final VoidCallback? onOpenAdvanced;

  @override
  State<AnalyticPortalScreen> createState() => _AnalyticPortalScreenState();
}

class _AnalyticPortalScreenState extends State<AnalyticPortalScreen>
    with WidgetsBindingObserver {
  late final OrganizerAnalyticsController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = OrganizerAnalyticsController(gateway: widget.gateway);
    _controller.addListener(_rebuild);
    _controller.load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.refreshAccess();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _openEvent(int eventId) {
    final override = widget.onEventSelected;
    if (override != null) {
      override(eventId);
      return;
    }
    Get.to(
      () => OrganizerEventAnalyticsScreen(
        eventId: eventId,
        gateway: widget.gateway,
        advancedUnlocked: _controller.showsAdvanced,
        advancedGateway: widget.advancedGateway,
      ),
    );
  }

  Future<void> _openAdvanced() async {
    final override = widget.onOpenAdvanced;
    if (override != null) {
      override();
      return;
    }
    await Get.to(
      () => AdvancedAnalyticsScreen(gateway: widget.advancedGateway),
    );
    if (mounted) _controller.refreshAccess();
  }

  Future<void> _openMarketIntelligence() async {
    await Get.to(() => const MarketIntelligenceScreen());
    if (mounted) _controller.refreshAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_rebuild);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: customAppBar(
        theme: Theme.of(context),
        text: 'Groovkin Analytics Portal',
        backArrow: false,
      ),
      body: OrganizerAnalyticsView(
        controller: _controller,
        onEventSelected: _openEvent,
        onOpenAdvanced: _openAdvanced,
        onOpenMarketIntelligence: _openMarketIntelligence,
      ),
    );
  }
}
