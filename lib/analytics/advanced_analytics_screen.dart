import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/grayClrBgAppBar.dart';
import 'package:groovkin/analytics/advanced_analytics_controller.dart';
import 'package:groovkin/analytics/advanced_analytics_view.dart';
import 'package:groovkin/analytics/organizer_analytics_repository.dart';

class AdvancedAnalyticsScreen extends StatefulWidget {
  const AdvancedAnalyticsScreen({
    super.key,
    this.gateway,
    this.onEventSelected,
  });

  final AdvancedAnalyticsGateway? gateway;
  final ValueChanged<int>? onEventSelected;

  @override
  State<AdvancedAnalyticsScreen> createState() =>
      _AdvancedAnalyticsScreenState();
}

class _AdvancedAnalyticsScreenState extends State<AdvancedAnalyticsScreen>
    with WidgetsBindingObserver {
  late final AdvancedAnalyticsController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AdvancedAnalyticsController(gateway: widget.gateway);
    _controller.addListener(_rebuild);
    _controller.open();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.onAppResumed();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _openEvent(int eventId) async {
    final override = widget.onEventSelected;
    if (override != null) {
      override(eventId);
      return;
    }
    await Get.to(
      () => AdvancedEventScreen(eventId: eventId, controller: _controller),
    );
    if (mounted) _controller.loadCurrent();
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
        text: 'Advanced Analytics',
      ),
      body: AdvancedAnalyticsView(
        controller: _controller,
        onEventSelected: _openEvent,
      ),
    );
  }
}

/// Uses the dashboard's controller when opened from it, so the range and the
/// Premium check are shared. Otherwise it checks access on its own.
class AdvancedEventScreen extends StatefulWidget {
  const AdvancedEventScreen({
    super.key,
    required this.eventId,
    this.controller,
    this.gateway,
  });

  final int eventId;
  final AdvancedAnalyticsController? controller;
  final AdvancedAnalyticsGateway? gateway;

  @override
  State<AdvancedEventScreen> createState() => _AdvancedEventScreenState();
}

class _AdvancedEventScreenState extends State<AdvancedEventScreen>
    with WidgetsBindingObserver {
  late final AdvancedAnalyticsController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller =
        widget.controller ?? AdvancedAnalyticsController(gateway: widget.gateway);
    if (_ownsController) WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_rebuild);
    _controller.openEvent(widget.eventId);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.onAppResumed();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_ownsController) WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_rebuild);
    _controller.closeEvent(widget.eventId);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: customAppBar(
        theme: Theme.of(context),
        text: 'Event performance',
      ),
      body: AdvancedEventView(
        controller: _controller,
        eventId: widget.eventId,
      ),
    );
  }
}
