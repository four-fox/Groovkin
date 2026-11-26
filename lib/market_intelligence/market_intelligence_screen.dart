import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:groovkin/Components/Network/Url.dart';
import 'package:groovkin/Components/colors.dart';
import 'package:groovkin/Components/grayClrBgAppBar.dart';
import 'package:groovkin/Components/textStyle.dart';
import 'package:groovkin/Routes/app_pages.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/eventController.dart';
import 'package:groovkin/View/bottomNavigation/homeTabs/eventsFlow/venueDiscoveryModel.dart';
import 'package:groovkin/analytics/organizer_analytics_models.dart';
import 'package:groovkin/location/location_contract.dart';
import 'package:groovkin/market_intelligence/market_intelligence_controller.dart';
import 'package:groovkin/market_intelligence/market_intelligence_models.dart';
import 'package:map_location_picker/map_location_picker.dart';

class MarketIntelligenceScreen extends StatefulWidget {
  const MarketIntelligenceScreen({
    super.key,
    this.controller,
    this.onPlanVenue,
  });

  final MarketIntelligenceController? controller;
  final Future<void> Function(CompactVenue venue)? onPlanVenue;

  @override
  State<MarketIntelligenceScreen> createState() =>
      _MarketIntelligenceScreenState();
}

class _MarketIntelligenceScreenState extends State<MarketIntelligenceScreen> {
  late final MarketIntelligenceController controller;
  late final TextEditingController postalController;
  bool showMap = false;

  @override
  void initState() {
    super.initState();
    controller = widget.controller ?? MarketIntelligenceController();
    postalController = TextEditingController(text: controller.postalCode);
    controller.addListener(_rebuild);
    if (controller.phase == AnalyticsPhase.idle) controller.initialize();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    controller.removeListener(_rebuild);
    controller.dispose();
    postalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: customAppBar(
        theme: Theme.of(context),
        text: 'Market Intelligence',
      ),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    if (controller.phase == AnalyticsPhase.loading ||
        controller.phase == AnalyticsPhase.idle) {
      return const Center(
        child: CircularProgressIndicator(key: Key('market-access-loading')),
      );
    }
    if (controller.fatalProblem != null ||
        controller.phase == AnalyticsPhase.failure) {
      final problem = controller.fatalProblem;
      final key = problem?.kind == AnalyticsProblemKind.unauthorized
          ? const Key('market-unauthorized')
          : problem?.kind == AnalyticsProblemKind.forbidden
              ? const Key('market-forbidden')
              : const Key('market-access-failure');
      return _CenteredMessage(
        messageKey: key,
        message: problem?.message ?? 'Market Intelligence could not be opened.',
        action: controller.initialize,
      );
    }
    return RefreshIndicator(
      onRefresh: controller.loadCountries,
      child: ListView(
        key: const Key('market-intelligence-screen'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Text(
            'Explore a local market',
            style: poppinsMediumStyle(
              fontSize: 20,
              context: context,
              color: Theme.of(context).primaryColor,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Results summarize registered-user preferences. They do not guarantee event demand, attendance, or ticket purchases.',
            key: Key('market-demand-disclaimer'),
          ),
          const SizedBox(height: 16),
          _filters(context),
          const SizedBox(height: 18),
          if (controller.loadingResults)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: CircularProgressIndicator(
                    key: Key('market-results-loading')),
              ),
            )
          else ...[
            if (controller.audienceProblem != null)
              _ProblemCard(
                key: const Key('market-audience-error'),
                title: 'Audience insights unavailable',
                problem: controller.audienceProblem!,
                onRetry: controller.search,
              )
            else if (controller.audience != null)
              _AudienceSection(audience: controller.audience!),
            if (controller.audience != null ||
                controller.audienceProblem != null)
              const SizedBox(height: 20),
            if (controller.venuesProblem != null && controller.venues.isEmpty)
              _ProblemCard(
                key: const Key('market-venues-error'),
                title: 'Registered venues unavailable',
                problem: controller.venuesProblem!,
                onRetry: controller.search,
              )
            else if (controller.audience != null ||
                controller.venues.isNotEmpty)
              _venues(context),
          ],
        ],
      ),
    );
  }

  Widget _filters(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Area',
              style: poppinsMediumStyle(
                fontSize: 16,
                context: context,
                color: theme.primaryColor,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _scopeChip(MarketScopeType.state, 'State / Province'),
                _scopeChip(MarketScopeType.city, 'City'),
                _scopeChip(MarketScopeType.postal, 'ZIP / Postal'),
                _scopeChip(MarketScopeType.radius, 'Near me'),
              ],
            ),
            const SizedBox(height: 12),
            if (controller.scopeType != MarketScopeType.radius) ...[
              DropdownButtonFormField<LocationPlace>(
                key: const Key('market-country'),
                initialValue: _catalogValue(
                  controller.countries,
                  controller.country,
                ),
                decoration: const InputDecoration(labelText: 'Country'),
                items: controller.countries
                    .map((place) => DropdownMenuItem(
                          value: place,
                          child: Text(place.name),
                        ))
                    .toList(),
                onChanged: controller.loadingCountries
                    ? null
                    : (value) => controller.selectCountry(value),
              ),
              if (controller.catalogError != null) ...[
                const SizedBox(height: 6),
                Text(controller.catalogError!,
                    key: const Key('market-catalog-error')),
              ],
            ],
            if (controller.scopeType == MarketScopeType.state ||
                controller.scopeType == MarketScopeType.city) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<LocationPlace>(
                key: const Key('market-state'),
                initialValue: _catalogValue(
                  controller.states,
                  controller.state,
                ),
                decoration: InputDecoration(
                  labelText:
                      controller.country?.code == 'CA' ? 'Province' : 'State',
                ),
                items: controller.states
                    .map((place) => DropdownMenuItem(
                          value: place,
                          child: Text(place.name),
                        ))
                    .toList(),
                onChanged: controller.loadingStates
                    ? null
                    : (value) => controller.selectState(value),
              ),
            ],
            if (controller.scopeType == MarketScopeType.city) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const Key('market-city'),
                initialValue: controller.city,
                decoration: const InputDecoration(labelText: 'City'),
                items: controller.cities
                    .map((name) =>
                        DropdownMenuItem(value: name, child: Text(name)))
                    .toList(),
                onChanged:
                    controller.loadingCities ? null : controller.selectCity,
              ),
            ],
            if (controller.scopeType == MarketScopeType.postal) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('market-postal'),
                controller: postalController,
                textCapitalization: TextCapitalization.characters,
                keyboardType: controller.country?.code == 'US'
                    ? TextInputType.number
                    : TextInputType.text,
                decoration: InputDecoration(
                  labelText: controller.country?.code == 'CA'
                      ? 'Postal code'
                      : 'ZIP code',
                  hintText:
                      controller.country?.code == 'CA' ? 'M5V 3A8' : '01234',
                ),
                onChanged: controller.setPostalCode,
              ),
            ],
            if (controller.scopeType == MarketScopeType.radius) ...[
              const Text(
                'Your location is requested only when you explore this radius. If permission is denied, no coordinates are sent.',
                key: Key('market-radius-permission-note'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                key: const Key('market-radius'),
                initialValue: controller.radiusMiles,
                decoration: const InputDecoration(labelText: 'Radius'),
                items: marketRadiusMiles
                    .map((miles) => DropdownMenuItem(
                          value: miles,
                          child: Text('$miles miles'),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) controller.setRadius(value);
                },
              ),
            ],
            if (controller.formError != null) ...[
              const SizedBox(height: 10),
              Text(
                controller.formError!,
                key: const Key('market-form-error'),
                style: TextStyle(color: DynamicColor.lightRedClr),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('market-search'),
              onPressed: controller.loadingResults ? null : controller.search,
              icon: const Icon(Icons.search),
              label: const Text('Explore this area'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scopeChip(MarketScopeType type, String label) {
    return ChoiceChip(
      key: Key('market-scope-${type.name}'),
      label: Text(label),
      selected: controller.scopeType == type,
      onSelected: (_) {
        controller.setScopeType(type);
        if (type != MarketScopeType.postal) postalController.clear();
      },
    );
  }

  LocationPlace? _catalogValue(
    List<LocationPlace> choices,
    LocationPlace? selected,
  ) {
    if (selected == null) return null;
    for (final choice in choices) {
      if (choice.code == selected.code) return choice;
    }
    return null;
  }

  Widget _venues(BuildContext context) {
    final venues = controller.venues;
    return Column(
      key: const Key('market-venues-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Registered venues',
                style: poppinsMediumStyle(
                  fontSize: 18,
                  context: context,
                  color: Theme.of(context).primaryColor,
                ),
              ),
            ),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                    value: false, icon: Icon(Icons.list), label: Text('List')),
                ButtonSegment(
                    value: true,
                    icon: Icon(Icons.map_outlined),
                    label: Text('Map')),
              ],
              selected: {showMap},
              onSelectionChanged: (value) =>
                  setState(() => showMap = value.first),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (venues.isEmpty)
          const Padding(
            key: Key('market-venues-empty'),
            padding: EdgeInsets.symmetric(vertical: 20),
            child:
                Text('No eligible registered venues were found in this area.'),
          )
        else if (showMap)
          _venueMap()
        else
          ...venues.map((venue) => _VenueCard(
                venue: venue,
                onTap: () => _openVenue(venue),
              )),
        if (!showMap && controller.hasMoreVenues)
          Center(
            child: TextButton(
              key: const Key('market-load-more-venues'),
              onPressed:
                  controller.loadingMore ? null : controller.loadMoreVenues,
              child: controller.loadingMore
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Load more venues'),
            ),
          ),
        if (controller.venuesProblem != null && venues.isNotEmpty)
          Text(
            controller.venuesProblem!.message,
            key: const Key('market-venue-page-error'),
          ),
      ],
    );
  }

  Widget _venueMap() {
    if (controller.markers.isEmpty) {
      return const Padding(
        key: Key('market-map-empty'),
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Text('No eligible venue markers are available for this area.'),
      );
    }
    final first = controller.markers.first;
    return Column(
      children: [
        if (controller.markersTruncated)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'The map shows the first 200 eligible venues. Use a narrower area for more detail.',
              key: Key('market-markers-truncated'),
            ),
          ),
        SizedBox(
          key: const Key('market-venue-map'),
          height: 340,
          child: GoogleMap(
            initialCameraPosition: CameraPosition(
              target: LatLng(first.latitude!, first.longitude!),
              zoom: 9,
            ),
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            markers: controller.markers
                .map((venue) => Marker(
                      markerId: MarkerId('${venue.id}'),
                      position: LatLng(venue.latitude!, venue.longitude!),
                      infoWindow: InfoWindow(title: venue.venueName ?? 'Venue'),
                      onTap: () => _openVenue(venue),
                    ))
                .toSet(),
          ),
        ),
      ],
    );
  }

  Future<void> _openVenue(CompactVenue venue) async {
    await controller.loadVenueDetail(venue.id);
    if (!mounted || controller.fatalProblem != null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => _VenueDetailSheet(
          detail: controller.venueDetail,
          problem: controller.detailProblem,
          onRetry: () async {
            await controller.loadVenueDetail(venue.id);
            setModalState(() {});
          },
          onPlan:
              controller.venueDetail == null ? null : () => _planAtVenue(venue),
        ),
      ),
    );
  }

  Future<void> _planAtVenue(CompactVenue venue) async {
    Navigator.of(context).pop();
    final override = widget.onPlanVenue;
    if (override != null) {
      await override(venue);
      return;
    }
    if (!Get.isRegistered<EventController>()) {
      Get.snackbar(
        'Create an event first',
        'Open My Events and create an event, then select this registered venue.',
      );
      return;
    }
    final eventController = Get.find<EventController>();
    await eventController.prepareNewEventForm();
    eventController.selectVenue(venue);
    Get.toNamed(Routes.upGradeEvents);
  }
}

class _AudienceSection extends StatelessWidget {
  const _AudienceSection({required this.audience});
  final MarketAudience audience;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('market-audience-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Registered-user preferences',
          style: poppinsMediumStyle(
            fontSize: 18,
            context: context,
            color: Theme.of(context).primaryColor,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'Privacy threshold: at least ${audience.minimumRespondents} distinct respondents. Small or unsafe buckets are omitted.',
          key: const Key('market-privacy-threshold'),
        ),
        if (audience.note != null) ...[
          const SizedBox(height: 5),
          Text(audience.note!),
        ],
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth >= 700
                ? (constraints.maxWidth - 12) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: width,
                  child: _DimensionCard(
                    title: 'Music',
                    dimension: audience.music,
                    cardKey: const Key('market-music'),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _DimensionCard(
                    title: 'Lifestyle',
                    dimension: audience.lifestyle,
                    cardKey: const Key('market-lifestyle'),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _DimensionCard extends StatelessWidget {
  const _DimensionCard({
    required this.title,
    required this.dimension,
    required this.cardKey,
  });
  final String title;
  final MarketPreferenceDimension dimension;
  final Key cardKey;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: cardKey,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: poppinsMediumStyle(
                fontSize: 16,
                context: context,
                color: Theme.of(context).primaryColor,
              ),
            ),
            const SizedBox(height: 8),
            if (dimension.status == 'measured' &&
                dimension.preferences.isNotEmpty)
              ...dimension.preferences.map((preference) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(child: Text(preference.name)),
                        Text(
                          '${preference.users} users',
                          key: Key('market-preference-${preference.itemId}'),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ))
            else
              Text(
                _statusMessage(dimension.status),
                key: Key('market-status-${dimension.status}'),
              ),
            if (dimension.note != null) ...[
              const SizedBox(height: 5),
              Text(dimension.note!, style: const TextStyle(fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }

  String _statusMessage(String status) => switch (status) {
        'measured_suppressed' =>
          'Responses were measured, but every publishable value was privacy-suppressed.',
        'insufficient_respondents' =>
          'The minimum respondent threshold was not met. The exact total is hidden.',
        'missing_data' =>
          'No usable preference responses are available. This does not mean zero demand.',
        'unavailable' =>
          'This preference view is unavailable for the selected area.',
        'measured' => 'Measured results contain no publishable buckets.',
        _ => 'This preference view is currently unavailable.',
      };
}

class _VenueCard extends StatelessWidget {
  const _VenueCard({required this.venue, required this.onTap});
  final CompactVenue venue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final image = venue.image;
    final imageUrl = image == null
        ? null
        : image.startsWith('http')
            ? image
            : '${Url().imageUrl}$image';
    return Card(
      key: Key('market-venue-${venue.id}'),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundImage: imageUrl == null ? null : NetworkImage(imageUrl),
          child: imageUrl == null ? const Icon(Icons.location_city) : null,
        ),
        title: Text(venue.venueName ?? 'Registered venue'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (venue.addressLabel.isNotEmpty) Text(venue.addressLabel),
            if (venue.distance?.value != null)
              Text('${venue.distance!.value!.toStringAsFixed(1)} miles away'),
            if (venue.maxOccupancy != null)
              Text('Capacity: ${venue.maxOccupancy}'),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

class _VenueDetailSheet extends StatelessWidget {
  const _VenueDetailSheet({
    required this.detail,
    required this.problem,
    required this.onRetry,
    this.onPlan,
  });
  final MarketVenueDetail? detail;
  final AnalyticsProblem? problem;
  final Future<void> Function() onRetry;
  final VoidCallback? onPlan;

  @override
  Widget build(BuildContext context) {
    if (detail == null) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                problem?.message ?? 'Venue details could not be loaded.',
                key: const Key('market-venue-detail-error'),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    final location = detail!.location;
    final contact = detail!.publicBusinessContact;
    final social = contact['social_links'] is Map
        ? Map<String, dynamic>.from(contact['social_links'] as Map)
        : const <String, dynamic>{};
    final address = location['address_label']?.toString();
    final occupancy = detail!.capacity['max_occupancy']?.toString();
    final seating = detail!.capacity['max_seating']?.toString();
    final opening = detail!.operatingHours['opening_hours']?.toString();
    final closing = detail!.operatingHours['closing_hours']?.toString();
    final phone = contact['phone_number']?.toString();
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, scroll) => ListView(
          key: const Key('market-venue-detail'),
          controller: scroll,
          padding: const EdgeInsets.all(20),
          children: [
            Text(detail!.venueName,
                style: Theme.of(context).textTheme.headlineSmall),
            if (address != null && address.isNotEmpty) Text(address),
            const SizedBox(height: 14),
            if (occupancy != null) Text('Maximum occupancy: $occupancy'),
            if (seating != null) Text('Maximum seating: $seating'),
            if (opening != null || closing != null)
              Text(
                  'Hours: ${opening ?? 'Not listed'} – ${closing ?? 'Not listed'}'),
            if (phone != null && phone.isNotEmpty)
              Text('Business phone: $phone'),
            if (detail!.amenities.isNotEmpty)
              _itemLine('Amenities', detail!.amenities),
            if (detail!.permits.isNotEmpty)
              _itemLine('Permits', detail!.permits),
            if (detail!.capabilities.isNotEmpty)
              _itemLine('Capabilities', detail!.capabilities),
            if (social.values
                .any((value) => value != null && '$value'.isNotEmpty)) ...[
              const SizedBox(height: 10),
              const Text('Public social links are available for this venue.'),
            ],
            const SizedBox(height: 16),
            const Text(
              'Venue negotiation and chat use Groovkin’s existing event request flow. Create an event and send it to this venue; chat becomes available through that existing workflow.',
              key: Key('market-venue-workflow-guidance'),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('market-plan-at-venue'),
              onPressed: onPlan,
              icon: const Icon(Icons.event_available),
              label: const Text('Plan an event at this venue'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemLine(String label, List<MarketVenueItem> items) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text('$label: ${items.map((item) => item.name).join(', ')}'),
      );
}

class _ProblemCard extends StatelessWidget {
  const _ProblemCard({
    super.key,
    required this.title,
    required this.problem,
    required this.onRetry,
  });
  final String title;
  final AnalyticsProblem problem;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(problem.message),
              const SizedBox(height: 8),
              TextButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
        ),
      );
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({
    required this.messageKey,
    required this.message,
    required this.action,
  });
  final Key messageKey;
  final String message;
  final Future<void> Function() action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, key: messageKey, textAlign: TextAlign.center),
              const SizedBox(height: 14),
              FilledButton(onPressed: action, child: const Text('Try again')),
            ],
          ),
        ),
      );
}
