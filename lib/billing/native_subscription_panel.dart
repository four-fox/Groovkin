import 'package:flutter/material.dart';
import 'package:groovkin/billing/native_billing_coordinator.dart';
import 'package:groovkin/billing/native_billing_models.dart';
import 'package:groovkin/billing/organizer_subscription_models.dart';
import 'package:intl/intl.dart';

class NativeSubscriptionPanel extends StatefulWidget {
  const NativeSubscriptionPanel({
    super.key,
    this.coordinator,
    this.initialize = true,
  });

  final NativeBillingCoordinator? coordinator;
  final bool initialize;

  @override
  State<NativeSubscriptionPanel> createState() =>
      _NativeSubscriptionPanelState();
}

class _NativeSubscriptionPanelState extends State<NativeSubscriptionPanel> {
  late final NativeBillingCoordinator coordinator =
      widget.coordinator ?? NativeBillingCoordinator.instance;

  @override
  void initState() {
    super.initState();
    coordinator.addListener(_changed);
    if (widget.initialize) {
      coordinator.initializeFromStoredSession();
    }
  }

  @override
  void dispose() {
    coordinator.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final status = coordinator.status;
    final busy = coordinator.phase == NativeBillingPhase.loading ||
        coordinator.phase == NativeBillingPhase.purchasing ||
        coordinator.phase == NativeBillingPhase.verifying;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _VerifiedStatusCard(status: status),
        const SizedBox(height: 16),
        if (busy) const LinearProgressIndicator(),
        if (busy) const SizedBox(height: 12),
        if (status?.purchasingAllowed == true && coordinator.products.isNotEmpty) ...[
          for (final product in coordinator.products)
            _ProductTile(
              product: product,
              selected: identical(product, coordinator.selectedProduct),
              enabled: !busy,
              onTap: () => coordinator.selectProduct(product),
            ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed:
                coordinator.canPurchase ? coordinator.purchaseSelected : null,
            child: Text(
              status?.canAccessPremium == true
                  ? 'Premium active'
                  : 'Subscribe securely',
            ),
          ),
        ] else if (!busy && status?.isLaunchFree != true &&
            status?.hasVerifiedAccess != true) ...[
          const _UnavailableCard(),
        ],
        const SizedBox(height: 10),
        if (status?.purchasingAllowed == true) OutlinedButton(
          onPressed:
              coordinator.canRestore ? coordinator.restorePurchases : null,
          child: const Text('Restore Purchases'),
        ),
        if (coordinator.phase == NativeBillingPhase.pending) ...[
          const SizedBox(height: 12),
          const Text(
            'Your purchase is pending with the store. Premium stays locked '
            'until Groovkin verifies it.',
            textAlign: TextAlign.center,
          ),
        ],
        if (coordinator.message != null) ...[
          const SizedBox(height: 12),
          Text(
            coordinator.message!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
        if (coordinator.errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            coordinator.errorMessage!,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: busy ? null : coordinator.refresh,
            child: const Text('Try again'),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          status?.isLaunchFree == true
              ? 'Basic Analytics, Advanced Analytics and Market Intelligence are FREE at launch where your organizer access allows them. Subscriptions may be enabled in the future after advance notice.'
              : 'Prices and renewal terms are supplied by the App Store or Google Play. Advanced access follows Groovkin’s verified status.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final NativeStoreProduct product;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).disabledColor,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(product.name),
                    const SizedBox(height: 3),
                    Text(
                      product.renewalDescription,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                product.localizedPrice,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VerifiedStatusCard extends StatelessWidget {
  const _VerifiedStatusCard({required this.status});

  final SubscriptionStatus? status;

  @override
  Widget build(BuildContext context) {
    final subscription = status?.subscription;
    final launchFree = status?.isLaunchFree == true;
    final verified = status?.hasVerifiedAccess == true;
    final active = status?.grantsPremium == true;
    final expiry = launchFree ? null : _date(subscription?.entitledUntil);
    final lines = <String>[
      launchFree ? 'FREE at launch for Event Organizers'
          : verified && active ? 'Verified subscription active'
          : status?.verifiedSubscriptionExists == true
              ? 'Subscription not currently active' : 'No subscription',
      if (launchFree) 'Complimentary access; no purchase or renewal is scheduled.',
      if (launchFree && status?.verifiedSubscriptionExists == true)
        'A verified store subscription also exists on this account (${status?.verifiedSubscriptionState ?? 'state unavailable'}).',
      if (!launchFree && subscription?.plan != null) 'Plan: ${subscription!.plan}',
      if (!launchFree && subscription?.lifecycle != null)
        'Status: ${subscription!.lifecycle!.replaceAll('_', ' ')}',
      if (expiry != null)
        '${subscription?.autoRenewing == true ? 'Renews' : 'Access until'}: $expiry',
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active
            ? Colors.green.withValues(alpha: 0.12)
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < lines.length; index++)
              Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 4),
                child: Text(
                  lines[index],
                  style: index == 0
                      ? Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String? _date(String? raw) {
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return raw;
    return DateFormat.yMMMd().add_jm().format(parsed.toLocal());
  }
}

class _UnavailableCard extends StatelessWidget {
  const _UnavailableCard();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Icon(
              Icons.lock_clock_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 8),
            const Text(
              'Subscriptions are not available yet',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Groovkin Premium will appear here after the store account and '
              'products are fully configured.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
