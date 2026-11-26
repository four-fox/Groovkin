import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/analytics/advanced_analytics_controller.dart';
import 'package:groovkin/analytics/advanced_analytics_view.dart';
import 'package:groovkin/analytics/advanced_analytics_widgets.dart';
import 'package:groovkin/analytics/demo/analytics_offline_demo.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_view.dart';

/// Offline shell around the real Basic and Advanced Analytics views.
///
/// The production screen wrappers are not used. Their app bar imports
/// `main.dart`, which is the live Firebase, purchase, and API startup path.
class AnalyticsDemoApp extends StatefulWidget {
  const AnalyticsDemoApp({super.key, this.enabled});

  /// Test hook. Production launch uses [kAnalyticsOfflineDemo].
  final bool? enabled;

  @override
  State<AnalyticsDemoApp> createState() => _AnalyticsDemoAppState();
}

class _AnalyticsDemoAppState extends State<AnalyticsDemoApp> {
  ThemeMode _themeMode = ThemeMode.dark;
  double _textScale = 1;

  bool get _allowed => analyticsOfflineDemoAllowed(
        debugMode: kDebugMode,
        optedIn: widget.enabled ?? kAnalyticsOfflineDemo,
      );

  @override
  Widget build(BuildContext context) {
    if (!_allowed) return const AnalyticsDemoBlockedApp();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Groovkin Analytics Demo',
      themeMode: _themeMode,
      theme: _lightTheme(),
      darkTheme: _darkTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(_textScale),
        ),
        child: child ?? const SizedBox.shrink(),
      ),
      home: _DemoHome(
        enabled: widget.enabled,
        themeMode: _themeMode,
        textScale: _textScale,
        onThemeMode: (mode) => setState(() => _themeMode = mode),
        onTextScale: (scale) => setState(() => _textScale = scale),
      ),
    );
  }
}

class AnalyticsDemoBlockedApp extends StatelessWidget {
  const AnalyticsDemoBlockedApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Analytics offline demo is disabled. It runs only from a debug '
              'build started with --dart-define=ANALYTICS_OFFLINE_DEMO=true. '
              'Release builds cannot open it.',
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoHome extends StatelessWidget {
  const _DemoHome({
    required this.enabled,
    required this.themeMode,
    required this.textScale,
    required this.onThemeMode,
    required this.onTextScale,
  });

  final bool? enabled;
  final ThemeMode themeMode;
  final double textScale;
  final ValueChanged<ThemeMode> onThemeMode;
  final ValueChanged<double> onTextScale;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Offline analytics demo'),
        backgroundColor: DynamicColor.darkGrayClr,
        foregroundColor: DynamicColor.whiteClr,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          const _DemoBanner(),
          const SizedBox(height: 12),
          Text(
            'These screens are the real Basic and Advanced Analytics views. '
            'Every number is fake and stays on this device.',
            style: poppinsRegularStyle(
              fontSize: 13,
              context: context,
              color: Theme.of(context).primaryColor,
            ),
          ),
          const SizedBox(height: 12),
          _DemoControls(
            themeMode: themeMode,
            textScale: textScale,
            onThemeMode: onThemeMode,
            onTextScale: onTextScale,
          ),
          const SizedBox(height: 16),
          for (final scenario in AnalyticsDemoScenario.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                key: Key('demo-scenario-${scenario.name}'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: DynamicColor.yellowClr.withValues(alpha: 0.45),
                  ),
                ),
                title: Text(
                  scenario.title,
                  style: poppinsMediumStyle(
                    fontSize: 14,
                    context: context,
                    color: Theme.of(context).primaryColor,
                  ),
                ),
                subtitle: Text(
                  scenario.detail,
                  style: poppinsRegularStyle(
                    fontSize: 12,
                    context: context,
                    color: analyticsMutedText(context),
                  ),
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: analyticsAccentText(context),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _DemoScenarioPage(
                        scenario: scenario,
                        enabled: enabled,
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _DemoControls extends StatelessWidget {
  const _DemoControls({
    required this.themeMode,
    required this.textScale,
    required this.onThemeMode,
    required this.onTextScale,
  });

  final ThemeMode themeMode;
  final double textScale;
  final ValueChanged<ThemeMode> onThemeMode;
  final ValueChanged<double> onTextScale;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ChoiceChip(
          key: const Key('demo-theme-dark'),
          label: const Text('Dark'),
          selected: themeMode == ThemeMode.dark,
          onSelected: (_) => onThemeMode(ThemeMode.dark),
        ),
        ChoiceChip(
          key: const Key('demo-theme-light'),
          label: const Text('Light'),
          selected: themeMode == ThemeMode.light,
          onSelected: (_) => onThemeMode(ThemeMode.light),
        ),
        for (final scale in const [1.0, 1.3, 1.6])
          ChoiceChip(
            key: Key('demo-text-${scale.toString()}'),
            label: Text('${scale}x text'),
            selected: textScale == scale,
            onSelected: (_) => onTextScale(scale),
          ),
      ],
    );
  }
}

class _DemoScenarioPage extends StatefulWidget {
  const _DemoScenarioPage({required this.scenario, required this.enabled});

  final AnalyticsDemoScenario scenario;
  final bool? enabled;

  @override
  State<_DemoScenarioPage> createState() => _DemoScenarioPageState();
}

class _DemoScenarioPageState extends State<_DemoScenarioPage> {
  late final AnalyticsOfflineGateway _gateway;
  OrganizerAnalyticsController? _basic;
  AdvancedAnalyticsController? _advanced;

  @override
  void initState() {
    super.initState();
    _gateway = AnalyticsOfflineGateway(
      scenario: widget.scenario,
      enabled: widget.enabled,
    );
    if (widget.scenario.usesAdvancedScreen) {
      _advanced = AdvancedAnalyticsController(gateway: _gateway);
      _openAdvanced();
    } else {
      _basic = OrganizerAnalyticsController(gateway: _gateway)..load();
    }
  }

  Future<void> _openAdvanced() async {
    final controller = _advanced!;
    if (widget.scenario == AnalyticsDemoScenario.eventPerformance) {
      await controller.openEvent(kDemoEvents.first.id!);
      return;
    }
    controller.section = widget.scenario.initialSection;
    if (widget.scenario == AnalyticsDemoScenario.trendsRecorded) {
      controller.trendMetric = 'unique_viewers';
    }
    await controller.open();
    if (!mounted || !controller.unlocked) return;
    if (widget.scenario == AnalyticsDemoScenario.compareEvents) {
      for (final event in kDemoEvents.take(3)) {
        controller.toggleCompareEvent(event);
      }
      await controller.runComparison();
    }
  }

  @override
  void dispose() {
    _basic?.dispose();
    _advanced?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final advanced = _advanced;
    final basic = _basic;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.scenario.title),
        backgroundColor: DynamicColor.darkGrayClr,
        foregroundColor: DynamicColor.whiteClr,
      ),
      body: Column(
        children: [
          const _DemoBanner(),
          Expanded(
            child: advanced != null
                ? ListenableBuilder(
                    listenable: advanced,
                    builder: (context, _) {
                      if (widget.scenario ==
                          AnalyticsDemoScenario.eventPerformance) {
                        return AdvancedEventView(
                          controller: advanced,
                          eventId: kDemoEvents.first.id!,
                        );
                      }
                      return AdvancedAnalyticsView(
                        controller: advanced,
                        onEventSelected: (eventId) {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => _DemoEventPage(
                                gateway: _gateway,
                                eventId: eventId,
                                advanced: true,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  )
                : ListenableBuilder(
                    listenable: basic!,
                    builder: (context, _) => OrganizerAnalyticsView(
                      controller: basic,
                      onRetry: basic.retry,
                      onOpenAdvanced: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => _DemoScenarioPage(
                              scenario:
                                  AnalyticsDemoScenario.advancedPremium,
                              enabled: widget.enabled,
                            ),
                          ),
                        );
                      },
                      onEventSelected: (eventId) {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => _DemoEventPage(
                              gateway: _gateway,
                              eventId: eventId,
                              advanced: false,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DemoEventPage extends StatefulWidget {
  const _DemoEventPage({
    required this.gateway,
    required this.eventId,
    required this.advanced,
  });

  final AnalyticsOfflineGateway gateway;
  final int eventId;
  final bool advanced;

  @override
  State<_DemoEventPage> createState() => _DemoEventPageState();
}

class _DemoEventPageState extends State<_DemoEventPage> {
  EventAnalyticsController? _basic;
  AdvancedAnalyticsController? _advanced;

  @override
  void initState() {
    super.initState();
    if (widget.advanced) {
      _advanced = AdvancedAnalyticsController(gateway: widget.gateway);
      _advanced!.openEvent(widget.eventId);
    } else {
      _basic = EventAnalyticsController(
        eventId: widget.eventId,
        gateway: widget.gateway,
      )..load();
    }
  }

  @override
  void dispose() {
    _basic?.dispose();
    _advanced?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final basic = _basic;
    final advanced = _advanced;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.advanced ? 'Event performance' : 'Event analytics'),
        backgroundColor: DynamicColor.darkGrayClr,
        foregroundColor: DynamicColor.whiteClr,
      ),
      body: Column(
        children: [
          const _DemoBanner(),
          Expanded(
            child: basic != null
                ? ListenableBuilder(
                    listenable: basic,
                    builder: (context, _) => OrganizerEventAnalyticsView(
                      controller: basic,
                      onRetry: basic.load,
                    ),
                  )
                : ListenableBuilder(
                    listenable: advanced!,
                    builder: (context, _) => AdvancedEventView(
                      controller: advanced,
                      eventId: widget.eventId,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DemoBanner extends StatelessWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF5C3A00),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(
          'TEST DATA / OFFLINE DEMO',
          key: const Key('analytics-demo-banner'),
          style: poppinsMediumStyle(
            fontSize: 12,
            context: context,
            color: const Color(0xFFFFF3A6),
          ),
        ),
      ),
    );
  }
}

ThemeData _lightTheme() {
  return ThemeData(
    brightness: Brightness.light,
    primaryColor: const Color(0xff040305),
    scaffoldBackgroundColor: Colors.white,
    colorScheme: const ColorScheme.light(
      primary: Color(0xff040305),
      surface: Colors.white,
    ),
  );
}

ThemeData _darkTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    primaryColor: const Color(0xffFFFFFF),
    scaffoldBackgroundColor: Colors.black,
    colorScheme: const ColorScheme.dark(
      primary: Color(0xffFFFFFF),
      surface: Colors.black,
    ),
  );
}
