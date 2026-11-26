import 'package:flutter/material.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/analytics/advanced_analytics_models.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';

bool _isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// Near-black on the brand gold fill. White on `#d6a331` is about 2.3:1.
const Color kAnalyticsOnAccent = Color(0xFF1A1200);

/// Dark amber for text on light surfaces. Brand gold on white is about 2.3:1.
const Color kAnalyticsLightAccent = Color(0xFF7A4E00);

/// Helper text on light surfaces. `#9DA3B5` on white is about 2.5:1.
const Color kAnalyticsLightMuted = Color(0xFF4A5160);

Color analyticsAccentText(BuildContext context) => _isDark(context)
    ? DynamicColor.yellowClr
    : kAnalyticsLightAccent;

Color analyticsMutedText(BuildContext context) =>
    _isDark(context) ? DynamicColor.grayClr : kAnalyticsLightMuted;

Color analyticsPanelFill(BuildContext context) => _isDark(context)
    ? Colors.white.withValues(alpha: 0.04)
    : Colors.black.withValues(alpha: 0.025);

class AnalyticsPanel extends StatelessWidget {
  const AnalyticsPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: analyticsPanelFill(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: DynamicColor.yellowClr.withValues(alpha: 0.35),
        ),
      ),
      child: child,
    );
  }
}

class AnalyticsSectionTitle extends StatelessWidget {
  const AnalyticsSectionTitle({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: poppinsMediumStyle(
              fontSize: 17,
              context: context,
              color: theme.primaryColor,
            ),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: poppinsRegularStyle(
              fontSize: 12.5,
              context: context,
              color: analyticsMutedText(context),
            ),
          ),
        ],
      ],
    );
  }
}

class AnalyticsHelperText extends StatelessWidget {
  const AnalyticsHelperText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: poppinsRegularStyle(
        fontSize: 12.5,
        context: context,
        color: analyticsMutedText(context),
      ),
    );
  }
}

/// Two columns when there is room, one column on narrow screens or large text.
class AnalyticsMetricGrid extends StatelessWidget {
  const AnalyticsMetricGrid({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final columns = constraints.maxWidth >= 340 && scale <= 1.35 ? 2 : 1;
        final width = columns == 1
            ? constraints.maxWidth
            : (constraints.maxWidth - spacing) / 2;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

class CoverageMetricCard extends StatelessWidget {
  const CoverageMetricCard({
    super.key,
    required this.label,
    required this.display,
    this.help,
  });

  final String label;
  final MetricDisplay display;
  final String? help;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tracking = display.kind == MetricDisplayKind.trackingUnavailable;
    return Semantics(
      container: true,
      label: '$label: ${display.semanticValue}',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: tracking
                  ? DynamicColor.grayClr.withValues(alpha: 0.5)
                  : DynamicColor.yellowClr.withValues(alpha: 0.7),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: poppinsRegularStyle(
                  fontSize: 12.5,
                  context: context,
                  color: theme.primaryColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                display.text,
                style: poppinsMediumStyle(
                  fontSize: 22,
                  context: context,
                  color: display.hasValue
                      ? analyticsAccentText(context)
                      : analyticsMutedText(context),
                ),
              ),
              if (display.caption != null) ...[
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (tracking) ...[
                      Icon(
                        Icons.sensors_off_outlined,
                        size: 14,
                        color: analyticsMutedText(context),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        display.caption!,
                        style: poppinsRegularStyle(
                          fontSize: 11.5,
                          context: context,
                          color: analyticsMutedText(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (help != null && help!.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  help!,
                  style: poppinsRegularStyle(
                    fontSize: 11,
                    context: context,
                    color: analyticsMutedText(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AnalyticsStateMessage extends StatelessWidget {
  const AnalyticsStateMessage({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.actionKey,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnalyticsPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      child: Column(
        children: [
          Icon(icon, size: 30, color: analyticsAccentText(context)),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: poppinsMediumStyle(
              fontSize: 15,
              context: context,
              color: theme.primaryColor,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: poppinsRegularStyle(
                fontSize: 13,
                context: context,
                color: analyticsMutedText(context),
              ),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            ElevatedButton(
              key: actionKey,
              onPressed: onAction,
              style: ElevatedButton.styleFrom(
                backgroundColor: DynamicColor.yellowClr,
                foregroundColor: kAnalyticsOnAccent,
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

class AnalyticsLoadingBlock extends StatelessWidget {
  const AnalyticsLoadingBlock({super.key, this.label = 'Loading analytics'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: CircularProgressIndicator(color: DynamicColor.yellowClr),
        ),
      ),
    );
  }
}

/// Failure copy for one Premium section. Entitlement and session problems are
/// handled by the screen-level gate instead.
class AnalyticsProblemPanel extends StatelessWidget {
  const AnalyticsProblemPanel({
    super.key,
    required this.problem,
    required this.onRetry,
    this.notFoundMessage,
  });

  final AnalyticsProblem problem;
  final VoidCallback onRetry;
  final String? notFoundMessage;

  @override
  Widget build(BuildContext context) {
    final (icon, title, message) = switch (problem.kind) {
      AnalyticsProblemKind.network => (
          Icons.wifi_off_rounded,
          'You appear to be offline',
          problem.message,
        ),
      AnalyticsProblemKind.rateLimited => (
          Icons.hourglass_bottom_rounded,
          'Too many requests',
          'Analytics are limited to protect the service. Wait a moment, then try again.',
        ),
      AnalyticsProblemKind.validation => (
          Icons.event_busy_outlined,
          'Check the date range',
          problem.message,
        ),
      AnalyticsProblemKind.notFound => (
          Icons.search_off_rounded,
          'Event unavailable',
          notFoundMessage ?? problem.message,
        ),
      _ => (
          Icons.error_outline_rounded,
          'Analytics could not be loaded',
          problem.message,
        ),
    };
    return AnalyticsStateMessage(
      key: const Key('advanced-section-failure'),
      icon: icon,
      title: title,
      message: message,
      actionLabel: 'Try again',
      actionKey: const Key('advanced-retry'),
      onAction: onRetry,
    );
  }
}

class AnalyticsChoiceRow<T> extends StatelessWidget {
  const AnalyticsChoiceRow({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
    this.keyPrefix,
    this.keyOf,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;
  final String? keyPrefix;
  final String Function(T value)? keyOf;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          ChoiceChip(
            key: keyPrefix == null
                ? null
                : Key('$keyPrefix-${keyOf?.call(value) ?? value}'),
            label: Text(labelOf(value)),
            selected: value == selected,
            showCheckmark: false,
            selectedColor: DynamicColor.yellowClr,
            backgroundColor: analyticsPanelFill(context),
            side: BorderSide(
              color: DynamicColor.yellowClr.withValues(alpha: 0.5),
            ),
            labelStyle: poppinsRegularStyle(
              fontSize: 13,
              context: context,
              color: value == selected
                  ? kAnalyticsOnAccent
                  : theme.primaryColor,
            ),
            onSelected: (_) => onSelected(value),
          ),
      ],
    );
  }
}

class AdvancedRangeSelector extends StatefulWidget {
  const AdvancedRangeSelector({
    super.key,
    required this.range,
    required this.onChanged,
    this.today,
  });

  final AdvancedRange range;
  final ValueChanged<AdvancedRange> onChanged;
  final DateTime? today;

  @override
  State<AdvancedRangeSelector> createState() => _AdvancedRangeSelectorState();
}

class _AdvancedRangeSelectorState extends State<AdvancedRangeSelector> {
  String? _error;

  @override
  Widget build(BuildContext context) {
    final range = widget.range;
    final options = [...AdvancedRange.presets, 'custom'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnalyticsChoiceRow<Object>(
          values: options,
          selected: range.isCustom ? 'custom' : range,
          labelOf: (value) =>
              value is AdvancedRange ? value.shortLabel : 'Custom',
          keyPrefix: 'advanced-range',
          onSelected: (value) {
            if (value is AdvancedRange) {
              setState(() => _error = null);
              widget.onChanged(value);
            } else {
              _pickCustom();
            }
          },
        ),
        const SizedBox(height: 6),
        AnalyticsHelperText(
          '${range.label} · UTC',
          key: const Key('advanced-range-label'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 4),
          Text(
            _error!,
            key: const Key('advanced-range-error'),
            style: poppinsRegularStyle(
              fontSize: 12.5,
              context: context,
              color: DynamicColor.redClr,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _pickCustom() async {
    final now = widget.today ?? DateTime.now().toUtc();
    final today = DateTime(now.year, now.month, now.day);
    final current = widget.range;
    final initial = current.isCustom
        ? DateTimeRange(
            start: DateTime.parse(current.from!),
            end: DateTime.parse(current.to!),
          )
        : DateTimeRange(
            start: today.subtract(const Duration(days: 29)),
            end: today,
          );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 2),
      lastDate: today,
      initialDateRange: initial,
      helpText: 'Choose up to $kAdvancedMaxCustomDays days (UTC)',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
                primary: DynamicColor.yellowClr,
                onPrimary: kAnalyticsOnAccent,
              ),
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    _applyCustom(picked.start, picked.end);
  }

  void _applyCustom(DateTime start, DateTime end) {
    final error = validateAdvancedCustomRange(start, end);
    setState(() => _error = error);
    if (error != null) return;
    widget.onChanged(
      AdvancedRange.custom(
        from: formatAnalyticsDay(start),
        to: formatAnalyticsDay(end),
      ),
    );
  }
}

const List<(IconData, String)> kAdvancedFeatures = [
  (Icons.show_chart_rounded, 'Daily trends'),
  (Icons.travel_explore_rounded, 'Discovery performance'),
  (Icons.leaderboard_outlined, 'Top events'),
  (Icons.compare_arrows_rounded, 'Event comparison'),
  (Icons.groups_2_outlined, 'Audience insights'),
];

/// Entry point and lock state for Premium Analytics. There is deliberately
/// no purchase action here.
class AdvancedPremiumCard extends StatelessWidget {
  const AdvancedPremiumCard({
    super.key = const Key('analytics-advanced'),
    required this.access,
    this.revoked = false,
    this.onOpen,
    this.onCheckAgain,
  });

  final AnalyticsAccess? access;
  final bool revoked;
  final VoidCallback? onOpen;
  final VoidCallback? onCheckAgain;

  @override
  Widget build(BuildContext context) {
    final unlocked = !revoked && advancedAnalyticsUnlocked(access);
    final launchFree = access?.launchFree == true;
    final reason = access?.premiumReason;
    final muted = DynamicColor.whiteClr.withValues(alpha: 0.78);
    final title = unlocked
        ? launchFree ? 'Advanced Analytics is FREE at launch' : 'Advanced Analytics is enabled'
        : revoked
            ? 'Premium Analytics is no longer active'
            : 'Advanced Analytics is locked';
    final body = unlocked
        ? launchFree
            ? 'Your organizer access includes Advanced Analytics at no charge. Future subscriptions may be enabled after advance notice.'
            : 'Explore trends, discovery performance, top events, comparisons, and audience insights.'
        : revoked
            ? 'Groovkin could not confirm an active Premium subscription, so Advanced Analytics is locked again. Basic Analytics stays available.'
            : (reason == null || reason.isEmpty)
                ? 'Advanced Analytics stays locked until Groovkin confirms a verified store subscription.'
                : reason;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: DynamicColor.darkGrayClr,
        border: Border.all(
          color: DynamicColor.yellowClr.withValues(alpha: unlocked ? 0.8 : 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                unlocked ? Icons.insights_rounded : Icons.lock_outline_rounded,
                color: DynamicColor.yellowClr,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: poppinsMediumStyle(
                    fontSize: 16,
                    context: context,
                    color: DynamicColor.whiteClr,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: poppinsRegularStyle(
              fontSize: 13,
              context: context,
              color: DynamicColor.whiteClr,
            ),
          ),
          const SizedBox(height: 12),
          for (final (icon, label) in kAdvancedFeatures)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(
                    unlocked ? icon : Icons.lock_outline_rounded,
                    size: 16,
                    color: unlocked ? DynamicColor.yellowClr : muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: poppinsRegularStyle(
                        fontSize: 13,
                        context: context,
                        color: muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (unlocked && onOpen != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                key: const Key('analytics-open-advanced'),
                onPressed: onOpen,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Open Advanced Analytics'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: DynamicColor.yellowClr,
                  foregroundColor: kAnalyticsOnAccent,
                ),
              ),
            ),
          ],
          if (!unlocked) ...[
            const SizedBox(height: 6),
            Text(
              access?.paidPurchasingAvailable == true
                  ? 'Subscriptions are available from the Subscription screen.'
                  : 'Purchases are currently unavailable.',
              style: poppinsRegularStyle(
                fontSize: 13,
                context: context,
                color: DynamicColor.lightYellowClr,
              ),
            ),
            if (onCheckAgain != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('advanced-check-again'),
                onPressed: onCheckAgain,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Check again'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: DynamicColor.yellowClr,
                  side: BorderSide(color: DynamicColor.yellowClr),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class AudienceBarList extends StatelessWidget {
  const AudienceBarList({
    super.key,
    required this.groups,
    required this.emptyMessage,
  });

  final List<AudienceGroup> groups;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (groups.isEmpty) return AnalyticsHelperText(emptyMessage);
    final maxUsers = groups
        .map((group) => group.users ?? 0)
        .fold<int>(0, (a, b) => a > b ? a : b);
    return Column(
      children: [
        for (final group in groups)
          Semantics(
            container: true,
            label: group.users == null
                ? '${group.label}: count not available'
                : '${group.label}: ${group.users} people',
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            group.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: poppinsRegularStyle(
                              fontSize: 13,
                              context: context,
                              color: theme.primaryColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          group.users == null
                              ? '—'
                              : '${formatAnalyticsCount(group.users!)} people',
                          style: poppinsMediumStyle(
                            fontSize: 13,
                            context: context,
                            color: group.users == null
                                ? analyticsMutedText(context)
                                : analyticsAccentText(context),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        minHeight: 8,
                        value: maxUsers == 0 || group.users == null
                            ? 0
                            : group.users! / maxUsers,
                        color: analyticsAccentText(context),
                        backgroundColor:
                            DynamicColor.grayClr.withValues(alpha: 0.2),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
