import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/telemetry/diagnostic_log.dart';
import '../../core/telemetry/redactor.dart';
import '../../device/connection_controller.dart';
import '../../device/device_discovery.dart';
import '../../device/discovered_device.dart';
import '../../device/milestone_runner.dart';
import '../../obd/parsing/elm_reply.dart';
import '../../transport/ble/ble_profiles.dart';
import '../../transport/iq/iq_adapter.dart';
import '../connect/connect_screen.dart';
import '../widgets/design_system.dart';
import '../widgets/connection_pill.dart';
import 'hardware_report.dart';

/// Scanner diagnostics: how the scanner connection stands, and a log the
/// person can choose to share with support (personal details are taken out
/// before anything is logged).
///
/// Builds made for the team – debug, profile, or an internal hardware-capture
/// build made with `--dart-define=DEV_TOOLS=true` – also carry the developer
/// tools: the milestone test, the raw command traffic and the hardware tools.
/// An App Store build never shows them, and nothing in it opens this screen
/// from a hidden gesture.
class DeveloperScreen extends StatelessWidget {
  const DeveloperScreen({super.key, this.developerTools});

  /// Whether this build carries the developer tools. Never true in an App
  /// Store build (a release archived without `DEV_TOOLS=true`).
  static const bool toolsInThisBuild =
      kDebugMode || kProfileMode || bool.fromEnvironment('DEV_TOOLS');

  /// The screen's name, wherever it is offered.
  static const title = 'Scanner diagnostics';

  /// Shows the developer tools as well. Left unset it follows
  /// [toolsInThisBuild].
  final bool? developerTools;

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const DeveloperScreen()));

  @override
  Widget build(BuildContext context) {
    final tools = developerTools ?? toolsInThisBuild;
    final tabs = <(String, Widget)>[
      ('Status', _StatusTab(developerTools: tools)),
      if (tools) ('Milestone', const _MilestoneTab()),
      if (tools) ('Traffic', const _TrafficTab()),
      ('Log', const _LogTab()),
      if (tools) ('Hardware', const _HardwareTab()),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          scrolledUnderElevation: 0,
          title: const Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: const [
            Padding(
              padding: EdgeInsets.only(right: Space.m),
              child: ConnectionPill(),
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: Colors.transparent,
            indicatorColor: BrandColors.yellow,
            labelColor: BrandColors.yellow,
            unselectedLabelColor: BrandColors.muted,
            tabs: [for (final (name, _) in tabs) Tab(text: name)],
          ),
        ),
        body: MghBackdrop(
          child: TabBarView(children: [for (final (_, tab) in tabs) tab]),
        ),
      ),
    );
  }
}

/// Commands, UUIDs and logs in a fixed-width face: Menlo on iPhone (there
/// is no font called "monospace" there), the platform's own elsewhere.
const _mono = 'Menlo';
const _monoFallback = ['Courier', 'monospace'];

const _tabPadding = EdgeInsets.fromLTRB(
  Space.screen,
  Space.s,
  Space.screen,
  Space.xxl,
);

Widget _kv(String k, String? v, {bool mono = false, VoidCallback? onTap}) =>
    _Fact(name: k, value: v, mono: mono, onTap: onTap);

/// One fact: its name in a narrow column and the value beside it. Above
/// 150 % text the value goes under its name instead, so neither breaks
/// mid-word in a column too narrow for it. Long-press copies the value.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.name,
    required this.value,
    this.mono = false,
    this.onTap,
  });
  final String name;
  final String? value;
  final bool mono;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final large = MediaQuery.textScalerOf(context).scale(10) > 15;
    final label = Text(
      name,
      style: const TextStyle(color: BrandColors.muted, fontSize: 13),
    );
    final shown = GestureDetector(
      onLongPress: v == null
          ? null
          : () => Clipboard.setData(ClipboardData(text: v)),
      onTap: onTap,
      child: Text(
        v ?? '—',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          fontFamily: mono ? _mono : null,
          fontFamilyFallback: mono ? _monoFallback : null,
          color: v == null ? BrandColors.muted : BrandColors.white,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [label, const SizedBox(height: 2), shown],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 130, child: label),
                Expanded(child: shown),
              ],
            ),
    );
  }
}

class _StatusTab extends StatefulWidget {
  const _StatusTab({required this.developerTools});

  /// The team's tools are on: there is a Hardware tab to point to, and the
  /// source of each Bluetooth profile (the team's notes) is shown.
  final bool developerTools;

  @override
  State<_StatusTab> createState() => _StatusTabState();
}

class _StatusTabState extends State<_StatusTab> {
  bool _revealId = false;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    context.watch<DiagnosticLog>();
    final d = c.details;
    final s = c.session;
    final ch = c.channel;
    return ListView(
      padding: _tabPadding,
      children: [
        if (c.isSimulated)
          const Padding(
            padding: EdgeInsets.only(bottom: Space.m),
            child: SimulatedBanner(compact: true),
          ),
        const SectionTitle(
          'Connection',
          padding: EdgeInsets.fromLTRB(4, 0, 4, Space.m),
        ),
        MghCard(
          child: Column(
            children: [
              _kv('State', '${c.phase.name} – ${c.statusLabel}'),
              _kv('Transport', d?.kind.label),
              _kv('Device name', d?.deviceName),
              _kv(
                'Device identifier',
                d == null
                    ? null
                    : (_revealId
                          ? d.deviceId
                          : '${Redactor.deviceId(d.deviceId)}  (tap to reveal)'),
                mono: true,
                onTap: () => setState(() => _revealId = !_revealId),
              ),
              _kv('Endpoint', d?.endpoint, mono: true),
              if (c.error != null)
                _kv(
                  'Last error',
                  '${c.error!.userMessage}${c.error!.detail == null ? '' : '\n${c.error!.detail}'}',
                ),
            ],
          ),
        ),
        const SectionTitle('Bluetooth profile'),
        MghCard(
          child: Column(
            children: [
              _kv('Matched profile', d?.profileName),
              if (widget.developerTools)
                _kv('Profile source', d?.profileSource),
              _kv('Service UUID', d?.serviceUuid, mono: true),
              _kv('Notify char.', d?.notifyUuid, mono: true),
              _kv('Write char.', d?.writeUuid, mono: true),
              _kv(
                'GATT services',
                d == null
                    ? null
                    : '${d.gattServices.length} discovered'
                          '${widget.developerTools ? ' (see Hardware tab)' : ''}',
              ),
            ],
          ),
        ),
        const SectionTitle('Scanner & vehicle'),
        MghCard(
          child: Column(
            children: [
              _kv('ATZ banner', s?.identity?.banner),
              _kv(
                'Interpreter',
                s?.identity == null
                    ? null
                    : '${s!.identity!.family} ${s.identity!.version ?? ''}',
              ),
              _kv(
                'Initialised',
                s == null ? null : (s.isInitialised ? 'Yes' : 'No'),
              ),
              _kv(
                'Init warnings',
                s == null || s.warnings.isEmpty ? null : s.warnings.join('\n'),
              ),
              _kv('Protocol', s?.protocol.label),
              _kv(
                'Supported PIDs',
                s == null || s.supported.pids.isEmpty
                    ? null
                    : (s.supported.pids.toList()..sort())
                          .map(
                            (p) => p
                                .toRadixString(16)
                                .padLeft(2, '0')
                                .toUpperCase(),
                          )
                          .join(' '),
                mono: true,
              ),
              _kv(
                'Commands sent',
                ch == null
                    ? null
                    : '${ch.commandsSent} (${ch.timeouts} timeouts)',
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.l),
        const InfoNote(text: 'Long-press any value to copy it.'),
      ],
    );
  }
}

class _MilestoneTab extends StatelessWidget {
  const _MilestoneTab();

  @override
  Widget build(BuildContext context) {
    final m = context.watch<MilestoneRunner>();
    final c = context.watch<ConnectionController>();
    final passedHw =
        m.hardwareVerified &&
        m.steps.every((s) => s.state == ProgressState.done);
    return ListView(
      padding: _tabPadding,
      children: [
        Text(
          'Milestone 1 – real scanner connectivity',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: Space.s),
        const Text(
          'Proves the app can retrieve genuine diagnostic data. It only counts '
          'as passed when run against a real IQ plugged into a running vehicle.',
          style: TextStyle(color: BrandColors.muted, height: 1.45),
        ),
        const SizedBox(height: Space.l),
        if (!c.isReady)
          OutlinedButton.icon(
            onPressed: () => ConnectScreen.open(context),
            icon: const Icon(Icons.bluetooth_searching),
            label: const Text('Connect a scanner first'),
          )
        else
          FilledButton.icon(
            onPressed: m.running ? null : m.run,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(m.running ? 'Running…' : 'Run milestone test'),
          ),
        const SizedBox(height: Space.l),
        MghCard(
          child: Column(
            children: [
              for (final s in m.steps)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _stepIcon(s.state),
                      const SizedBox(width: Space.m),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.number}. ${s.title}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (s.detail.isNotEmpty)
                              Text(
                                s.detail,
                                style: const TextStyle(
                                  color: BrandColors.muted,
                                  fontSize: 12.5,
                                  fontFamily: _mono,
                                  fontFamilyFallback: _monoFallback,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: Space.l),
        MghCard(
          child: Column(
            children: [
              const Text(
                'Decoded engine RPM',
                style: TextStyle(
                  color: BrandColors.muted,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Space.s),
              Text(
                m.rpm == null ? '—' : m.rpm!.toStringAsFixed(0),
                style: const TextStyle(
                  fontSize: 56,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
              if (m.rpm != null && c.isSimulated) ...[
                const SizedBox(height: Space.s),
                const Pill('Simulated', color: BrandColors.yellow),
              ],
            ],
          ),
        ),
        const SizedBox(height: Space.l),
        InfoNote(
          text: m.verdict,
          icon: passedHw ? Icons.verified_outlined : Icons.info_outline,
          color: passedHw ? BrandColors.success : BrandColors.yellow,
        ),
      ],
    );
  }

  Widget _stepIcon(ProgressState s) => switch (s) {
    ProgressState.done => const Icon(
      Icons.check_circle_rounded,
      color: BrandColors.success,
      size: 20,
    ),
    ProgressState.failed => const Icon(
      Icons.cancel_rounded,
      color: BrandColors.danger,
      size: 20,
    ),
    ProgressState.running => const SizedBox.square(
      dimension: 20,
      child: Padding(
        padding: EdgeInsets.all(2),
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    ),
    _ => const Icon(
      Icons.radio_button_unchecked,
      color: BrandColors.faint,
      size: 20,
    ),
  };
}

class _TrafficTab extends StatelessWidget {
  const _TrafficTab();

  @override
  Widget build(BuildContext context) {
    context.watch<DiagnosticLog>();
    final c = context.watch<ConnectionController>();
    final history = (c.channel?.history ?? const []).reversed.toList();
    final tf = DateFormat('HH:mm:ss.SSS');
    if (history.isEmpty) {
      return const EmptyState(
        icon: Icons.swap_vert_rounded,
        title: 'No traffic yet',
        message:
            'Commands sent to the scanner and its raw responses appear here.',
      );
    }
    return ListView.separated(
      padding: _tabPadding,
      itemCount: history.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final e = history[i];
        final ok = e.status == ElmStatus.ok;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '> ${e.command}',
                      style: const TextStyle(
                        fontFamily: _mono,
                        fontFamilyFallback: _monoFallback,
                        fontWeight: FontWeight.w600,
                        color: BrandColors.yellow,
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.m),
                  Flexible(
                    child: Text(
                      '${e.elapsed.inMilliseconds} ms · ${tf.format(e.time)}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        color: BrandColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Text(
                '< ${e.response.isEmpty ? '(nothing)' : e.response}',
                style: const TextStyle(
                  fontFamily: _mono,
                  fontFamilyFallback: _monoFallback,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: Space.xs),
              Text(
                e.error ?? e.status?.name ?? '',
                style: TextStyle(
                  fontSize: 11.5,
                  color: ok ? BrandColors.success : BrandColors.caution,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LogTab extends StatefulWidget {
  const _LogTab();
  @override
  State<_LogTab> createState() => _LogTabState();
}

class _LogTabState extends State<_LogTab> {
  final Set<LogCategory> _filter = {};

  @override
  Widget build(BuildContext context) {
    final log = context.watch<DiagnosticLog>();
    final entries = log.entries
        .where((e) => _filter.isEmpty || _filter.contains(e.category))
        .toList()
        .reversed
        .toList();
    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.s,
              Space.screen,
              Space.xs,
            ),
            children: [
              for (final cat in LogCategory.values)
                Padding(
                  padding: const EdgeInsets.only(right: Space.s),
                  child: FilterChip(
                    label: Text(cat.name),
                    side: BorderSide.none,
                    showCheckmark: false,
                    selectedColor: BrandColors.yellowSoft,
                    labelStyle: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _filter.contains(cat)
                          ? BrandColors.yellow
                          : BrandColors.lightGrey,
                    ),
                    selected: _filter.contains(cat),
                    onSelected: (v) => setState(
                      () => v ? _filter.add(cat) : _filter.remove(cat),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(
            Space.screen,
            Space.xs,
            Space.screen,
            Space.xs,
          ),
          child: InfoNote(
            icon: Icons.lock_outline_rounded,
            text:
                'Personal details are taken out before anything is logged. '
                'The log stays on this phone unless you share it.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            0,
            Space.s,
            Space.xs,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${entries.length} entries',
                  style: const TextStyle(color: BrandColors.muted),
                ),
              ),
              // The two actions stack at large text rather than squeeze
              // the count.
              Flexible(
                flex: 2,
                child: OverflowBar(
                  alignment: MainAxisAlignment.end,
                  overflowAlignment: OverflowBarAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: log.clear,
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('Clear'),
                    ),
                    Builder(
                      builder: (bctx) => TextButton.icon(
                        onPressed: () => _share(
                          bctx,
                          log.exportText(),
                          'My Garage Hero IQ log',
                        ),
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: const Text('Share'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              0,
              Space.screen,
              Space.l,
            ),
            itemCount: entries.length,
            itemBuilder: (_, i) {
              final e = entries[i];
              final color = switch (e.level) {
                LogLevel.error => BrandColors.danger,
                LogLevel.warning => BrandColors.caution,
                LogLevel.debug => BrandColors.muted,
                LogLevel.info => BrandColors.lightGrey,
              };
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  e.format(),
                  style: TextStyle(
                    fontFamily: _mono,
                    fontFamilyFallback: _monoFallback,
                    fontSize: 11.5,
                    color: color,
                    height: 1.3,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

Future<void> _share(BuildContext ctx, String text, String subject) async {
  final box = ctx.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(
    ShareParams(
      text: text,
      subject: subject,
      sharePositionOrigin: box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size,
    ),
  );
}

class _HardwareTab extends StatefulWidget {
  const _HardwareTab();
  @override
  State<_HardwareTab> createState() => _HardwareTabState();
}

class _HardwareTabState extends State<_HardwareTab> {
  bool _inspecting = false;
  String? _message;

  Future<void> _inspect(DiscoveredDevice d) async {
    final c = context.read<ConnectionController>();
    setState(() {
      _inspecting = true;
      _message = null;
    });
    try {
      final services = await c.inspectDevice(d);
      final match = BleProfiles.match(services);
      _message =
          '${d.name}: ${services.length} services. '
          '${match.matched ? 'Matches documented profile ${match.profile!.name}.' : 'No documented OBD profile – nothing was written.'}';
    } catch (e) {
      _message = 'Inspection failed: $e';
    } finally {
      if (mounted) setState(() => _inspecting = false);
    }
  }

  Widget _scanTile(DiscoveredDevice dev, bool busy) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: Space.l),
    title: Text(dev.name),
    subtitle: Text(
      '${Redactor.deviceId(dev.id)} · ${dev.rssi ?? '?'} dBm · ${dev.compatibility.label}'
      '${dev.serviceUuids.isEmpty ? '' : '\nadv: ${dev.serviceUuids.map(shortUuid).join(', ')}'}',
      style: const TextStyle(fontSize: 12, color: BrandColors.muted),
    ),
    trailing: TextButton(
      onPressed: _inspecting || busy ? null : () => _inspect(dev),
      child: const Text('Inspect'),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    final disc = context.watch<DeviceDiscovery>();
    final d = c.details;
    return ListView(
      padding: _tabPadding,
      children: [
        MghCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    IqAdapterSpec.verified
                        ? Icons.verified
                        : Icons.pending_outlined,
                    color: IqAdapterSpec.verified
                        ? BrandColors.success
                        : BrandColors.yellow,
                  ),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Text(
                      IqAdapterSpec.verified
                          ? 'IQ adapter verified'
                          : 'IQ adapter not verified',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.s),
              const Text(
                'The Boost N\' Inflate IQ\'s radio protocol has not been confirmed. '
                'Search with the IQ powered on, inspect it read-only below, then '
                'share the hardware report so the IQ adapter can be completed.',
                style: TextStyle(color: BrandColors.muted, height: 1.45),
              ),
              const SizedBox(height: Space.l),
              Builder(
                builder: (bctx) => FilledButton.icon(
                  onPressed: () => _share(
                    bctx,
                    HardwareReport.build(c, disc),
                    'IQ hardware report',
                  ),
                  icon: const Icon(Icons.ios_share_rounded),
                  label: const Text('Share hardware report'),
                ),
              ),
            ],
          ),
        ),
        SectionTitle(
          'Discovered GATT table${d == null ? '' : ' – ${d.deviceName}'}',
        ),
        if (d == null || d.gattServices.isEmpty)
          const Text(
            'Connect to or inspect a Bluetooth device to see its services.',
            style: TextStyle(color: BrandColors.muted),
          )
        else
          for (final s in d.gattServices)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: MghCard(
                padding: const EdgeInsets.all(Space.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Service ${shortUuid(s.uuid)}',
                      style: const TextStyle(
                        fontFamily: _mono,
                        fontFamilyFallback: _monoFallback,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (BleProfiles.documented.any(
                      (p) => p.serviceUuid == s.uuid,
                    ))
                      const Padding(
                        padding: EdgeInsets.only(top: Space.s),
                        child: Pill(
                          'Documented profile',
                          color: BrandColors.success,
                        ),
                      ),
                    for (final ch in s.characteristics)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, left: 10),
                        child: Text(
                          '↳ ${shortUuid(ch.uuid)}  [${ch.properties.join(', ')}]',
                          style: const TextStyle(
                            fontFamily: _mono,
                            fontFamilyFallback: _monoFallback,
                            fontSize: 12,
                            color: BrandColors.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        const SectionTitle('Read-only inspection'),
        const Text(
          'Connects, lists services and disconnects. Never writes to the device.',
          style: TextStyle(color: BrandColors.muted, fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: Space.m),
        OutlinedButton.icon(
          onPressed: disc.scanning ? disc.stop : disc.start,
          icon: Icon(disc.scanning ? Icons.stop : Icons.radar),
          label: Text(disc.scanning ? 'Stop scan' : 'Scan all nearby devices'),
        ),
        if (_message != null) ...[
          const SizedBox(height: Space.m),
          InfoNote(text: _message!, color: BrandColors.yellow),
        ],
        if (disc.devices.isNotEmpty) ...[
          const SizedBox(height: Space.m),
          MghCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < disc.devices.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      indent: Space.l,
                      endIndent: Space.l,
                    ),
                  _scanTile(disc.devices[i], c.isBusy),
                ],
              ],
            ),
          ),
        ],
        const SectionTitle('Documented profiles'),
        for (final p in BleProfiles.documented)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s),
            child: MghCard(
              padding: const EdgeInsets.all(Space.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    p.notes,
                    style: const TextStyle(
                      color: BrandColors.muted,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    'Source: ${p.source}',
                    style: const TextStyle(
                      color: BrandColors.muted,
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
