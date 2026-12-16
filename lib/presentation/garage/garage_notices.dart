import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../history/history_repository.dart';
import '../../vehicle/care/vehicle_care_repository.dart';
import '../../vehicle/vehicle.dart';
import '../../vehicle/vehicle_repository.dart';
import '../widgets/design_system.dart';
import 'care_format.dart';
import 'vehicle_editor_screen.dart';

/// Asks whether the car plugged into a real scanner is the vehicle in use,
/// before its odometer is saved to that vehicle: "Is this your Work ute?"
/// with the car's reading, or "This isn't your Work ute" when its VIN says
/// so. Renders nothing when there is nothing to ask (see
/// [VehicleCareRepository.carCheck]).
class CarCheckCard extends StatelessWidget {
  const CarCheckCard({
    super.key,
    this.vehicleId,
    this.padding = EdgeInsets.zero,
  });

  /// Only a question about this vehicle (its own page); any when null.
  final String? vehicleId;

  /// Around the card, when it shows.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    // Optional, so a screen tested without the garage still builds.
    final care = Provider.of<VehicleCareRepository?>(context);
    final garage = Provider.of<VehicleRepository?>(context);
    final check = care?.carCheck;
    if (care == null || garage == null || check == null) {
      return const SizedBox.shrink();
    }
    if (vehicleId != null && check.vehicleId != vehicleId) {
      return const SizedBox.shrink();
    }
    final vehicle = garage.byId(check.vehicleId);
    if (vehicle == null) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: switch (check.kind) {
        CarCheckKind.confirm => _confirm(context, care, check, vehicle),
        CarCheckKind.otherCar => _otherCar(
          context,
          care,
          garage,
          check,
          vehicle,
        ),
      },
    );
  }

  Widget _confirm(
    BuildContext context,
    VehicleCareRepository care,
    CarCheck check,
    Vehicle vehicle,
  ) {
    final km = check.km!;
    final saved = check.savedKm;
    final name = vehicle.displayName;
    final reads = 'The car plugged in reads ${CareFormat.km(km)}';
    final message = saved == null
        ? '$reads. If it’s your $name, it becomes its odometer.'
        : km > saved
        ? '$reads – far more than the ${CareFormat.km(saved)} saved for '
              'your $name, so it hasn’t been saved.'
        : '$reads – less than the ${CareFormat.km(saved)} saved for your '
              '$name, so it hasn’t been saved.';
    return _NoticeCard(
      icon: Icons.sensors_rounded,
      title: 'Is this your $name?',
      message: message,
      actions: [
        _quiet('Not this car', () {
          Haptics.tap();
          care.dismissCarCheck();
        }),
        _action('Use ${CareFormat.km(km)}', () async {
          final messenger = ScaffoldMessenger.maybeOf(context);
          try {
            await care.confirmCar();
            Haptics.success();
          } catch (_) {
            Haptics.warn();
            messenger
              ?..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text('Couldn’t save the odometer. Try again.'),
                ),
              );
          }
        }),
      ],
    );
  }

  Widget _otherCar(
    BuildContext context,
    VehicleCareRepository care,
    VehicleRepository garage,
    CarCheck check,
    Vehicle vehicle,
  ) {
    final name = vehicle.displayName;
    final other = garage.byId(check.matchingVehicleId);
    return _NoticeCard(
      icon: Icons.directions_car_filled_rounded,
      title: 'This isn’t your $name',
      message: other == null
          ? 'The car plugged in has a different VIN from your $name, so its '
                'odometer isn’t saved to it.'
          : 'The car plugged in has the VIN saved for your '
                '${other.displayName}, so its odometer isn’t saved to your '
                '$name.',
      actions: [
        _quiet('Not now', () {
          Haptics.tap();
          care.dismissCarCheck();
        }),
        if (other == null)
          _action('Add vehicle', () {
            Haptics.tap();
            VehicleEditorScreen.open(context);
          })
        else
          _action('Switch to ${other.displayName}', () async {
            final messenger = ScaffoldMessenger.maybeOf(context);
            try {
              await garage.setActive(other.id);
              Haptics.success();
            } catch (_) {
              Haptics.warn();
              messenger
                ?..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(
                    content: Text('Couldn’t switch vehicles. Try again.'),
                  ),
                );
            }
          }),
      ],
    );
  }
}

/// Says calmly, once, that saved garage data could not be read: what was set
/// aside, or that it couldn't be opened and nothing was changed (with a way
/// to try again). Renders nothing when everything loaded as saved.
class SavedDataNotice extends StatelessWidget {
  const SavedDataNotice({
    super.key,
    this.includeGarage = true,
    this.padding = EdgeInsets.zero,
  });

  /// Also the vehicles themselves, not just their service history.
  final bool includeGarage;

  /// Around the notice, when it shows.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final care = Provider.of<VehicleCareRepository?>(context);
    final garage = includeGarage
        ? Provider.of<VehicleRepository?>(context)
        : null;
    // Saved reports belong with the vehicles, so they show where those do.
    final history = includeGarage
        ? Provider.of<HistoryRepository?>(context)
        : null;
    final showGarage = garage != null && garage.hasLoadNotice;
    final showCare = care != null && care.hasLoadNotice;
    final showHistory = history != null && history.hasLoadNotice;
    if (!showGarage && !showCare && !showHistory) {
      return const SizedBox.shrink();
    }
    final retry =
        (showGarage && garage.loadProblem == LoadProblem.unreadable) ||
        (showCare && care.loadProblem == LoadProblem.unreadable) ||
        (showHistory && history.loadProblem == LoadProblem.unreadable);
    final message = [
      if (showGarage) garageMessage(garage),
      if (showCare) careMessage(care),
      if (showHistory) historyMessage(history),
    ].join(' ');

    return Padding(
      padding: padding,
      child: _NoticeCard(
        icon: Icons.info_outline_rounded,
        title: retry
            ? 'Couldn’t open some saved data'
            : 'Some saved data was set aside',
        message: message,
        actions: [
          if (retry)
            _quiet('Try again', () async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              final ok = [
                if (showGarage) await garage.retryLoad(),
                if (showCare) await care.retryLoad(),
                if (showHistory) await history.retryLoad(),
              ].every((done) => done);
              if (!ok) {
                Haptics.warn();
                messenger
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Still couldn’t open it. Try again in a moment.',
                      ),
                    ),
                  );
              }
            }),
          _action('OK', () {
            Haptics.tap();
            if (showGarage) garage.dismissLoadNotice();
            if (showCare) care.dismissLoadNotice();
            if (showHistory) history.dismissLoadNotice();
          }),
        ],
      ),
    );
  }

  /// What happened to the saved vehicles.
  @visibleForTesting
  static String garageMessage(VehicleRepository garage) =>
      switch (garage.loadProblem) {
        LoadProblem.unreadable =>
          'Your vehicles couldn’t be opened just now, so nothing has been '
              'changed.',
        LoadProblem.reset =>
          'Your saved vehicles couldn’t be read, so they’ve been set aside.',
        null =>
          'Some saved vehicles couldn’t be read, so they’ve been set aside. '
              'The rest are here as usual.',
      };

  /// What happened to the saved reports.
  @visibleForTesting
  static String historyMessage(HistoryRepository history) =>
      switch (history.loadProblem) {
        LoadProblem.unreadable =>
          'Your saved reports couldn’t be opened just now, so nothing has '
              'been changed.',
        LoadProblem.reset =>
          'Your saved reports couldn’t be read, so they’ve been set aside.',
        null =>
          'Some saved reports couldn’t be read, so they’ve been set aside. '
              'The rest are here as usual.',
      };

  /// What happened to the service history.
  @visibleForTesting
  static String careMessage(VehicleCareRepository care) =>
      switch (care.loadProblem) {
        LoadProblem.unreadable =>
          'Your service history couldn’t be opened just now, so nothing has '
              'been changed.',
        LoadProblem.reset =>
          'Your service history couldn’t be read, so it’s been set aside and '
              'a new one started.',
        null =>
          'Some service records couldn’t be read, so they’ve been set aside. '
              'Everything else is here as usual.',
      };
}

Widget _quiet(String label, VoidCallback onPressed) => TextButton(
  onPressed: onPressed,
  style: TextButton.styleFrom(
    foregroundColor: BrandColors.muted,
    minimumSize: const Size(44, 44),
  ),
  child: Text(label),
);

Widget _action(String label, VoidCallback onPressed) => TextButton(
  onPressed: onPressed,
  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
  child: Text(label),
);

/// A calm card: an icon well, a title that is announced when it appears, a
/// sentence or two, and its actions at the end (they wrap at large text).
class _NoticeCard extends StatelessWidget {
  const _NoticeCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.actions,
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: Surfaces.raised,
                  ),
                  child: Icon(icon, size: 20, color: BrandColors.lightGrey),
                ),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      liveRegion: true,
                      container: true,
                      child: Text(title, style: text.titleMedium),
                    ),
                    const SizedBox(height: Space.xs),
                    Text(message, style: text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.s),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: Space.s,
            children: actions,
          ),
        ],
      ),
    );
  }
}
