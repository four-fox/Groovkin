import 'package:flutter/material.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/analytics/advanced_analytics_controller.dart';
import 'package:groovkin/analytics/advanced_analytics_models.dart';
import 'package:groovkin/analytics/advanced_analytics_widgets.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

const _audienceActionsCopy =
    'Going and interested are the current saved choices on your non-draft events. They are not ticket sales, attendance, check-ins, registrations, or conversions for this period.';

const _compareNotFoundCopy =
    'One of the selected events is unavailable or is no longer yours. Remove it and try again.';

const _eventNotFoundCopy =
    'This event is unavailable or is not one of your events.';

/// Shows Premium content only while Laravel reports `can_access_premium`.
class AdvancedGateView extends StatelessWidget {
  const AdvancedGateView({
    super.key,
    required this.controller,
    required this.onRetry,
    required this.unlockedBuilder,
  });

  final AdvancedAnalyticsController controller;
  final VoidCallback onRetry;
  final WidgetBuilder unlockedBuilder;

  @override
  Widget build(BuildContext context) {
    final problem = controller.gateProblem;
    switch (controller.gate) {
      case AdvancedGate.idle:
      case AdvancedGate.checking:
        return const Center(
          child: AnalyticsLoadingBlock(
            key: Key('advanced-checking'),
            label: 'Checking Premium access',
          ),
        );
      case AdvancedGate.unlocked:
        return unlockedBuilder(context);
      case AdvancedGate.locked:
      case AdvancedGate.revoked:
        return _GateScroll(
          child: AdvancedPremiumCard(
            key: Key(
              controller.gate == AdvancedGate.revoked
                  ? 'advanced-revoked'
                  : 'advanced-locked',
            ),
            access: controller.access,
            revoked: controller.gate == AdvancedGate.revoked,
            onCheckAgain: controller.refresh,
          ),
        );
      case AdvancedGate.forbidden:
        return _GateScroll(
          child: AnalyticsStateMessage(
            key: const Key('advanced-forbidden'),
            icon: Icons.lock_person_outlined,
            title: 'Analytics are for event organizers',
            message: problem?.message ??
                'Switch to your event organizer profile to view analytics.',
          ),
        );
      case AdvancedGate.unauthorized:
        return const _GateScroll(
          child: AnalyticsStateMessage(
            key: Key('advanced-unauthorized'),
            icon: Icons.login_rounded,
            title: 'Your session has expired',
            message: 'Sign in again to view analytics.',
          ),
        );
      case AdvancedGate.failure:
        return _GateScroll(
          child: KeyedSubtree(
            key: const Key('advanced-gate-failure'),
            child: AnalyticsProblemPanel(
              problem: problem ??
                  const AnalyticsProblem(
                    kind: AnalyticsProblemKind.server,
                    statusCode: 0,
                    message: 'Analytics could not be loaded.',
                  ),
              onRetry: onRetry,
            ),
          ),
        );
    }
  }
}

class _GateScroll extends StatelessWidget {
  const _GateScroll({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [child],
    );
  }
}

class AdvancedAnalyticsView extends StatelessWidget {
  const AdvancedAnalyticsView({
    super.key,
    required this.controller,
    this.onEventSelected,
    this.today,
  });

  final AdvancedAnalyticsController controller;
  final ValueChanged<int>? onEventSelected;
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    return AdvancedGateView(
      controller: controller,
      onRetry: controller.open,
      unlockedBuilder: (context) => _Dashboard(
        controller: controller,
        onEventSelected: onEventSelected,
        today: today,
      ),
    );
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({
    required this.controller,
    this.onEventSelected,
    this.today,
  });

  final AdvancedAnalyticsController controller;
  final ValueChanged<int>? onEventSelected;
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final section = controller.section;
    return RefreshIndicator(
      color: DynamicColor.yellowClr,
      onRefresh: controller.refresh,
      child: ListView(
        key: const Key('advanced-dashboard'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const AnalyticsSectionTitle(
            title: 'Advanced Analytics',
            subtitle:
                'Premium insights from in-app activity. Dates and times use UTC.',
          ),
          const SizedBox(height: 14),
          AnalyticsChoiceRow<AdvancedSection>(
            values: AdvancedSection.values,
            selected: section,
            labelOf: (value) => value.label,
            keyOf: (value) => value.name,
            keyPrefix: 'advanced-section',
            onSelected: controller.selectSection,
          ),
          const SizedBox(height: 14),
          if (section.usesRange)
            AdvancedRangeSelector(
              range: controller.range,
              onChanged: controller.setRange,
              today: today,
            )
          else
            const AnalyticsHelperText(
              'Audience insights describe your current audience. They have no date range.',
            ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: KeyedSubtree(
              key: ValueKey(section),
              child: switch (section) {
                AdvancedSection.overview =>
                  _OverviewSection(controller: controller),
                AdvancedSection.trends => _TrendsSection(controller: controller),
                AdvancedSection.discovery =>
                  _DiscoverySection(controller: controller),
                AdvancedSection.top => _TopSection(
                    controller: controller,
                    onEventSelected: onEventSelected,
                  ),
                AdvancedSection.compare =>
                  _CompareSection(controller: controller),
                AdvancedSection.audience =>
                  _AudienceSection(controller: controller),
              },
            ),
          ),
        ],
      ),
    );
  }
}

Widget _sliceView<T>(
  AdvancedSlice<T> slice, {
  required Widget Function(T value) ready,
  required VoidCallback retry,
  String? notFoundMessage,
  Widget? idle,
}) {
  switch (slice.phase) {
    case AnalyticsPhase.idle:
      return idle ?? const AnalyticsLoadingBlock();
    case AnalyticsPhase.loading:
      return const AnalyticsLoadingBlock(key: Key('advanced-section-loading'));
    case AnalyticsPhase.failure:
      return AnalyticsProblemPanel(
        problem: slice.problem ??
            const AnalyticsProblem(
              kind: AnalyticsProblemKind.server,
              statusCode: 0,
              message: 'Analytics could not be loaded.',
            ),
        onRetry: retry,
        notFoundMessage: notFoundMessage,
      );
    case AnalyticsPhase.ready:
      final value = slice.value;
      if (value == null) {
        return AnalyticsProblemPanel(
          problem: const AnalyticsProblem(
            kind: AnalyticsProblemKind.incomplete,
            statusCode: 200,
            message: 'Analytics response was incomplete.',
          ),
          onRetry: retry,
        );
      }
      return ready(value);
  }
}

class _OverviewSection extends StatelessWidget {
  const _OverviewSection({required this.controller});

  final AdvancedAnalyticsController controller;

  @override
  Widget build(BuildContext context) {
    return _sliceView<AdvancedOverview>(
      controller.overview,
      retry: () => controller.loadCurrent(force: true),
      ready: (overview) {
        final recorded = overview.recorded;
        final coverage = overview.coverage;
        return Column(
          key: const Key('advanced-overview'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnalyticsSectionTitle(
              title: 'Engagement',
              subtitle: 'Recorded in-app activity, ${controller.range.label.toLowerCase()}.',
            ),
            const SizedBox(height: 10),
            AnalyticsMetricGrid(
              children: [
                for (final metric in kAdvancedMetrics)
                  CoverageMetricCard(
                    key: Key('advanced-metric-$metric'),
                    label: advancedMetricLabel(metric),
                    display: describeAdvancedCount(
                      recorded.valueFor(metric),
                      coverage[metric],
                    ),
                    help: advancedMetricHelp(metric),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            const AnalyticsSectionTitle(
              title: 'Impression-to-open rates',
              subtitle:
                  'How often people opened an event after seeing it. This shows discovery engagement, not ticket purchases.',
            ),
            const SizedBox(height: 10),
            AnalyticsMetricGrid(
              children: [
                CoverageMetricCard(
                  key: const Key('advanced-rate-recommendation'),
                  label: 'Recommendations',
                  display: describeAdvancedRate(
                    recorded.recommendationRate,
                    impressions: recorded.recommendationImpressions,
                    impressionsCoverage: coverage['recommendation_impressions'],
                    opensCoverage: coverage['recommendation_opens'],
                  ),
                ),
                CoverageMetricCard(
                  key: const Key('advanced-rate-search'),
                  label: 'Search',
                  display: describeAdvancedRate(
                    recorded.searchRate,
                    impressions: recorded.searchImpressions,
                    impressionsCoverage: coverage['search_impressions'],
                    opensCoverage: coverage['search_opens'],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            _AudienceActionsPanel(
              going: overview.goingUsersCurrent,
              interested: overview.interestedUsersCurrent,
            ),
            const SizedBox(height: 20),
            const _CoverageLegend(),
            if (overview.unavailable.isNotEmpty) ...[
              const SizedBox(height: 20),
              _UnavailablePanel(unavailable: overview.unavailable),
            ],
          ],
        );
      },
    );
  }
}

class _AudienceActionsPanel extends StatelessWidget {
  const _AudienceActionsPanel({this.going, this.interested});

  final int? going;
  final int? interested;

  @override
  Widget build(BuildContext context) {
    return AnalyticsPanel(
      key: const Key('advanced-audience-actions'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AnalyticsSectionTitle(title: 'Current saved audience actions'),
          const SizedBox(height: 10),
          AnalyticsMetricGrid(
            children: [
              CoverageMetricCard(
                label: 'Going (current)',
                display: going == null
                    ? MetricDisplay.notAvailable('Not available')
                    : MetricDisplay.value(formatAnalyticsCount(going!)),
              ),
              CoverageMetricCard(
                label: 'Interested (current)',
                display: interested == null
                    ? MetricDisplay.notAvailable('Not available')
                    : MetricDisplay.value(formatAnalyticsCount(interested!)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const AnalyticsHelperText(_audienceActionsCopy),
        ],
      ),
    );
  }
}

class _CoverageLegend extends StatelessWidget {
  const _CoverageLegend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(IconData icon, String title, String text) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: analyticsAccentText(context)),
            const SizedBox(width: 8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$title ',
                      style: poppinsMediumStyle(
                        fontSize: 12.5,
                        context: context,
                        color: theme.primaryColor,
                      ),
                    ),
                    TextSpan(
                      text: text,
                      style: poppinsRegularStyle(
                        fontSize: 12.5,
                        context: context,
                        color: analyticsMutedText(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return AnalyticsPanel(
      key: const Key('advanced-coverage-legend'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AnalyticsSectionTitle(title: 'Reading these numbers'),
          row(
            Icons.sensors_off_outlined,
            'Tracking data not yet available:',
            'the app has not recorded this activity for your events yet, so there is no number to show.',
          ),
          row(
            Icons.exposure_zero_rounded,
            'Zero:',
            'tracking is active, but nothing happened in the selected range.',
          ),
          row(
            Icons.query_stats_rounded,
            'A number:',
            'activity recorded in the selected range.',
          ),
        ],
      ),
    );
  }
}

class _UnavailablePanel extends StatelessWidget {
  const _UnavailablePanel({required this.unavailable});

  final Map<String, String> unavailable;

  static String _title(String key) => switch (key) {
        'ticket_sales' => 'Ticket sales',
        'ticket_revenue' => 'Ticket revenue',
        'check_ins' => 'Check-ins',
        'going_per_unique_viewer' => 'Going per unique viewer',
        _ => key.replaceAll('_', ' '),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnalyticsPanel(
      key: const Key('advanced-unavailable'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AnalyticsSectionTitle(
            title: 'Not measured',
            subtitle: 'Groovkin does not report these metrics.',
          ),
          for (final entry in unavailable.entries)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _title(entry.key),
                    style: poppinsMediumStyle(
                      fontSize: 13,
                      context: context,
                      color: theme.primaryColor,
                    ),
                  ),
                  AnalyticsHelperText(entry.value),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TrendsSection extends StatelessWidget {
  const _TrendsSection({required this.controller});

  final AdvancedAnalyticsController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnalyticsChoiceRow<String>(
          values: kAdvancedMetrics,
          selected: controller.trendMetric,
          labelOf: advancedMetricShortLabel,
          keyPrefix: 'advanced-trend-metric',
          onSelected: controller.setTrendMetric,
        ),
        const SizedBox(height: 14),
        _sliceView<AdvancedTrend>(
          controller.trends,
          retry: () => controller.loadCurrent(force: true),
          ready: (trend) => _TrendBody(trend: trend),
        ),
      ],
    );
  }
}

class _TrendBody extends StatelessWidget {
  const _TrendBody({required this.trend});

  final AdvancedTrend trend;

  @override
  Widget build(BuildContext context) {
    final label = advancedMetricLabel(trend.metric);
    if (trend.coverage.awaitingTracking) {
      return AnalyticsStateMessage(
        key: const Key('advanced-trend-awaiting'),
        icon: Icons.sensors_off_outlined,
        title: 'Tracking data not yet available',
        message:
            'Groovkin has not recorded ${label.toLowerCase()} for your events yet. The chart appears once the app sends this activity.',
      );
    }
    final unique = trend.metric == 'unique_viewers';
    final points = trend.chartPoints;
    return Column(
      key: const Key('advanced-trend'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CoverageMetricCard(
          key: const Key('advanced-trend-period'),
          label: unique ? 'Distinct viewers in this range' : '$label in this range',
          display: describeAdvancedCount(trend.periodValue, trend.coverage),
        ),
        if (unique) ...[
          const SizedBox(height: 8),
          const AnalyticsHelperText(
            'Each day counts the distinct viewers for that day. The range total counts each person once, so it is not the sum of the days.',
          ),
        ],
        const SizedBox(height: 14),
        if (points.isNotEmpty)
          AnalyticsPanel(
            padding: const EdgeInsets.fromLTRB(8, 14, 12, 8),
            child: _TrendChart(trend: trend, points: points),
          ),
        if (trend.coverage.status == CoverageStatus.noMeasuredActivity) ...[
          const SizedBox(height: 8),
          const AnalyticsHelperText(
            'Tracking is active, but nothing was recorded in this range.',
          ),
        ],
        if (points.isNotEmpty) ...[
          const SizedBox(height: 8),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const Key('advanced-trend-daily'),
              tilePadding: EdgeInsets.zero,
              iconColor: analyticsAccentText(context),
              collapsedIconColor: analyticsMutedText(context),
              title: Text(
                'Daily values',
                style: poppinsMediumStyle(
                  fontSize: 14,
                  context: context,
                  color: Theme.of(context).primaryColor,
                ),
              ),
              children: [
                for (final point in points.reversed)
                  _ValueRow(
                    label: point.bucket,
                    value: point.value == null
                        ? '—'
                        : formatAnalyticsCount(point.value!),
                  ),
              ],
            ),
          ),
        ],
        if (trend.note != null) ...[
          const SizedBox(height: 6),
          AnalyticsHelperText(trend.note!),
        ],
      ],
    );
  }
}

class _TrendChart extends StatelessWidget {
  const _TrendChart({required this.trend, required this.points});

  final AdvancedTrend trend;
  final List<TrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final label = advancedMetricLabel(trend.metric);
    final values = points.map((point) => point.value).whereType<int>();
    final maxValue = values.isEmpty ? 0 : values.reduce((a, b) => a > b ? a : b);
    final accent = analyticsAccentText(context);
    final axisStyle = TextStyle(color: analyticsMutedText(context), fontSize: 11);
    return Semantics(
      key: const Key('advanced-trend-chart'),
      label: trend.chartSummary,
      child: ExcludeSemantics(
        child: SizedBox(
          height: 220,
          child: SfCartesianChart(
            plotAreaBorderWidth: 0,
            margin: EdgeInsets.zero,
            tooltipBehavior: TooltipBehavior(
              enable: true,
              header: '',
              format: 'point.x · point.y',
            ),
            primaryXAxis: CategoryAxis(
              majorGridLines: const MajorGridLines(width: 0),
              labelIntersectAction: AxisLabelIntersectAction.hide,
              labelStyle: axisStyle,
            ),
            primaryYAxis: NumericAxis(
              minimum: 0,
              interval: maxValue <= 5 ? 1 : null,
              decimalPlaces: 0,
              axisLine: const AxisLine(width: 0),
              majorTickLines: const MajorTickLines(size: 0),
              majorGridLines: MajorGridLines(
                width: 0.6,
                color: DynamicColor.grayClr.withValues(alpha: 0.25),
              ),
              labelStyle: axisStyle,
            ),
            series: <CartesianSeries<TrendPoint, String>>[
              AreaSeries<TrendPoint, String>(
                name: label,
                dataSource: points,
                xValueMapper: (point, _) => point.bucket,
                yValueMapper: (point, _) => point.value,
                color: accent.withValues(alpha: 0.22),
                borderColor: accent,
                borderWidth: 2,
                animationDuration: 450,
                markerSettings: MarkerSettings(
                  isVisible: points.length <= 31,
                  height: 5,
                  width: 5,
                  color: accent,
                  borderColor: accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({required this.label, required this.value, this.caption});

  final String label;
  final String value;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: poppinsRegularStyle(
                fontSize: 13,
                context: context,
                color: theme.primaryColor,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  value,
                  textAlign: TextAlign.end,
                  style: poppinsMediumStyle(
                    fontSize: 14,
                    context: context,
                    color: value == '—'
                        ? analyticsMutedText(context)
                        : analyticsAccentText(context),
                  ),
                ),
                if (caption != null)
                  Text(
                    caption!,
                    textAlign: TextAlign.end,
                    style: poppinsRegularStyle(
                      fontSize: 11.5,
                      context: context,
                      color: analyticsMutedText(context),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscoverySection extends StatelessWidget {
  const _DiscoverySection({required this.controller});

  final AdvancedAnalyticsController controller;

  @override
  Widget build(BuildContext context) {
    return _sliceView<AdvancedDiscovery>(
      controller.discovery,
      retry: () => controller.loadCurrent(force: true),
      ready: (discovery) => Column(
        key: const Key('advanced-discovery'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AnalyticsSectionTitle(
            title: 'Discovery performance',
            subtitle:
                'Impression-to-open rate is a discovery engagement indicator. It is not a ticket purchase conversion.',
          ),
          const SizedBox(height: 12),
          _ChannelPanel(
            key: const Key('advanced-channel-recommendation'),
            title: 'Recommendations',
            icon: Icons.auto_awesome_outlined,
            channel: discovery.recommendation,
            impressionsCoverage:
                discovery.coverage['recommendation_impressions'],
            opensCoverage: discovery.coverage['recommendation_opens'],
          ),
          const SizedBox(height: 12),
          _ChannelPanel(
            key: const Key('advanced-channel-search'),
            title: 'Search',
            icon: Icons.search_rounded,
            channel: discovery.search,
            impressionsCoverage: discovery.coverage['search_impressions'],
            opensCoverage: discovery.coverage['search_opens'],
          ),
          if (discovery.note != null) ...[
            const SizedBox(height: 10),
            AnalyticsHelperText(discovery.note!),
          ],
        ],
      ),
    );
  }
}

class _ChannelPanel extends StatelessWidget {
  const _ChannelPanel({
    super.key,
    required this.title,
    required this.icon,
    required this.channel,
    this.impressionsCoverage,
    this.opensCoverage,
  });

  final String title;
  final IconData icon;
  final DiscoveryChannel channel;
  final MetricCoverage? impressionsCoverage;
  final MetricCoverage? opensCoverage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final impressions =
        describeAdvancedCount(channel.impressions, impressionsCoverage);
    final opens = describeAdvancedCount(channel.opens, opensCoverage);
    final rate = describeAdvancedRate(
      channel.rate,
      impressions: channel.impressions,
      impressionsCoverage: impressionsCoverage,
      opensCoverage: opensCoverage,
    );
    Widget row(String label, MetricDisplay display) => Semantics(
          container: true,
          label: '$title $label: ${display.semanticValue}',
          child: ExcludeSemantics(
            child: _ValueRow(
              label: label,
              value: display.text,
              caption: display.caption,
            ),
          ),
        );
    return AnalyticsPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: analyticsAccentText(context)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: poppinsMediumStyle(
                    fontSize: 15,
                    context: context,
                    color: theme.primaryColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          row('Impressions', impressions),
          row('Opens', opens),
          row('Impression-to-open rate', rate),
        ],
      ),
    );
  }
}

class _BarDatum {
  const _BarDatum(this.label, this.value);

  final String label;
  final int? value;
}

class _TopSection extends StatelessWidget {
  const _TopSection({required this.controller, this.onEventSelected});

  final AdvancedAnalyticsController controller;
  final ValueChanged<int>? onEventSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnalyticsChoiceRow<String>(
          values: kAdvancedMetrics,
          selected: controller.topMetric,
          labelOf: advancedMetricShortLabel,
          keyPrefix: 'advanced-top-metric',
          onSelected: controller.setTopMetric,
        ),
        const SizedBox(height: 14),
        _sliceView<AdvancedTopEvents>(
          controller.top,
          retry: () => controller.loadCurrent(force: true),
          ready: (top) => _TopBody(top: top, onEventSelected: onEventSelected),
        ),
      ],
    );
  }
}

class _TopBody extends StatelessWidget {
  const _TopBody({required this.top, this.onEventSelected});

  final AdvancedTopEvents top;
  final ValueChanged<int>? onEventSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = advancedMetricLabel(top.metric);
    if (top.coverage.awaitingTracking) {
      return AnalyticsStateMessage(
        key: const Key('advanced-top-awaiting'),
        icon: Icons.sensors_off_outlined,
        title: 'Tracking data not yet available',
        message:
            'Rankings appear once the app records ${label.toLowerCase()} for your events.',
      );
    }
    if (top.events.isEmpty) {
      return AnalyticsStateMessage(
        key: const Key('advanced-top-empty'),
        icon: Icons.leaderboard_outlined,
        title: 'No ranked events yet',
        message:
            'None of your events recorded ${label.toLowerCase()} in this range.',
      );
    }
    final data = [
      for (var i = 0; i < top.events.length; i++)
        _BarDatum('${i + 1}. ${top.events[i].titleLabel}', top.events[i].value),
    ];
    return Column(
      key: const Key('advanced-top'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnalyticsHelperText(
          'Your top ${top.events.length} events by ${label.toLowerCase()}. Only events with recorded activity are ranked.',
        ),
        const SizedBox(height: 10),
        AnalyticsPanel(
          padding: const EdgeInsets.fromLTRB(8, 12, 12, 8),
          child: _HorizontalBarChart(data: data, label: label),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < top.events.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: Colors.transparent,
              child: ListTile(
                key: Key('advanced-top-${top.events[i].eventId}'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: DynamicColor.yellowClr.withValues(alpha: 0.45),
                  ),
                ),
                leading: CircleAvatar(
                  radius: 15,
                  backgroundColor: DynamicColor.yellowClr,
                  child: Text(
                    '${i + 1}',
                    style: poppinsMediumStyle(
                      fontSize: 13,
                      context: context,
                      color: kAnalyticsOnAccent,
                    ),
                  ),
                ),
                title: Text(
                  top.events[i].titleLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: poppinsMediumStyle(
                    fontSize: 14,
                    context: context,
                    color: theme.primaryColor,
                  ),
                ),
                trailing: Text(
                  top.events[i].value == null
                      ? '—'
                      : formatAnalyticsCount(top.events[i].value!),
                  style: poppinsMediumStyle(
                    fontSize: 15,
                    context: context,
                    color: analyticsAccentText(context),
                  ),
                ),
                onTap: onEventSelected == null
                    ? null
                    : () => onEventSelected!(top.events[i].eventId),
              ),
            ),
          ),
      ],
    );
  }
}

class _HorizontalBarChart extends StatelessWidget {
  const _HorizontalBarChart({required this.data, required this.label});

  final List<_BarDatum> data;
  final String label;

  @override
  Widget build(BuildContext context) {
    final axisStyle = TextStyle(color: analyticsMutedText(context), fontSize: 11);
    final summary = data
        .map((item) => '${item.label}: ${item.value ?? 'not available'}')
        .join('. ');
    return Semantics(
      label: '$label ranking. $summary',
      child: ExcludeSemantics(
        child: SizedBox(
          height: (data.length * 42.0 + 40).clamp(150, 480).toDouble(),
          child: SfCartesianChart(
            plotAreaBorderWidth: 0,
            margin: EdgeInsets.zero,
            tooltipBehavior: TooltipBehavior(enable: true, header: ''),
            primaryXAxis: CategoryAxis(
              isInversed: true,
              maximumLabelWidth: 120,
              majorGridLines: const MajorGridLines(width: 0),
              majorTickLines: const MajorTickLines(size: 0),
              labelStyle: axisStyle,
            ),
            primaryYAxis: NumericAxis(
              minimum: 0,
              decimalPlaces: 0,
              isVisible: false,
              majorGridLines: const MajorGridLines(width: 0),
            ),
            series: <CartesianSeries<_BarDatum, String>>[
              BarSeries<_BarDatum, String>(
                name: label,
                dataSource: data,
                xValueMapper: (item, _) => item.label,
                yValueMapper: (item, _) => item.value,
                color: analyticsAccentText(context),
                borderRadius: const BorderRadius.horizontal(
                  right: Radius.circular(6),
                ),
                animationDuration: 450,
                dataLabelSettings: DataLabelSettings(
                  isVisible: true,
                  textStyle: TextStyle(
                    color: Theme.of(context).primaryColor,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompareSection extends StatelessWidget {
  const _CompareSection({required this.controller});

  final AdvancedAnalyticsController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selection = controller.compareSelection;
    final validation = controller.compareValidation;
    final message = controller.compareMessage ??
        (selection.isNotEmpty && validation != null ? validation : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AnalyticsSectionTitle(
          title: 'Compare events',
          subtitle:
              'Choose $kCompareMinEvents to $kCompareMaxEvents of your events. Each uses the same UTC range.',
        ),
        const SizedBox(height: 10),
        Text(
          'Selected ${selection.length} of $kCompareMaxEvents',
          key: const Key('advanced-compare-count'),
          style: poppinsRegularStyle(
            fontSize: 13,
            context: context,
            color: theme.primaryColor,
          ),
        ),
        if (selection.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in selection)
                InputChip(
                  key: Key('advanced-compare-chip-${item.id}'),
                  label: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text(
                      item.titleLabel,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  deleteButtonTooltipMessage: 'Remove ${item.titleLabel}',
                  onDeleted: () => controller.removeCompareEvent(item.id!),
                  side: BorderSide(
                    color: DynamicColor.yellowClr.withValues(alpha: 0.6),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('advanced-compare-choose'),
              onPressed: () => _openPicker(context),
              icon: const Icon(Icons.checklist_rounded),
              label: const Text('Choose events'),
              style: OutlinedButton.styleFrom(
                foregroundColor: analyticsAccentText(context),
                side: BorderSide(color: analyticsAccentText(context)),
              ),
            ),
            ElevatedButton.icon(
              key: const Key('advanced-compare-run'),
              onPressed: validation == null ? controller.runComparison : null,
              icon: const Icon(Icons.compare_arrows_rounded),
              label: const Text('Compare'),
              style: ElevatedButton.styleFrom(
                backgroundColor: DynamicColor.yellowClr,
                foregroundColor: kAnalyticsOnAccent,
                disabledForegroundColor:
                    kAnalyticsOnAccent.withValues(alpha: 0.38),
              ),
            ),
          ],
        ),
        if (message != null) ...[
          const SizedBox(height: 8),
          Text(
            message,
            key: const Key('advanced-compare-message'),
            style: poppinsRegularStyle(
              fontSize: 12.5,
              context: context,
              color: DynamicColor.redClr,
            ),
          ),
        ],
        const SizedBox(height: 16),
        _sliceView<EventComparison>(
          controller.comparison,
          retry: controller.runComparison,
          notFoundMessage: _compareNotFoundCopy,
          idle: const AnalyticsStateMessage(
            key: Key('advanced-compare-idle'),
            icon: Icons.compare_arrows_rounded,
            title: 'Pick events to compare',
            message: 'Results appear here after you tap Compare.',
          ),
          ready: (result) => _ComparisonResult(
            controller: controller,
            result: result,
          ),
        ),
      ],
    );
  }

  Future<void> _openPicker(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => ComparePickerSheet(controller: controller),
    );
  }
}

class ComparePickerSheet extends StatefulWidget {
  const ComparePickerSheet({super.key, required this.controller});

  final AdvancedAnalyticsController controller;

  @override
  State<ComparePickerSheet> createState() => _ComparePickerSheetState();
}

class _ComparePickerSheetState extends State<ComparePickerSheet> {
  late final TextEditingController _search;

  @override
  void initState() {
    super.initState();
    final controller = widget.controller;
    _search = TextEditingController(text: controller.pickerQuery);
    if (controller.pickerEvents.isEmpty && !controller.pickerLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) controller.loadPickerEvents();
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FractionallySizedBox(
      heightFactor: 0.88,
      child: ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) {
          final controller = widget.controller;
          final events = controller.pickerEvents;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: AnalyticsSectionTitle(
                        title: 'Choose events',
                        subtitle:
                            '${controller.compareSelection.length} of $kCompareMaxEvents selected',
                      ),
                    ),
                    TextButton(
                      key: const Key('advanced-picker-done'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(
                        'Done',
                        style: TextStyle(color: analyticsAccentText(context)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('advanced-picker-search'),
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    labelText: 'Search event title',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onSubmitted: (value) =>
                      controller.loadPickerEvents(query: value),
                ),
                if (controller.compareMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    controller.compareMessage!,
                    style: poppinsRegularStyle(
                      fontSize: 12.5,
                      context: context,
                      color: DynamicColor.redClr,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Expanded(
                  child: controller.pickerLoading && events.isEmpty
                      ? const AnalyticsLoadingBlock(label: 'Loading your events')
                      : controller.pickerProblem != null && events.isEmpty
                          ? ListView(
                              children: [
                                AnalyticsProblemPanel(
                                  problem: controller.pickerProblem!,
                                  onRetry: controller.loadPickerEvents,
                                ),
                              ],
                            )
                          : events.isEmpty
                              ? ListView(
                                  children: [
                                    AnalyticsStateMessage(
                                      key: const Key('advanced-picker-empty'),
                                      icon: Icons.event_note_outlined,
                                      title: controller.pickerQuery.isEmpty
                                          ? 'You do not have any events yet'
                                          : 'No events match this search',
                                    ),
                                  ],
                                )
                              : ListView.builder(
                                  itemCount: events.length +
                                      (controller.pickerHasMore ? 1 : 0),
                                  itemBuilder: (context, index) {
                                    if (index == events.length) {
                                      return Center(
                                        child: TextButton(
                                          key: const Key(
                                            'advanced-picker-more',
                                          ),
                                          onPressed: controller.pickerLoading
                                              ? null
                                              : () => controller
                                                  .loadPickerEvents(more: true),
                                          child: Text(
                                            controller.pickerLoading
                                                ? 'Loading…'
                                                : 'Load more events',
                                            style: TextStyle(
                                              color: analyticsAccentText(
                                                context,
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    final item = events[index];
                                    return CheckboxListTile(
                                      key: Key('advanced-picker-${item.id}'),
                                      value:
                                          controller.isCompareSelected(item.id!),
                                      activeColor: DynamicColor.yellowClr,
                                      checkColor: kAnalyticsOnAccent,
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(
                                        item.titleLabel,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: poppinsMediumStyle(
                                          fontSize: 14,
                                          context: context,
                                          color: theme.primaryColor,
                                        ),
                                      ),
                                      subtitle: Text(
                                        '${analyticsLifecycleLabel(item.lifecycle)} · ${formatAnalyticsWhen(item.startDateTime)}',
                                        style: poppinsRegularStyle(
                                          fontSize: 12,
                                          context: context,
                                          color: analyticsMutedText(context),
                                        ),
                                      ),
                                      onChanged: (_) =>
                                          controller.toggleCompareEvent(item),
                                    );
                                  },
                                ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ComparisonResult extends StatelessWidget {
  const _ComparisonResult({required this.controller, required this.result});

  final AdvancedAnalyticsController controller;
  final EventComparison result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metric = controller.compareMetric;
    final label = advancedMetricLabel(metric);
    final events = result.events;
    final data = [
      for (var i = 0; i < events.length; i++)
        _BarDatum(
          '${i + 1}. ${events[i].titleLabel}',
          events[i].coverage[metric]?.awaitingTracking == true
              ? null
              : events[i].recorded.valueFor(metric),
        ),
    ];
    final hasChartValue = data.any((item) => item.value != null);
    return Column(
      key: const Key('advanced-comparison'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnalyticsChoiceRow<String>(
          values: kAdvancedMetrics,
          selected: metric,
          labelOf: advancedMetricShortLabel,
          keyPrefix: 'advanced-compare-metric',
          onSelected: controller.setCompareMetric,
        ),
        const SizedBox(height: 12),
        if (hasChartValue)
          AnalyticsPanel(
            padding: const EdgeInsets.fromLTRB(8, 12, 12, 8),
            child: _HorizontalBarChart(data: data, label: label),
          )
        else
          AnalyticsStateMessage(
            key: const Key('advanced-compare-awaiting'),
            icon: Icons.sensors_off_outlined,
            title: 'Tracking data not yet available',
            message:
                'None of these events has recorded ${label.toLowerCase()} yet.',
          ),
        const SizedBox(height: 12),
        for (var i = 0; i < events.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AnalyticsPanel(
              key: Key('advanced-compare-row-${events[i].eventId}'),
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}. ${events[i].titleLabel}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: poppinsMediumStyle(
                      fontSize: 14,
                      context: context,
                      color: theme.primaryColor,
                    ),
                  ),
                  Builder(
                    builder: (context) {
                      final display = describeAdvancedCount(
                        events[i].recorded.valueFor(metric),
                        events[i].coverage[metric],
                      );
                      return _ValueRow(
                        label: label,
                        value: display.text,
                        caption: display.caption,
                      );
                    },
                  ),
                  AnalyticsHelperText(
                    'Going ${formatAnalyticsMetric(events[i].goingUsers)} · Interested ${formatAnalyticsMetric(events[i].interestedUsers)} (current saved choices)',
                  ),
                ],
              ),
            ),
          ),
        if (result.note != null) AnalyticsHelperText(result.note!),
      ],
    );
  }
}

class _AudienceSection extends StatelessWidget {
  const _AudienceSection({required this.controller});

  final AdvancedAnalyticsController controller;

  @override
  Widget build(BuildContext context) {
    return _sliceView<AudienceInsights>(
      controller.audience,
      retry: () => controller.loadCurrent(force: true),
      ready: (insights) {
        final minimum = insights.minimumAudience;
        final threshold = minimum == null
            ? 'the privacy threshold'
            : '$minimum people';
        if (insights.isInsufficient) {
          return AnalyticsStateMessage(
            key: const Key('advanced-audience-insufficient'),
            icon: Icons.privacy_tip_outlined,
            title: 'Not enough audience data yet',
            message:
                'To protect privacy, audience insights appear once at least $threshold have marked your events going or interested.',
          );
        }
        final empty = 'No group reaches $threshold yet.';
        return Column(
          key: const Key('advanced-audience'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnalyticsHelperText(
              'Based on profile preferences of people who currently have going or interested on your events. Groups smaller than $threshold are hidden. No names, emails, phone numbers, or ZIP codes are shown.',
            ),
            const SizedBox(height: 14),
            _AudiencePanel(
              key: const Key('advanced-audience-music'),
              title: 'Music preferences',
              groups: insights.music,
              emptyMessage: empty,
            ),
            const SizedBox(height: 12),
            _AudiencePanel(
              key: const Key('advanced-audience-lifestyle'),
              title: 'Lifestyle preferences',
              groups: insights.lifestyle,
              emptyMessage: empty,
            ),
            const SizedBox(height: 12),
            _AudiencePanel(
              key: const Key('advanced-audience-states'),
              title: 'Audience by state',
              groups: insights.states,
              emptyMessage: empty,
            ),
            if (insights.note != null) ...[
              const SizedBox(height: 10),
              AnalyticsHelperText(insights.note!),
            ],
          ],
        );
      },
    );
  }
}

class _AudiencePanel extends StatelessWidget {
  const _AudiencePanel({
    super.key,
    required this.title,
    required this.groups,
    required this.emptyMessage,
  });

  final String title;
  final List<AudienceGroup> groups;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    return AnalyticsPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnalyticsSectionTitle(title: title),
          const SizedBox(height: 10),
          AudienceBarList(groups: groups, emptyMessage: emptyMessage),
        ],
      ),
    );
  }
}

class AdvancedEventView extends StatelessWidget {
  const AdvancedEventView({
    super.key,
    required this.controller,
    required this.eventId,
    this.today,
  });

  final AdvancedAnalyticsController controller;
  final int eventId;
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    return AdvancedGateView(
      controller: controller,
      onRetry: () => controller.openEvent(eventId),
      unlockedBuilder: (context) => RefreshIndicator(
        color: DynamicColor.yellowClr,
        onRefresh: controller.refresh,
        child: ListView(
          key: const Key('advanced-event'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            AdvancedRangeSelector(
              range: controller.range,
              onChanged: controller.setRange,
              today: today,
            ),
            const SizedBox(height: 16),
            _sliceView<AdvancedEventAnalytics>(
              controller.event,
              retry: () => controller.loadEvent(eventId, force: true),
              notFoundMessage: _eventNotFoundCopy,
              ready: (detail) => _EventPerformance(detail: detail),
            ),
          ],
        ),
      ),
    );
  }
}

class _EventPerformance extends StatelessWidget {
  const _EventPerformance({required this.detail});

  final AdvancedEventAnalytics detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final timezone = detail.eventTimezone;
    final grouped = <String?, List<SourceCount>>{};
    for (final source in detail.sources) {
      grouped.putIfAbsent(source.action, () => []).add(source);
    }
    return Column(
      key: const Key('advanced-event-performance'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnalyticsSectionTitle(
          title: detail.titleLabel,
          subtitle: timezone == null
              ? 'Metrics use UTC.'
              : 'Event timezone $timezone · Metrics use UTC.',
        ),
        const SizedBox(height: 12),
        AnalyticsMetricGrid(
          children: [
            for (final metric in kAdvancedMetrics)
              CoverageMetricCard(
                key: Key('advanced-event-metric-$metric'),
                label: advancedMetricLabel(metric),
                display: describeAdvancedCount(
                  detail.recorded.valueFor(metric),
                  detail.coverage[metric],
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        _AudienceActionsPanel(
          going: detail.goingUsers,
          interested: detail.interestedUsers,
        ),
        const SizedBox(height: 18),
        AnalyticsPanel(
          key: const Key('advanced-event-sources'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AnalyticsSectionTitle(
                title: 'Where activity came from',
                subtitle: 'Recorded activity in this range, by source.',
              ),
              const SizedBox(height: 6),
              if (grouped.isEmpty)
                const AnalyticsHelperText(
                  'No tracked activity for this event in this range.',
                )
              else
                for (final entry in grouped.entries) ...[
                  const SizedBox(height: 8),
                  Text(
                    analyticsActionLabel(entry.key),
                    style: poppinsMediumStyle(
                      fontSize: 13.5,
                      context: context,
                      color: theme.primaryColor,
                    ),
                  ),
                  for (final source in entry.value)
                    _ValueRow(
                      label: analyticsSourceLabel(source.source),
                      value: source.count == null
                          ? '—'
                          : formatAnalyticsCount(source.count!),
                    ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}
