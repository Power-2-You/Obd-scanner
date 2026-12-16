import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ai/ai_models.dart';
import '../../app/app_services.dart';
import '../../device/connection_controller.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../history/diagnostic_report.dart';
import '../../history/history_repository.dart';
import '../../history/report_builder.dart';
import '../../history/report_content.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/trip_computer.dart';
import '../../vehicle/vehicle.dart';
import '../../vehicle/vehicle_repository.dart';
import '../widgets/design_system.dart';
import 'report_parts.dart';
import 'report_section.dart';
import 'report_share.dart';
import 'report_summary.dart';

/// A diagnostic report: what the car reported when it was made, laid out
/// for the owner and ready to send to a mechanic or a buyer. A draft can be
/// saved to the garage; a saved report can be shared or deleted.
class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, required this.report, required this.saved});
  final DiagnosticReport report;
  final bool saved;

  /// Builds a fresh report from the current session.
  static Future<void> openDraft(
    BuildContext context, {
    String? aiQuestion,
    AiMechanicAnswer? aiAnswer,
  }) {
    var r = ReportBuilder.snapshot(
      connection: context.read<ConnectionController>(),
      faults: context.read<FaultScanController>(),
      live: context.read<LiveDataController>(),
      vehicle: context.read<VehicleRepository>().active,
      trip: _trip(context),
    );
    if (aiAnswer != null) {
      r = r.copyWith(aiQuestion: aiQuestion, aiAnswer: aiAnswer);
    }
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReportScreen(report: r, saved: false)),
    );
  }

  /// The trip so far. It is optional in a report, so a screen built without
  /// the app's trip computer still gets a report, just without a trip.
  static TripSnapshot? _trip(BuildContext context) {
    try {
      return context.read<TripComputer>().trip;
    } on ProviderNotFoundException {
      return null;
    }
  }

  static Future<void> openSaved(BuildContext context, DiagnosticReport r) =>
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ReportScreen(report: r, saved: true)),
      );

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  late DiagnosticReport _report = widget.report;
  late bool _saved = widget.saved;
  late final _notes = TextEditingController(text: widget.report.notes);

  /// True while the PDF is being made.
  bool _makingPdf = false;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  DiagnosticReport get _current => _report.copyWith(notes: _notes.text.trim());

  Future<void> _save() async {
    final history = context.read<HistoryRepository>();
    final messenger = ScaffoldMessenger.of(context);
    final telemetry = context.read<AppServices>().telemetry;
    try {
      await history.save(_current);
    } catch (e, st) {
      // The repository leaves its list as it was, so what is on screen still
      // matches what is on the phone. Say so calmly and let them try again.
      telemetry.recordError(e, st, context: 'report.save');
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Couldn’t save the report just now. Nothing was changed; please '
            'try again.',
          ),
        ),
      );
      return;
    }
    telemetry.count('report.saved', {
      'codes': _current.codeCount,
      'simulated': _current.isSimulated,
    });
    Haptics.success();
    setState(() => _saved = true);
    messenger.showSnackBar(
      const SnackBar(content: Text('Report saved to your garage')),
    );
  }

  /// Where the share sheet points from on iPad.
  static Rect? _origin(BuildContext from) {
    final box = from.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _shareText(BuildContext from) async {
    final telemetry = context.read<AppServices>().telemetry;
    final messenger = ScaffoldMessenger.of(context);
    telemetry.count('report.shared');
    try {
      await ReportShare.text(_current, origin: _origin(from));
    } catch (e, st) {
      telemetry.recordError(e, st, context: 'report.share');
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Couldn’t open sharing just now. Please try again.'),
        ),
      );
    }
  }

  Future<void> _sharePdf(BuildContext from) async {
    if (_makingPdf) return;
    final telemetry = context.read<AppServices>().telemetry;
    final messenger = ScaffoldMessenger.of(context);
    final origin = _origin(from);
    setState(() => _makingPdf = true);
    telemetry.count('report.shared');
    try {
      await ReportShare.pdf(_current, origin: origin);
    } catch (e, st) {
      telemetry.recordError(e, st, context: 'report.pdf');
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Couldn’t make the PDF just now. Please try again, or share the '
            'report as text.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _makingPdf = false);
    }
  }

  Future<void> _showShareOptions(BuildContext from) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => _ShareSheet(
          onPdf: () {
            Navigator.pop(sheet);
            _sharePdf(from);
          },
          onText: () {
            Navigator.pop(sheet);
            _shareText(from);
          },
        ),
      );

  Future<void> _delete() async {
    final history = context.read<HistoryRepository>();
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final telemetry = context.read<AppServices>().telemetry;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete report?'),
        content: const Text(
          'This removes the report from this phone, and from your account '
          'backup if it is switched on.',
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: BrandColors.muted),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: BrandColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await history.remove(_report.id);
      } catch (e, st) {
        telemetry.recordError(e, st, context: 'report.delete');
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Couldn’t delete the report just now. It is still saved; '
              'please try again.',
            ),
          ),
        );
        return;
      }
      nav.pop();
    }
  }

  void _assignVehicle(Vehicle v) {
    setState(() {
      // The profile travels without its VIN, as everywhere in reports.
      _report = _report.copyWith(
        vehicleId: v.id,
        vehicle: v.toJson(includeVin: false),
        notes: _notes.text,
      );
      _saved = false;
    });
  }

  Future<void> _chooseVehicle(List<Vehicle> vehicles) async {
    final picked = await showModalBottomSheet<Vehicle>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) =>
          _VehicleSheet(vehicles: vehicles, selectedId: _report.vehicleId),
    );
    if (picked != null && picked.id != _report.vehicleId) {
      _assignVehicle(picked);
    }
  }

  /// The vehicle is the title of the document. With vehicles in the garage it
  /// doubles as the picker.
  Widget _vehicleTitle(DiagnosticReport r, List<Vehicle> vehicles) {
    final style = Theme.of(context).textTheme.headlineSmall!;
    if (vehicles.isEmpty) {
      return Semantics(header: true, child: Text(r.vehicleName, style: style));
    }
    final named = r.vehicle != null;
    return MergeSemantics(
      child: Semantics(
        header: true,
        child: Pressable(
          onTap: () => _chooseVehicle(vehicles),
          pressedScale: 0.98,
          borderRadius: BorderRadius.circular(Radii.control),
          semanticHint: 'Chooses which vehicle this report is for',
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    named ? r.vehicleName : 'Choose a vehicle',
                    style: named
                        ? style
                        : style.copyWith(color: BrandColors.muted),
                  ),
                ),
                const SizedBox(width: Space.xs),
                const Icon(Icons.expand_more_rounded, color: BrandColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    final c = ReportContent(r);
    final text = Theme.of(context).textTheme;
    final vehicles = context.watch<VehicleRepository>().vehicles;
    final width = MediaQuery.sizeOf(context).width;
    // Centred at most 560 wide on iPad.
    final side = math.max(Space.screen, (width - 560) / 2);
    final freezeTrigger = r.freezeFrame?.triggerCode;
    var n = 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.saved ? 'Saved report' : 'Diagnostic report'),
        actions: [
          Builder(
            builder: (bctx) => IconButton(
              tooltip: 'Share',
              onPressed: () => _showShareOptions(bctx),
              icon: const Icon(Icons.ios_share_rounded),
            ),
          ),
          if (widget.saved)
            IconButton(
              tooltip: 'Delete',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      // A report is a bounded document, so it is built in full: a section
      // someone opened stays open while they scroll, and the entrance plays
      // once.
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          side,
          Space.s,
          side,
          Space.xxl + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (r.isSimulated)
              const Padding(
                padding: EdgeInsets.only(bottom: Space.m),
                child: SimulatedBanner(),
              ),
            Reveal(
              index: n++,
              offset: const Offset(0, 10),
              scale: 1,
              child: ReportSummaryCard(
                report: r,
                vehicleTitle: _vehicleTitle(r, vehicles),
              ),
            ),
            const SizedBox(height: Space.m),
            Reveal(
              index: n++,
              offset: const Offset(0, 10),
              scale: 1,
              child: ReportKeyFacts(report: r),
            ),
            ReportSection(
              title: 'Fault codes',
              icon: Icons.warning_amber_rounded,
              count: r.faultScan.storedKnown ? r.codeCount : null,
              child: FaultCodesCard(report: r),
            ),
            // Someone who added the AI's answer to the report finds it next
            // to the codes it explains, clearly marked as interpretation.
            if (r.aiAnswer != null)
              ReportSection(
                title: 'AI explanation',
                icon: Icons.auto_awesome,
                child: AiExplanationCard(report: r),
              ),
            if (r.recordsDetails) ...[
              ReportSection(
                title: freezeTrigger == null
                    ? 'Freeze frame'
                    : 'Freeze frame · $freezeTrigger',
                icon: Icons.camera_outlined,
                child: r.freezeFrame == null
                    ? NoteCard(c.freezeFrameMissing!)
                    : FactCard(
                        intro: c.freezeFrameIntro,
                        facts: c.freezeFrameFacts,
                      ),
              ),
              ReportSection(
                title: 'Readiness monitors',
                icon: Icons.fact_check_outlined,
                count: r.readiness?.fitted.length,
                child: r.readiness == null
                    ? NoteCard(c.readinessMissing!)
                    : ReadinessCard(report: r),
              ),
              ReportSection(
                title: 'Since codes were last cleared',
                icon: Icons.history_rounded,
                child: _SinceCleared(content: c),
              ),
            ],
            ReportSection(
              title: 'Live readings',
              icon: Icons.sensors_rounded,
              count: c.readingCount,
              initiallyExpanded: false,
              child: c.readingCount == 0
                  ? const NoteCard('No live readings were captured.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(4, 0, 4, Space.m),
                          child: InfoNote(text: ReportContent.readingsNote),
                        ),
                        ReadingsCard(groups: c.readingGroups),
                      ],
                    ),
            ),
            if (r.calculated.isNotEmpty)
              ReportSection(
                title: 'Calculated by the app',
                icon: Icons.calculate_outlined,
                count: r.calculated.length,
                child: FactCard(
                  intro: ReportContent.calculatedNote,
                  facts: c.calculatedFacts,
                ),
              ),
            if (r.recordsDetails)
              ReportSection(
                title: 'Trip since connecting',
                icon: Icons.route_rounded,
                child: !c.tripShown
                    ? NoteCard(c.tripMissing!)
                    : FactCard(
                        intro: '${ReportContent.tripNote} ${c.tripStarted}.',
                        facts: c.tripFacts,
                      ),
              ),
            ReportSection(
              title: 'Vehicle and scanner',
              icon: Icons.directions_car_outlined,
              child: FactCard(
                facts: [
                  ...c.vehicleFacts,
                  ReportFact('Scanner', c.scannerLine),
                  if (r.scannedAt != null)
                    ReportFact(
                      'Fault scan',
                      ReportContent.dateTime.format(r.scannedAt!),
                    ),
                ],
              ),
            ),
            ReportSection(
              title: 'Recommended next steps',
              icon: Icons.checklist_rounded,
              child: NextStepsCard(steps: ReportBuilder.nextSteps(r)),
            ),
            const SectionHeader(title: 'Notes', icon: Icons.edit_note_rounded),
            TextField(
              controller: _notes,
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              // Only the first change matters: the report is then unsaved.
              onChanged: (_) {
                if (_saved) setState(() => _saved = false);
              },
              decoration: const InputDecoration(
                hintText: 'Symptoms, noises, when it happens…',
                contentPadding: EdgeInsets.all(Space.l),
              ),
            ),
            const SizedBox(height: Space.xl),
            if (!r.recordsDetails) ...[
              const InfoNote(text: ReportContent.earlierVersionNote),
              const SizedBox(height: Space.m),
            ],
            Text(
              'Trouble codes and readings come from the vehicle’s on-board '
              'diagnostics. This report is not a substitute for inspection by '
              'a qualified mechanic.',
              style: text.bodySmall,
            ),
            const SizedBox(height: Space.xl),
            _Actions(
              saved: _saved,
              makingPdf: _makingPdf,
              onSave: _save,
              onSharePdf: _sharePdf,
              onShareText: _shareText,
            ),
          ],
        ),
      ),
    );
  }
}

/// The car's counters since its codes were cleared, with the readiness
/// count beside them: facts for a used-car check, no verdict.
class _SinceCleared extends StatelessWidget {
  const _SinceCleared({required this.content});
  final ReportContent content;

  @override
  Widget build(BuildContext context) {
    final r = content.report;
    final facts = content.sinceClearedFacts();
    if (facts.isEmpty) return NoteCard(content.sinceClearedMissing!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FactCard(
          intro: r.sinceCleared == null ? content.sinceClearedMissing : null,
          facts: facts,
        ),
        if (r.sinceCleared != null) ...[
          const SizedBox(height: Space.m),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: InfoNote(text: ReportContent.sinceClearedNote),
          ),
        ],
      ],
    );
  }
}

/// Save and share. Whichever is the next sensible step is the one gold
/// button.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.saved,
    required this.makingPdf,
    required this.onSave,
    required this.onSharePdf,
    required this.onShareText,
  });

  final bool saved;
  final bool makingPdf;
  final VoidCallback onSave;
  final void Function(BuildContext) onSharePdf;
  final void Function(BuildContext) onShareText;

  @override
  Widget build(BuildContext context) {
    final pdfIcon = makingPdf
        ? const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.picture_as_pdf_outlined);
    final pdfLabel = Text(makingPdf ? 'Making the PDF…' : 'Share PDF');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (saved)
          const OutlinedButton(
            onPressed: null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.check_rounded, size: 20),
                SizedBox(width: Space.s),
                Text('Saved'),
              ],
            ),
          )
        else
          FilledButton.icon(
            onPressed: onSave,
            icon: const Icon(Icons.save_alt_rounded),
            label: const Text('Save to garage'),
          ),
        const SizedBox(height: Space.m),
        Builder(
          builder: (bctx) {
            final onPressed = makingPdf ? null : () => onSharePdf(bctx);
            return Semantics(
              liveRegion: makingPdf,
              child: saved
                  ? FilledButton.icon(
                      onPressed: onPressed,
                      icon: pdfIcon,
                      label: pdfLabel,
                    )
                  : OutlinedButton.icon(
                      onPressed: onPressed,
                      icon: pdfIcon,
                      label: pdfLabel,
                    ),
            );
          },
        ),
        const SizedBox(height: Space.s),
        Builder(
          builder: (bctx) => TextButton.icon(
            style: TextButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: () => onShareText(bctx),
            icon: const Icon(Icons.notes_rounded),
            label: const Text('Share as text'),
          ),
        ),
      ],
    );
  }
}

/// Picks the share format from the header's share button.
class _ShareSheet extends StatelessWidget {
  const _ShareSheet({required this.onPdf, required this.onText});
  final VoidCallback onPdf;
  final VoidCallback onText;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.l,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Share this report', style: text.titleLarge),
            ),
            const SizedBox(height: Space.xs),
            Text(
              'You choose where it goes. The app doesn’t upload it anywhere.',
              style: text.bodyMedium?.copyWith(color: BrandColors.muted),
            ),
            const SizedBox(height: Space.l),
            MghCard(
              padding: EdgeInsets.zero,
              tone: CardTone.raised,
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.picture_as_pdf_outlined),
                    title: const Text('PDF'),
                    subtitle: const Text(
                      'A tidy, printable report for a mechanic or a buyer',
                    ),
                    onTap: onPdf,
                  ),
                  const Divider(height: 1, indent: Space.l, endIndent: Space.l),
                  ListTile(
                    leading: const Icon(Icons.notes_rounded),
                    title: const Text('Text'),
                    subtitle: const Text('For a message or an email'),
                    onTap: onText,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Which vehicle the report is for.
class _VehicleSheet extends StatelessWidget {
  const _VehicleSheet({required this.vehicles, required this.selectedId});
  final List<Vehicle> vehicles;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.l,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Which vehicle is this report for?',
                style: text.titleLarge,
              ),
            ),
            const SizedBox(height: Space.l),
            MghCard(
              padding: EdgeInsets.zero,
              tone: CardTone.raised,
              child: Column(
                children: divided([
                  for (final v in vehicles)
                    ListTile(
                      title: Text(v.displayName),
                      subtitle: v.subtitle.isEmpty ? null : Text(v.subtitle),
                      selected: v.id == selectedId,
                      trailing: v.id == selectedId
                          ? const Icon(
                              Icons.check_rounded,
                              color: BrandColors.yellow,
                            )
                          : null,
                      onTap: () => Navigator.pop(context, v),
                    ),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
