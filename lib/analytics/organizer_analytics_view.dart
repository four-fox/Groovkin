import 'package:flutter/material.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/analytics/advanced_analytics_widgets.dart';
import 'package:groovkin/analytics/organizer_analytics_controller.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

class OrganizerAnalyticsView extends StatelessWidget {
  const OrganizerAnalyticsView({
    super.key,
    required this.controller,
    this.onEventSelected,
    this.onRetry,
    this.onOpenAdvanced,
    this.onOpenMarketIntelligence,
  });

  final OrganizerAnalyticsController controller;
  final ValueChanged<int>? onEventSelected;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenAdvanced;
  final VoidCallback? onOpenMarketIntelligence;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    switch (controller.phase) {
      case AnalyticsPhase.idle:
      case AnalyticsPhase.loading:
        return const Center(
          child: CircularProgressIndicator(key: Key('analytics-loading')),
        );
      case AnalyticsPhase.failure:
        return _StatusMessage(
          messageKey: _failureKey(controller.problem),
          message: controller.problem?.message ?? 'Analytics could not be loaded.',
          actionLabel: 'Try again',
          onAction: onRetry ?? controller.retry,
        );
      case AnalyticsPhase.ready:
        return _ReadyAnalytics(
          controller: controller,
          theme: theme,
          onEventSelected: onEventSelected,
          onOpenAdvanced: onOpenAdvanced,
          onOpenMarketIntelligence: onOpenMarketIntelligence,
        );
    }
  }
}

Key _failureKey(AnalyticsProblem? problem) {
  if (problem?.kind == AnalyticsProblemKind.unauthorized) {
    return const Key('analytics-unauthorized');
  }
  if (problem?.isOrganizerDenied == true) {
    return const Key('analytics-forbidden');
  }
  return const Key('analytics-failure');
}

class _ReadyAnalytics extends StatelessWidget {
  const _ReadyAnalytics({
    required this.controller,
    required this.theme,
    this.onEventSelected,
    this.onOpenAdvanced,
    this.onOpenMarketIntelligence,
  });

  final OrganizerAnalyticsController controller;
  final ThemeData theme;
  final ValueChanged<int>? onEventSelected;
  final VoidCallback? onOpenAdvanced;
  final VoidCallback? onOpenMarketIntelligence;

  @override
  Widget build(BuildContext context) {
    final overview = controller.overview;
    final counts = overview?.counts ?? const AnalyticsCounts();
    final audience = overview?.audience ?? const AnalyticsAudience();
    return RefreshIndicator(
      onRefresh: controller.load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Text(
            'Basic analytics',
            style: poppinsMediumStyle(
              fontSize: 18,
              context: context,
              color: theme.primaryColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Interested and going count unique people on your non-draft events. They are not ticket sales, attendance, registrations, or conversion.',
            style: poppinsRegularStyle(
              fontSize: 13,
              context: context,
              color: theme.primaryColor,
            ),
          ),
          if (overview?.definitions['counts_overlap'] != null) ...[
            const SizedBox(height: 6),
            Text(
              overview!.definitions['counts_overlap']!,
              style: poppinsRegularStyle(
                fontSize: 12,
                context: context,
                color: DynamicColor.grayClr,
              ),
            ),
          ],
          const SizedBox(height: 14),
          _KpiGrid(counts: counts, audience: audience, theme: theme),
          const SizedBox(height: 22),
          _EventsSection(
            controller: controller,
            theme: theme,
            onEventSelected: onEventSelected,
          ),
          const SizedBox(height: 22),
          _MusicTagSection(
            tags: controller.musicTags,
            problem: controller.musicTagProblem,
            theme: theme,
          ),
          const SizedBox(height: 22),
          if (controller.showsMarketIntelligence) ...[
            Card(
              key: const Key('analytics-market-intelligence-card'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Market Intelligence',
                      style: poppinsMediumStyle(
                        fontSize: 18,
                        context: context,
                        color: theme.primaryColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Explore privacy-safe registered-user preferences and registered venues by area. Free for Event Organizers.',
                      style: poppinsRegularStyle(
                        fontSize: 13,
                        context: context,
                        color: theme.primaryColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const Key('analytics-open-market-intelligence'),
                      onPressed: onOpenMarketIntelligence,
                      icon: const Icon(Icons.travel_explore),
                      label: const Text('Explore local markets'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 22),
          ],
          AdvancedPremiumCard(
            access: controller.access,
            onOpen: onOpenAdvanced,
            onCheckAgain: controller.refreshAccess,
          ),
        ],
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({
    required this.counts,
    required this.audience,
    required this.theme,
  });

  final AnalyticsCounts counts;
  final AnalyticsAudience audience;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final cards = [
      _Kpi('Total events', counts.totalEvents, 'analytics-kpi-total'),
      _Kpi('Upcoming events', counts.upcomingCount, 'analytics-kpi-upcoming'),
      _Kpi('Ongoing events', counts.ongoingCount, 'analytics-kpi-ongoing'),
      _Kpi('Completed events', counts.completedCount, 'analytics-kpi-completed'),
      _Kpi('Interested users', audience.interestedUsers, 'analytics-kpi-interested'),
      _Kpi('Going users', audience.goingUsers, 'analytics-kpi-going'),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.7,
      children: [
        for (final card in cards)
          _MetricCard(label: card.label, value: card.value, cardKey: card.keyName, theme: theme),
      ],
    );
  }
}

class _Kpi {
  const _Kpi(this.label, this.value, this.keyName);
  final String label;
  final int? value;
  final String keyName;
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.cardKey,
    required this.theme,
  });

  final String label;
  final int? value;
  final String cardKey;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key(cardKey),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: DynamicColor.yellowClr.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            formatAnalyticsMetric(value),
            style: poppinsMediumStyle(
              fontSize: 22,
              context: context,
              color: DynamicColor.yellowClr,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: poppinsRegularStyle(
              fontSize: 13,
              context: context,
              color: theme.primaryColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _EventsSection extends StatelessWidget {
  const _EventsSection({
    required this.controller,
    required this.theme,
    this.onEventSelected,
  });

  final OrganizerAnalyticsController controller;
  final ThemeData theme;
  final ValueChanged<int>? onEventSelected;

  @override
  Widget build(BuildContext context) {
    final page = controller.eventsPage;
    final events = page?.events ?? const <OrganizerAnalyticsEvent>[];
    final total = controller.overview?.counts.totalEvents;
    final noOwnedEvents = (total ?? 0) == 0 && events.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Your events',
          style: poppinsMediumStyle(
            fontSize: 18,
            context: context,
            color: theme.primaryColor,
          ),
        ),
        const SizedBox(height: 8),
        _EventFilters(controller: controller, theme: theme),
        if (controller.filterError != null) ...[
          const SizedBox(height: 8),
          Text(
            controller.filterError!,
            key: const Key('analytics-filter-error'),
            style: poppinsRegularStyle(
              fontSize: 13,
              context: context,
              color: DynamicColor.redClr,
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (controller.eventsLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: CircularProgressIndicator(key: Key('analytics-events-loading')),
            ),
          )
        else if (controller.eventsProblem != null)
          _StatusMessage(
            messageKey: const Key('analytics-events-failure'),
            message: controller.eventsProblem!.message,
            actionLabel: 'Try again',
            onAction: controller.reloadEvents,
          )
        else if (noOwnedEvents)
          const Text(
            'You do not have any events yet.',
            key: Key('analytics-empty-events'),
          )
        else if (events.isEmpty)
          const Text(
            'No events match these filters.',
            key: Key('analytics-empty-filter'),
          )
        else
          for (final event in events)
            _EventTile(
              event: event,
              theme: theme,
              onTap: event.id == null || onEventSelected == null
                  ? null
                  : () => onEventSelected!(event.id!),
            ),
        if (!controller.eventsLoading && controller.eventsProblem == null)
          _Pager(controller: controller, theme: theme),
      ],
    );
  }
}

class _EventFilters extends StatefulWidget {
  const _EventFilters({required this.controller, required this.theme});

  final OrganizerAnalyticsController controller;
  final ThemeData theme;

  @override
  State<_EventFilters> createState() => _EventFiltersState();
}

class _EventFiltersState extends State<_EventFilters> {
  late final TextEditingController _search;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: widget.controller.query);
  }

  @override
  void didUpdateWidget(covariant _EventFilters oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_search.text != widget.controller.query) {
      _search.text = widget.controller.query;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KeyedSubtree(
          key: const Key('analytics-lifecycle'),
          child: DropdownButtonFormField<String>(
          key: ValueKey('analytics-lifecycle-${controller.lifecycle}'),
          initialValue: kOrganizerEventLifecycles.contains(controller.lifecycle)
              ? controller.lifecycle
              : 'all',
          decoration: const InputDecoration(labelText: 'Lifecycle'),
          items: [
            for (final value in kOrganizerEventLifecycles)
              DropdownMenuItem(
                value: value,
                child: Text(analyticsLifecycleLabel(value)),
              ),
          ],
          onChanged: (value) {
            if (value == null) return;
            controller.applyEventFilters(lifecycle: value);
          },
        ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('analytics-search'),
          controller: _search,
          decoration: const InputDecoration(
            labelText: 'Search event title',
          ),
          textInputAction: TextInputAction.search,
          onSubmitted: (value) => controller.applyEventFilters(query: value),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: const Key('analytics-from'),
              onPressed: () => _pickDate(isFrom: true),
              child: Text(controller.from == null ? 'From date' : 'From ${controller.from}'),
            ),
            OutlinedButton(
              key: const Key('analytics-to'),
              onPressed: () => _pickDate(isFrom: false),
              child: Text(controller.to == null ? 'To date' : 'To ${controller.to}'),
            ),
            if (controller.from != null || controller.to != null)
              TextButton(
                onPressed: () => controller.applyEventFilters(from: null, to: null),
                child: const Text('Clear dates'),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null || !mounted) return;
    final month = picked.month.toString().padLeft(2, '0');
    final day = picked.day.toString().padLeft(2, '0');
    final formatted = '${picked.year}-$month-$day';
    if (isFrom) {
      await widget.controller.applyEventFilters(from: formatted);
    } else {
      await widget.controller.applyEventFilters(to: formatted);
    }
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.event,
    required this.theme,
    this.onTap,
  });

  final OrganizerAnalyticsEvent event;
  final ThemeData theme;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final timezone = event.eventTimezone;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          key: Key('analytics-event-${event.id ?? event.titleLabel}'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: DynamicColor.yellowClr.withValues(alpha: 0.45)),
          ),
          onTap: onTap,
          title: Text(
            event.titleLabel,
            style: poppinsMediumStyle(
              fontSize: 15,
              context: context,
              color: theme.primaryColor,
            ),
          ),
          subtitle: Text(
            '${analyticsLifecycleLabel(event.lifecycle)} · ${formatAnalyticsWhen(event.startDateTime)}'
            '${timezone == null ? '' : ' · $timezone'}\n'
            'Interested ${formatAnalyticsMetric(event.interestedUsers)} · Going ${formatAnalyticsMetric(event.goingUsers)}',
            style: poppinsRegularStyle(
              fontSize: 12,
              context: context,
              color: theme.primaryColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _Pager extends StatelessWidget {
  const _Pager({required this.controller, required this.theme});

  final OrganizerAnalyticsController controller;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final pagination = controller.eventsPage?.pagination;
    final current = pagination?.currentPage ?? controller.page;
    final last = pagination?.lastPage ?? current;
    if (last <= 1) return const SizedBox.shrink();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TextButton(
          key: const Key('analytics-prev-page'),
          onPressed: current > 1 ? () => controller.changePage(current - 1) : null,
          child: const Text('Previous'),
        ),
        Text(
          'Page $current of $last',
          style: poppinsRegularStyle(
            fontSize: 13,
            context: context,
            color: theme.primaryColor,
          ),
        ),
        TextButton(
          key: const Key('analytics-next-page'),
          onPressed: current < last ? () => controller.changePage(current + 1) : null,
          child: const Text('Next'),
        ),
      ],
    );
  }
}

class _MusicTagSection extends StatelessWidget {
  const _MusicTagSection({
    required this.tags,
    required this.problem,
    required this.theme,
  });

  final MusicTagBreakdown? tags;
  final AnalyticsProblem? problem;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final points = tags?.points ?? const <MusicTagPoint>[];
    return Column(
      key: const Key('analytics-music-tags'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Event music tags',
          style: poppinsMediumStyle(
            fontSize: 18,
            context: context,
            color: theme.primaryColor,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          tags?.descriptionLabel ?? MusicTagBreakdown.fallbackDescription,
          style: poppinsRegularStyle(
            fontSize: 13,
            context: context,
            color: theme.primaryColor,
          ),
        ),
        const SizedBox(height: 10),
        if (problem != null)
          Text(
            problem!.message,
            key: const Key('analytics-music-failure'),
            style: poppinsRegularStyle(
              fontSize: 13,
              context: context,
              color: DynamicColor.redClr,
            ),
          )
        else if (points.isEmpty)
          Text(
            'No music tags on your events yet.',
            key: const Key('analytics-music-empty'),
            style: poppinsRegularStyle(
              fontSize: 14,
              context: context,
              color: theme.primaryColor,
            ),
          )
        else ...[
          SizedBox(
            height: 220,
            child: SfCartesianChart(
              palette: [DynamicColor.yellowClr],
              primaryXAxis: const CategoryAxis(
                majorGridLines: MajorGridLines(width: 0),
              ),
              series: <CartesianSeries<MusicTagPoint, String>>[
                ColumnSeries<MusicTagPoint, String>(
                  dataSource: points,
                  xValueMapper: (point, _) => point.label,
                  yValueMapper: (point, _) => point.count ?? 0,
                  dataLabelSettings: const DataLabelSettings(isVisible: true),
                ),
              ],
            ),
          ),
          for (final point in points)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${point.label} · ${formatAnalyticsMetric(point.count)} events',
                style: poppinsRegularStyle(
                  fontSize: 14,
                  context: context,
                  color: theme.primaryColor,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({
    required this.messageKey,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final Key messageKey;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              key: messageKey,
              textAlign: TextAlign.center,
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              ElevatedButton(
                key: const Key('analytics-retry'),
                onPressed: onAction,
                style: ElevatedButton.styleFrom(
                  backgroundColor: DynamicColor.yellowClr,
                  foregroundColor: DynamicColor.whiteClr,
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class OrganizerEventAnalyticsView extends StatelessWidget {
  const OrganizerEventAnalyticsView({
    super.key,
    required this.controller,
    this.onRetry,
    this.onOpenAdvanced,
  });

  final EventAnalyticsController controller;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenAdvanced;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    switch (controller.phase) {
      case AnalyticsPhase.idle:
      case AnalyticsPhase.loading:
        return const Center(
          child: CircularProgressIndicator(key: Key('event-analytics-loading')),
        );
      case AnalyticsPhase.failure:
        return _StatusMessage(
          messageKey: const Key('event-analytics-failure'),
          message: controller.problem?.message ?? 'Event analytics could not be loaded.',
          actionLabel: 'Try again',
          onAction: onRetry ?? controller.load,
        );
      case AnalyticsPhase.ready:
        final detail = controller.detail;
        if (detail == null) {
          return const _StatusMessage(
            messageKey: Key('event-analytics-failure'),
            message: 'Event analytics could not be loaded.',
          );
        }
        final event = detail.event;
        final engagement = detail.engagement;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              event.titleLabel,
              style: poppinsMediumStyle(
                fontSize: 20,
                context: context,
                color: theme.primaryColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${analyticsLifecycleLabel(event.lifecycle)} · ${formatAnalyticsWhen(event.startDateTime)}',
              style: poppinsRegularStyle(
                fontSize: 14,
                context: context,
                color: theme.primaryColor,
              ),
            ),
            if (event.location != null) ...[
              const SizedBox(height: 4),
              Text(
                event.location!,
                style: poppinsRegularStyle(
                  fontSize: 14,
                  context: context,
                  color: theme.primaryColor,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Interested ${formatAnalyticsMetric(engagement.interestedUsers)} · Going ${formatAnalyticsMetric(engagement.goingUsers)}',
              key: const Key('event-analytics-engagement'),
              style: poppinsMediumStyle(
                fontSize: 16,
                context: context,
                color: theme.primaryColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'These counts are distinct people who marked this event. They are not ticket sales, attendance, or registrations.',
              style: poppinsRegularStyle(
                fontSize: 13,
                context: context,
                color: theme.primaryColor,
              ),
            ),
            if (engagement.notTracked.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Not included: ${engagement.notTracked.join(', ')}.',
                key: const Key('event-analytics-not-tracked'),
                style: poppinsRegularStyle(
                  fontSize: 13,
                  context: context,
                  color: theme.primaryColor,
                ),
              ),
            ],
            if (onOpenAdvanced != null) ...[
              const SizedBox(height: 20),
              ElevatedButton.icon(
                key: const Key('event-analytics-open-advanced'),
                onPressed: onOpenAdvanced,
                icon: const Icon(Icons.insights_rounded),
                label: const Text('View advanced performance'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: DynamicColor.yellowClr,
                  foregroundColor: DynamicColor.whiteClr,
                ),
              ),
            ],
          ],
        );
    }
  }
}
