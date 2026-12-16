import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/settings/settings_repository.dart';
import '../../core/telemetry/redactor.dart';
import '../../device/connection_controller.dart';
import '../../device/device_discovery.dart';
import '../../device/discovered_device.dart';
import '../../transport/ble/ble_gateway.dart';
import '../../transport/obd_transport.dart';
import '../../transport/simulated/simulated_vehicle.dart';
import '../widgets/design_system.dart';
import 'connect_parts.dart';

/// Pairing the IQ, the way you would pair earbuds: what to do first, a
/// search with the IQ calling out, nearby scanners with their signal and
/// type, then each connection step until it is ready. The demo IQ is always
/// one tap away (and leads when this device has no Bluetooth).
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, this.openDemo = false});

  /// Opens the demo-scenario sheet straight away (the "Try the demo IQ"
  /// shortcut for people without a scanner).
  final bool openDemo;

  static Future<void> open(BuildContext context, {bool openDemo = false}) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => ConnectScreen(openDemo: openDemo),
        ),
      );

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _scroll = ScrollController();
  ConnectionPhase? _lastPhase;
  bool _searched = false;
  DeviceDiscovery? _discovery;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = context.read<ConnectionController>();
      if (!c.isReady && !c.isBusy) {
        context.read<DeviceDiscovery>().refreshAvailability();
        if (widget.openDemo) _pickDemo();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _discovery = context.read<DeviceDiscovery>();
  }

  @override
  void dispose() {
    _discovery?.stop();
    _scroll.dispose();
    super.dispose();
  }

  /// Bring the progress into view when a connection starts, and give a quiet
  /// haptic when it lands or fails.
  void _followPhase(ConnectionPhase phase) {
    if (phase == _lastPhase) return;
    final first = _lastPhase == null;
    _lastPhase = phase;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (phase == ConnectionPhase.connecting && _scroll.hasClients) {
        // A scroll animation cannot have zero length: jump under Reduce
        // Motion.
        if (Motion.reduced(context)) {
          _scroll.jumpTo(0);
        } else {
          _scroll.animateTo(0, duration: Motion.base, curve: Motion.enter);
        }
      } else if (phase == ConnectionPhase.ready && !first) {
        Haptics.success();
      } else if ((phase == ConnectionPhase.failed ||
              phase == ConnectionPhase.noVehicle) &&
          !first) {
        Haptics.warn();
      }
    });
  }

  void _toggleSearch(DeviceDiscovery d) {
    if (d.scanning) {
      d.stop();
      return;
    }
    setState(() => _searched = true);
    d.start();
  }

  Future<void> _connectBle(DiscoveredDevice d) async {
    final discovery = context.read<DeviceDiscovery>();
    final c = context.read<ConnectionController>();
    if (d.compatibility == DeviceCompatibility.unknown) {
      final go = await _confirmUnknown(d);
      if (go != true) return;
    }
    await discovery.stop();
    await c.connectBle(d);
  }

  Future<bool?> _confirmUnknown(
    DiscoveredDevice d,
  ) => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.l,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Check this device?',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: Space.s),
            Text(
              '"${d.name}" does not advertise a known OBD scanner profile. '
              'The app will connect and read its list of Bluetooth services, '
              'but it will only send data if that list matches a documented '
              'OBD⁠-⁠II scanner profile.',
              style: Theme.of(ctx).textTheme.bodyMedium
                  ?.copyWith(color: BrandColors.muted),
            ),
            const SizedBox(height: Space.xl),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Check device'),
            ),
            const SizedBox(height: Space.s),
            QuietButton(
              label: 'Cancel',
              onPressed: () => Navigator.pop(ctx, false),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _pickDemo() async {
    final c = context.read<ConnectionController>();
    final s = await showModalBottomSheet<SimulationScenario>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => const _DemoSheet(),
    );
    if (s != null) await c.connectSimulated(s);
  }

  Future<void> _wifi() async {
    final settings = context.read<SettingsRepository>();
    final c = context.read<ConnectionController>();
    final endpoint = await showModalBottomSheet<(String, int)>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          _WifiSheet(host: settings.wifiHost, port: settings.wifiPort),
    );
    if (endpoint == null) return;
    await settings.setWifiEndpoint(endpoint.$1, endpoint.$2);
    await c.connectWifi(endpoint.$1, endpoint.$2);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    final d = context.watch<DeviceDiscovery>();
    final settings = context.watch<SettingsRepository>();
    _followPhase(c.phase);
    // No Bluetooth radio (browser, simulator): real scanners cannot connect, so
    // the demo IQ becomes the whole experience instead of a footnote.
    final noRadio = d.availability == BleAvailability.unsupported;
    final inProgress =
        c.isBusy ||
        c.phase == ConnectionPhase.failed ||
        c.phase == ConnectionPhase.noVehicle;
    final idle = !c.isReady && !inProgress;

    final (group, body) = c.isReady
        ? ('ready', _ready(c))
        : inProgress
        ? ('progress', _progress(c, noRadio))
        : ('idle', _idle(c, d, settings, noRadio));

    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            MghMark(size: 24),
            SizedBox(width: Space.m),
            Flexible(
              child: Text(
                'Connect your IQ',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      bottomNavigationBar: c.isReady ? _readyBar(c) : null,
      body: MghBackdrop(
        child: SafeArea(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.s,
              Space.screen,
              Space.xxl,
            ),
            children: [
              if (noRadio && idle)
                Reveal(child: _DemoHero(onStart: _pickDemo))
              else
                Reveal(child: _header(c, d.scanning, tips: !noRadio)),
              Reveal(
                key: ValueKey(group),
                duration: Motion.base,
                offset: const Offset(0, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: body,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The IQ and what is happening now, in a few words. [tips] says whether
  /// the "Can't connect?" tips are on the screen to point to.
  Widget _header(ConnectionController c, bool scanning, {required bool tips}) {
    final (title, subtitle) = switch (c) {
      _ when c.isReady => (
        c.isSimulated ? 'Demo scanner connected' : 'Your scanner is connected',
        c.isSimulated
            ? 'Head to the dashboard to see live data.'
            // As under the dials: a real car may be about to drive off.
            : 'Head to the dashboard to see live data – check it only when '
                  'parked, or let a passenger hold the phone.',
      ),
      _ when c.isBusy => (
        c.statusLabel,
        'Keep your phone close to the scanner.',
      ),
      _ when c.phase == ConnectionPhase.noVehicle => (
        'Vehicle not responding',
        'Your scanner is ready. Turn the ignition on, then try again.',
      ),
      _ when c.phase == ConnectionPhase.failed => (
        'Connection failed',
        tips
            ? 'Nothing was changed on your car. Check the tips below, then '
                  'try again.'
            : 'Nothing was changed on your car.',
      ),
      _ when scanning => (
        'Searching nearby…',
        'Keep your phone close to the IQ. Scanners appear below as they '
            'are found.',
      ),
      _ => ('Let\'s find your IQ', null),
    };
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: ConnectHero(
        title: title,
        subtitle: subtitle,
        moving: c.isBusy || scanning,
        connected: c.isReady,
      ),
    );
  }

  List<Widget> _ready(ConnectionController c) => [
    const SizedBox(height: Space.xl),
    if (c.isSimulated) ...[
      const SimulatedBanner(),
      const SizedBox(height: Space.m),
    ],
    _ConnectedSummary(connection: c),
  ];

  /// "Done" stays pinned so it is never below the fold on a small phone.
  Widget _readyBar(ConnectionController c) => PinnedActionBar(
    children: [
      FilledButton(
        onPressed: () => Navigator.of(context).maybePop(),
        child: const Text('Done'),
      ),
      const SizedBox(height: Space.xs),
      QuietButton(label: 'Disconnect', onPressed: c.disconnect),
    ],
  );

  /// Repeats the attempt that failed – the same scanner, not the one last
  /// remembered – or null when it can't be repeated from here.
  VoidCallback? _retry(ConnectionController c) {
    final d = c.details;
    if (d == null) return null;
    final Future<void> Function()? connect;
    switch (d.kind) {
      case TransportKind.bleElm327:
        // Checks Bluetooth and its permission again on the way.
        final device = SavedDevice(
          kind: d.kind,
          id: d.deviceId,
          name: d.deviceName,
        );
        connect = () => c.connectSavedBle(device);
      case TransportKind.wifiElm327:
        final endpoint = d.endpoint ?? '';
        final colon = endpoint.lastIndexOf(':');
        final port = colon > 0
            ? int.tryParse(endpoint.substring(colon + 1))
            : null;
        final host = colon > 0 ? endpoint.substring(0, colon) : '';
        connect = port == null ? null : () => c.connectWifi(host, port);
      case TransportKind.simulated:
        final scenario = c.scenario;
        connect = scenario == null ? null : () => c.connectSimulated(scenario);
      case TransportKind.iq:
        connect = null;
    }
    final again = connect;
    if (again == null) return null;
    final discovery = context.read<DeviceDiscovery>();
    return () async {
      await discovery.stop();
      await again();
    };
  }

  List<Widget> _progress(ConnectionController c, bool noRadio) => [
    const SizedBox(height: Space.xl),
    ConnectionProgress(
      deviceName: c.details?.deviceName,
      status: c.statusLabel,
      steps: c.steps,
      footer: c.error == null
          ? null
          : InfoNote(
              live: true,
              text: c.error!.userMessage,
              icon: c.phase == ConnectionPhase.noVehicle
                  ? Icons.key_outlined
                  : Icons.error_outline,
              color: c.phase == ConnectionPhase.noVehicle
                  ? BrandColors.caution
                  : BrandColors.danger,
            ),
    ),
    const SizedBox(height: Space.l),
    if (c.isBusy)
      QuietButton(label: 'Cancel', onPressed: c.disconnect)
    else if (c.phase == ConnectionPhase.noVehicle) ...[
      FilledButton(
        onPressed: c.retryVehicleDetection,
        child: const Text('Ignition is on – try again'),
      ),
      const SizedBox(height: Space.s),
      QuietButton(label: 'Disconnect', onPressed: c.disconnect),
    ] else ...[
      // A failed connection should offer the next step, not just a way out:
      // try the same scanner again, or choose another.
      if (_retry(c) case final retry?) ...[
        FilledButton(onPressed: retry, child: const Text('Try again')),
        const SizedBox(height: Space.s),
        QuietButton(label: 'Choose another scanner', onPressed: c.disconnect),
      ] else
        FilledButton(
          onPressed: () => c.disconnect(),
          child: const Text('Back to search'),
        ),
    ],
    if (!c.isBusy && !noRadio) ...[
      const SizedBox(height: Space.l),
      Disclosure(
        key: const ValueKey('help'),
        icon: Icons.help_outline_rounded,
        title: 'Can\'t connect?',
        // Open after a failed connection: the words above point to it.
        initiallyExpanded: c.phase == ConnectionPhase.failed,
        children: const [ConnectTips()],
      ),
    ],
  ];

  List<Widget> _idle(
    ConnectionController c,
    DeviceDiscovery d,
    SettingsRepository settings,
    bool noRadio,
  ) {
    final wifi = !kIsWeb;
    if (noRadio) {
      return [
        if (wifi) ...[
          const SectionHeader(title: 'Other ways to connect'),
          RowGroup(
            children: [
              ActionRow(
                leading: const RowIcon(Icons.wifi_rounded),
                title: 'Wi-Fi scanner (advanced)',
                onTap: _wifi,
              ),
            ],
          ),
        ],
      ];
    }

    final saved = settings.savedDevice;
    final hasSaved = saved != null && saved.kind == TransportKind.bleElm327;
    final showNearby = _searched || d.scanning || d.devices.isNotEmpty;
    final candidates = d.candidates;
    final others = d.others;
    final searchedOnce = _searched && !d.scanning;

    return [
      const SizedBox(height: Space.l),
      if (!d.scanning && !showNearby) ...[
        const BeforeYouStart(),
        const SizedBox(height: Space.xl),
      ] else
        const SizedBox(height: Space.s),
      // While searching, choosing a scanner is the main action, so the
      // search button steps back to a quiet "Stop".
      if (d.scanning)
        OutlinedButton.icon(
          onPressed: () => _toggleSearch(d),
          icon: const Icon(Icons.stop_rounded, size: 20),
          label: const Text('Stop searching'),
        )
      else
        FilledButton.icon(
          onPressed: () => _toggleSearch(d),
          icon: const Icon(Icons.bluetooth_searching),
          label: Text(searchedOnce ? 'Search again' : 'Search for scanners'),
        ),
      if (kIsWeb)
        Padding(
          padding: const EdgeInsets.only(top: Space.m),
          child: Text(
            'Your browser will show its own list of Bluetooth devices. '
            'Choose your scanner from it.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      if (d.error != null) ...[
        const SizedBox(height: Space.m),
        InfoNote(
          live: true,
          text: d.error!,
          icon: Icons.error_outline,
          color: BrandColors.caution,
        ),
        // Bluetooth was refused: the only way forward is the Settings app, so
        // take them there instead of just describing where it is.
        if (d.needsSettings && !kIsWeb)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _openAppSettings(context),
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('Open Settings'),
            ),
          ),
      ],
      if (hasSaved) ...[
        const SectionHeader(title: 'Last scanner', icon: Icons.history_rounded),
        RowGroup(
          children: [
            _SavedDeviceRow(
              saved: saved,
              onConnect: () async {
                await d.stop();
                await c.connectSavedBle(saved);
              },
              onForget: c.forgetSavedDevice,
            ),
          ],
        ),
      ],
      if (showNearby) ...[
        SectionHeader(
          title: 'Nearby scanners',
          count: candidates.isEmpty ? null : candidates.length,
          trailing: d.scanning ? const SearchingLabel() : null,
        ),
        if (candidates.isNotEmpty)
          RowGroup(
            children: [
              for (final dev in candidates)
                Reveal(
                  key: ValueKey(dev.id),
                  duration: Motion.base,
                  offset: const Offset(0, 8),
                  child: DeviceRow(device: dev, onTap: () => _connectBle(dev)),
                ),
            ],
          )
        else if (d.scanning)
          const RowGroup(children: [ScanSkeleton()])
        else
          const _NothingFound(),
      ],
      if (others.isNotEmpty) ...[
        const SizedBox(height: Space.m),
        Disclosure(
          key: const ValueKey('others'),
          icon: Icons.bluetooth_rounded,
          title: 'Other Bluetooth devices (${others.length})',
          children: [
            RowGroup(
              children: [
                for (final dev in others)
                  DeviceRow(device: dev, onTap: () => _connectBle(dev)),
              ],
            ),
          ],
        ),
      ],
      const SectionHeader(title: 'Other ways to connect'),
      RowGroup(
        children: [
          ActionRow(
            leading: const RowIcon(Icons.science_outlined),
            title: 'Try the demo IQ',
            subtitle: const Text(
              'Simulated scanner and vehicle – clearly labelled.',
            ),
            onTap: _pickDemo,
          ),
          if (wifi)
            ActionRow(
              leading: const RowIcon(Icons.wifi_rounded),
              title: 'Wi-Fi scanner (advanced)',
              onTap: _wifi,
            ),
        ],
      ),
      const SizedBox(height: Space.l),
      const Disclosure(
        key: ValueKey('help'),
        icon: Icons.help_outline_rounded,
        title: 'Can\'t connect?',
        children: [ConnectTips()],
      ),
    ];
  }
}

/// Shown instead of the scanner list when this device has no Bluetooth radio.
/// The primary button is the first thing under the title.
class _DemoHero extends StatelessWidget {
  const _DemoHero({required this.onStart});
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ConnectHero(title: 'Explore with the demo IQ'),
          const SizedBox(height: Space.xl),
          FilledButton.icon(
            onPressed: onStart,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Try the demo IQ'),
          ),
          const SizedBox(height: Space.l),
          Text(
            kIsWeb
                ? 'This browser can\'t use Bluetooth (Safari and all iPhone '
                      'browsers can\'t). Open this link in Chrome or Edge on a '
                      'computer or Android phone to connect a real scanner, or '
                      'try everything with the demo.'
                : 'Bluetooth isn\'t available on this device, so a real '
                      'scanner can\'t connect here. Try everything with a '
                      'simulated IQ and car.',
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
        ],
      ),
    );
  }
}

/// A finished search that found no scanners: what to check, calmly.
class _NothingFound extends StatelessWidget {
  const _NothingFound();

  @override
  Widget build(BuildContext context) => MghCard(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExcludeSemantics(child: RowIcon(Icons.search_off_rounded)),
        const SizedBox(width: Space.l),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(
              'No scanners found yet. Make sure the IQ is on and its '
              'OBD⁠-⁠II scanner is plugged into the car, then '
              'search again.',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: BrandColors.muted),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The demo scenarios, each a simulated car to explore the app with.
class _DemoSheet extends StatelessWidget {
  const _DemoSheet();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.l,
        ),
        children: [
          Semantics(
            header: true,
            child: Text('Demo scenarios', style: text.titleLarge),
          ),
          const SizedBox(height: Space.s),
          Text(
            'Simulated data for exploring the app. Every screen will be '
            'clearly marked as simulated.',
            style: text.bodyMedium?.copyWith(color: BrandColors.muted),
          ),
          const SizedBox(height: Space.l),
          RowGroup(
            tone: CardTone.raised,
            children: [
              for (final sc in SimulationScenario.values)
                ActionRow(
                  leading: ExcludeSemantics(
                    child: RowWell(
                      child: Icon(
                        scenarioIcon(sc),
                        size: 20,
                        color: BrandColors.lightGrey,
                      ),
                    ),
                  ),
                  title: sc.title,
                  subtitle: Text(sc.description),
                  onTap: () => Navigator.pop(context, sc),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------- connected

class _ConnectedSummary extends StatelessWidget {
  const _ConnectedSummary({required this.connection});
  final ConnectionController connection;

  @override
  Widget build(BuildContext context) {
    final c = connection;
    final d = c.details!;
    final s = c.session!;
    final simulated = d.kind == TransportKind.simulated;
    final text = Theme.of(context).textTheme;
    final rows = [
      ('Scanner', s.identity?.banner ?? '—'),
      ('Link', d.kind.label),
      if (d.profileName != null) ('Profile', d.profileName!),
      ('Vehicle protocol', s.protocol.label),
      ('Device ID', Redactor.deviceId(d.deviceId)),
    ];
    return MghCard(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: RowWell(
                  child: simulated
                      ? const Icon(
                          Icons.science_outlined,
                          size: 20,
                          color: BrandColors.lightGrey,
                        )
                      : const MghMark(size: 22),
                ),
              ),
              const SizedBox(width: Space.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.deviceName,
                      style: text.titleMedium?.copyWith(
                        color: BrandColors.white,
                      ),
                    ),
                    const SizedBox(height: Space.xs),
                    Pill(
                      simulated
                          ? 'Simulated'
                          : (s.identity?.verifiedByBehaviour ?? false)
                          ? 'ELM327-compatible'
                          : 'Verified ELM327',
                      color: simulated
                          ? BrandColors.yellow
                          : BrandColors.success,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.s),
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1),
            InfoRow(label: label, value: value),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- devices

class _SavedDeviceRow extends StatelessWidget {
  const _SavedDeviceRow({
    required this.saved,
    required this.onConnect,
    required this.onForget,
  });
  final SavedDevice saved;
  final VoidCallback onConnect;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ActionRow(
            leading: const RowIcon(Icons.history_rounded),
            title: 'Reconnect to ${saved.name}',
            subtitle: const Text('Last verified scanner'),
            trailing: null,
            padding: const EdgeInsets.fromLTRB(
              Space.l,
              Space.m,
              Space.s,
              Space.m,
            ),
            onTap: onConnect,
          ),
        ),
        IconButton(
          tooltip: 'Forget this scanner',
          onPressed: onForget,
          icon: const Icon(
            Icons.close_rounded,
            color: BrandColors.muted,
            size: 20,
          ),
        ),
        const SizedBox(width: Space.xs),
      ],
    );
  }
}

// ------------------------------------------------------------ Wi-Fi sheet

class _WifiSheet extends StatefulWidget {
  const _WifiSheet({required this.host, required this.port});
  final String host;
  final int port;

  @override
  State<_WifiSheet> createState() => _WifiSheetState();
}

class _WifiSheetState extends State<_WifiSheet> {
  late final _host = TextEditingController(text: widget.host);
  late final _port = TextEditingController(text: '${widget.port}');

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          Space.screen,
          0,
          Space.screen,
          Space.l + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Wi-Fi scanner', style: text.titleLarge),
            ),
            const SizedBox(height: Space.s),
            Text(
              [
                'Only if your scanner creates its own Wi-Fi network. Join that '
                    'network in iOS Settings first.',
                // iPhones ask once before the app may reach the scanner.
                if (defaultTargetPlatform == TargetPlatform.iOS)
                  'If iOS asks about finding devices on your local network, '
                      'choose Allow. If you said no before, turn it on in '
                      'Settings › Privacy & Security › Local Network.',
                '192.168.0.10 : 35000 is a common ELM327 default – it has not '
                    'been verified for the IQ.',
              ].join(' '),
              style: text.bodyMedium?.copyWith(color: BrandColors.muted),
            ),
            const SizedBox(height: Space.l),
            TextField(
              controller: _host,
              decoration: const InputDecoration(labelText: 'IP address'),
            ),
            const SizedBox(height: Space.m),
            TextField(
              controller: _port,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Port'),
            ),
            const SizedBox(height: Space.xl),
            FilledButton(
              onPressed: () => Navigator.pop(context, (
                _host.text.trim(),
                int.tryParse(_port.text.trim()) ?? 35000,
              )),
              child: const Text('Connect'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens this app's page in iOS Settings. If iOS refuses, say where to go.
Future<void> _openAppSettings(BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse('app-settings:'));
  } catch (_) {}
  if (!opened) {
    messenger?.showSnackBar(
      const SnackBar(
        content: Text(
          'Open the Settings app, then Garage Hero IQ › Bluetooth.',
        ),
      ),
    );
  }
}
