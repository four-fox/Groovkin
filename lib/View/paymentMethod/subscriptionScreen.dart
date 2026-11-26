import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/Network/API.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/billing/native_billing_coordinator.dart';
import 'package:groovkin/billing/native_subscription_panel.dart';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key, this.coordinator});

  final NativeBillingCoordinator? coordinator;

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  late final NativeBillingCoordinator _billing =
      widget.coordinator ?? NativeBillingCoordinator.instance;
  bool _noticeQueued = false;

  @override
  void initState() {
    super.initState();
    _billing.addListener(_statusChanged);
    _statusChanged();
  }

  void _statusChanged() {
    if (!mounted) return;
    if (_noticeQueued || _billing.status?.isLaunchFree != true) return;
    final accountId = API().sp.read('userId')?.toString();
    if (accountId == null || accountId.isEmpty) return;
    final key = 'launch_free_explained_$accountId';
    if (API().sp.read(key) == true) return;
    _noticeQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _billing.status?.isLaunchFree != true) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('FREE at launch'),
          content: const Text(
            'Eligible Event Organizers can use the analytics features Groovkin enables for their account at no charge during launch. No purchase or renewal is created. Future subscriptions may be enabled after advance notice.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
      API().sp.write(key, true);
    });
  }

  @override
  void dispose() {
    _billing.removeListener(_statusChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isFromSettingScreen =
        Get.arguments is Map && Get.arguments['isFromSettingScreen'] == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Organizer subscription'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Organizer analytics access',
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your access and purchasing options are controlled by Groovkin. '
              'Basic Analytics and Market Intelligence remain free for eligible Event Organizers.',
            ),
            const SizedBox(height: 20),
            NativeSubscriptionPanel(coordinator: _billing),
            if (!isFromSettingScreen) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => Get.toNamed(
                  Routes.serviceScreen,
                  arguments: {'addMoreService': 1},
                ),
                child: const Text('Continue'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
