import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/telemetry/redactor.dart';
import '../../core/theme/app_theme.dart';
import '../../history/history_repository.dart';
import '../../vehicle/battery/battery_test_store.dart';
import '../../vehicle/care/vehicle_care_repository.dart';
import '../../vehicle/vehicle_repository.dart';
import '../motion/reveal.dart';
import '../widgets/common.dart';
import '../widgets/haptics.dart';
import 'battery_test_section.dart';
import 'garage_notices.dart';
import 'garage_screen.dart';
import 'vehicle_care_sections.dart';
import 'vehicle_editor_screen.dart';

/// One vehicle's page: what is due next, its tyre placard, its latest
/// battery test, its service history, saved reports and details.
class VehicleDetailScreen extends StatefulWidget {
  const VehicleDetailScreen({super.key, required this.vehicleId});
  final String vehicleId;

  static Future<void> open(BuildContext context, String id) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => VehicleDetailScreen(vehicleId: id)));

  @override
  State<VehicleDetailScreen> createState() => _VehicleDetailScreenState();
}

class _VehicleDetailScreenState extends State<VehicleDetailScreen> {
  bool _showVin = false;

  Future<void> _delete() async {
    final repo = context.read<VehicleRepository>();
    final care = context.read<VehicleCareRepository>();
    final batteryTests = Provider.of<BatteryTestStore?>(context, listen: false);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String message) => messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radius),
        ),
        title: const Text('Remove vehicle?'),
        content: const Text(
          'Its service history, reminders, tyre pressures and battery test '
          'results are deleted from this phone too. Saved reports stay in '
          'your history.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: BrandColors.muted),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: BrandColors.danger),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await repo.remove(widget.vehicleId);
      } catch (_) {
        say('Couldn’t remove the vehicle. Try again.');
        return;
      }
      try {
        await care.removeVehicle(widget.vehicleId);
      } catch (e) {
        // The vehicle is gone, so its records are out of sight. The garage
        // remembers it was removed, and the next time the app opens they are
        // removed (VehicleCareRepository.bindScanner).
        debugPrint('Care records not removed: $e');
        say(
          'Its service history couldn’t be deleted yet – it will be removed '
          'next time the app opens.',
        );
      }
      try {
        await batteryTests?.removeVehicle(widget.vehicleId);
      } catch (e) {
        // They stay listed in the battery test's history (results for a
        // removed car still show there) and can be deleted one by one.
        debugPrint('Battery tests not removed: $e');
      }
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.watch<VehicleRepository>();
    final v = repo.byId(widget.vehicleId);
    if (v == null) return const Scaffold(body: SizedBox.shrink());
    final reports = context.watch<HistoryRepository>().forVehicle(v.id);
    final isActive = repo.active?.id == v.id;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Edit',
            onPressed: () => VehicleEditorScreen.open(context, vehicle: v),
            icon: const Icon(Icons.edit_outlined),
          ),
          const SizedBox(width: Space.xs),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.s,
            Space.screen,
            Space.xl,
          ),
          children: [
            // Both render nothing unless there is something to say.
            const SavedDataNotice(
              includeGarage: false,
              padding: EdgeInsets.only(bottom: Space.l),
            ),
            Reveal(
              offset: const Offset(0, 10),
              child: VehicleHeaderCard(
                vehicle: v,
                active: isActive,
                onUse: () {
                  Haptics.success();
                  repo.setActive(v.id);
                },
              ),
            ),
            CarCheckCard(
              vehicleId: v.id,
              padding: const EdgeInsets.only(top: Space.l),
            ),
            Reveal(
              index: 1,
              offset: const Offset(0, 10),
              child: UpNextSection(vehicle: v),
            ),
            Reveal(
              index: 2,
              offset: const Offset(0, 10),
              child: TyrePressureSection(vehicle: v),
            ),
            Reveal(
              index: 3,
              offset: const Offset(0, 10),
              child: LatestBatteryTestSection(vehicle: v, active: isActive),
            ),
            Reveal(
              index: 4,
              offset: const Offset(0, 10),
              child: ServiceHistorySection(vehicle: v),
            ),
            Reveal(
              index: 5,
              offset: const Offset(0, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('Reports'),
                  if (reports.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        'No saved reports for this vehicle yet.',
                        style: text.bodyMedium?.copyWith(
                          color: BrandColors.muted,
                        ),
                      ),
                    )
                  else
                    ReportList(reports: reports, showVehicle: false),
                ],
              ),
            ),
            Reveal(
              index: 6,
              offset: const Offset(0, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('Details'),
                  MghCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.screen,
                      vertical: Space.s,
                    ),
                    child: Column(
                      children: [
                        _DetailRow('Make', v.make),
                        _DetailRow('Model', v.model),
                        _DetailRow('Year', v.year?.toString()),
                        _DetailRow('Engine', v.engine),
                        _DetailRow(
                          'VIN',
                          v.vin == null
                              ? null
                              : (_showVin ? v.vin! : Redactor.maskVin(v.vin!)),
                          emptyLabel: 'Not saved',
                          trailing: v.vin == null
                              ? null
                              : IconButton(
                                  tooltip: _showVin ? 'Hide VIN' : 'Show VIN',
                                  onPressed: () =>
                                      setState(() => _showVin = !_showVin),
                                  icon: Icon(
                                    _showVin
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    size: 20,
                                    color: BrandColors.muted,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Space.xxl),
            Center(
              child: TextButton.icon(
                onPressed: _delete,
                style: TextButton.styleFrom(
                  foregroundColor: BrandColors.danger,
                  minimumSize: const Size(44, 48),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                label: const Text('Remove vehicle'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A label and its value. Missing values read quietly as "Not added".
class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value, {this.emptyLabel, this.trailing});
  final String label;
  final String? value;
  final String? emptyLabel;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final has = value != null && value!.isNotEmpty;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(color: BrandColors.muted),
            ),
          ),
          const SizedBox(width: Space.m),
          Expanded(
            flex: 3,
            child: Text(
              has ? value! : (emptyLabel ?? 'Not added'),
              textAlign: TextAlign.end,
              style: text.bodyMedium?.copyWith(
                fontWeight: has ? FontWeight.w600 : FontWeight.w400,
                color: has ? BrandColors.white : BrandColors.muted,
                fontFeatures: AppTheme.tabular,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
