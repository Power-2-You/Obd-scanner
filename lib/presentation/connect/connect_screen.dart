import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config/app_config.dart';
import '../../core/settings/settings_repository.dart';
import '../../core/telemetry/redactor.dart';
import '../../device/connection_controller.dart';
import '../../device/device_discovery.dart';
import '../../device/discovered_device.dart';
import '../../dtc/fault_scan_controller.dart';
import '../../transport/ble/ble_gateway.dart';
import '../../transport/obd_transport.dart';
import '../widgets/design_system.dart';
import 'connect_parts.dart';

/// Connecting the scanner: what the car's socket looks like, three steps in
/// order, a search with the scanners it finds, each connection step, then
/// straight on to the first scan.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const ConnectScreen(),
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

  Future<bool?> _confirmUnknown(DiscoveredDevice d) =>
      showModalBottomSheet<bool>(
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
                  '“${d.name}” doesn’t look like an OBD2 scanner. The app can '
                  'connect and check what it is, but it will only send it '
                  'anything if it works like a known scanner.',
                  style: Theme.of(ctx).textTheme.bodyMedium
                      ?.copyWith(color: AppColors.muted),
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

  /// Closes back to the home screen, where the scan can be watched, and
  /// starts reading codes.
  void _scanForCodes() {
    final faults = context.read<FaultScanController>();
    Navigator.of(context).popUntil((r) => r.isFirst);
    faults.scan();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    final d = context.watch<DeviceDiscovery>();
    final settings = context.watch<SettingsRepository>();
    _followPhase(c.phase);
    // No Bluetooth radio: only a Wi-Fi scanner can connect.
    final noRadio = d.availability == BleAvailability.unsupported;
    final inProgress =
        c.isBusy ||
        c.phase == ConnectionPhase.failed ||
        c.phase == ConnectionPhase.noVehicle;
    final searching =
        !noRadio && (_searched || d.scanning || d.devices.isNotEmpty);

    final (group, body, actions) = c.isReady
        ? ('ready', _ready(c), _readyActions())
        : inProgress
        ? ('progress', _progress(c, noRadio), _progressActions(c))
        : noRadio
        ? ('no-radio', _noRadio(), _noRadioActions())
        : (
            searching ? 'search' : 'idle',
            searching ? _search(c, d) : _idle(c, d, settings),
            _searchActions(c, d, settings),
          );

    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        titleSpacing: 0,
        title: const Padding(
          padding: EdgeInsets.only(right: Space.l),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('Connect your OBD2 scanner'),
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      // The next step stays pinned, so it is never below the fold.
      bottomNavigationBar: actions.isEmpty
          ? null
          : PinnedActionBar(children: actions),
      body: SafeArea(
        bottom: actions.isEmpty,
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            0,
            Space.screen,
            Space.xl,
          ),
          children: [
            Reveal(
              key: ValueKey(group),
              duration: Motion.base,
              offset: const Offset(0, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: body,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- connected

  List<Widget> _ready(ConnectionController c) => [
    const ConnectHeader(
      title: 'Your scanner is connected',
      subtitle:
          'It’s talking to your car. Use the app while parked, or let a '
          'passenger hold the phone.',
      lit: 1,
    ),
    const SizedBox(height: Space.xl),
    const Divider(height: 1),
    Disclosure(
      key: const ValueKey('details'),
      title: 'Connection details',
      children: [_ConnectionDetails(connection: c)],
    ),
    const Divider(height: 1),
    QuietRow(title: 'Disconnect', onTap: c.disconnect),
  ];

  List<Widget> _readyActions() => [
    FilledButton(onPressed: _scanForCodes, child: const Text('Scan for codes')),
    const SizedBox(height: Space.xs),
    QuietButton(
      label: 'Done',
      onPressed: () => Navigator.of(context).maybePop(),
    ),
  ];

  // ------------------------------------------------------------ connecting

  List<Widget> _progress(ConnectionController c, bool noRadio) {
    final failed = c.phase == ConnectionPhase.failed;
    final noCar = c.phase == ConnectionPhase.noVehicle;
    final tips = !c.isBusy && !noRadio;
    return [
      ConnectHeader(lit: c.progress, busy: c.isBusy),
      ConnectionProgress(
        deviceName: c.details?.deviceName,
        status: noCar ? 'Turn the ignition on' : c.statusLabel,
        steps: c.steps,
        footer: noCar
            ? const InfoNote(
                live: true,
                text:
                    'The scanner works, but your car isn’t answering. Turn the '
                    'ignition on, then try again.',
                icon: Icons.key_outlined,
                color: AppColors.caution,
              )
            : c.error == null
            ? null
            : InfoNote(
                live: true,
                text: c.error!.userMessage,
                icon: Icons.error_outline,
                color: AppColors.danger,
              ),
      ),
      if (failed) ...[
        const SizedBox(height: Space.l),
        Text(
          tips
              ? 'Nothing was changed on your car. Check the tips below, then '
                    'try again.'
              : 'Nothing was changed on your car.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.muted),
        ),
      ],
      if (tips) ...[
        const SizedBox(height: Space.l),
        const Divider(height: 1),
        Disclosure(
          key: const ValueKey('help'),
          title: 'Can’t connect?',
          // Open after a failed connection: the words above point to it.
          initiallyExpanded: failed,
          children: const [ConnectTips()],
        ),
      ],
    ];
  }

  List<Widget> _progressActions(ConnectionController c) {
    if (c.isBusy) {
      return [QuietButton(label: 'Cancel', onPressed: c.disconnect)];
    }
    if (c.phase == ConnectionPhase.noVehicle) {
      return [
        FilledButton(
          onPressed: c.retryVehicleDetection,
          child: const Text('Ignition is on, try again'),
        ),
        const SizedBox(height: Space.xs),
        QuietButton(label: 'Disconnect', onPressed: c.disconnect),
      ];
    }
    // A failed connection offers the next step, not just a way out: try the
    // same scanner again (not the one last remembered), or choose another.
    if (c.lastTarget != null) {
      final discovery = context.read<DeviceDiscovery>();
      return [
        FilledButton(
          onPressed: () async {
            await discovery.stop();
            await c.retryLast();
          },
          child: const Text('Try again'),
        ),
        const SizedBox(height: Space.xs),
        QuietButton(label: 'Choose another scanner', onPressed: c.disconnect),
      ];
    }
    return [
      FilledButton(
        onPressed: () => c.disconnect(),
        child: const Text('Back to search'),
      ),
    ];
  }

  // ------------------------------------------------------------- searching

  /// The scanner that connected last time, if there is one.
  static SavedDevice? _saved(SettingsRepository settings) {
    final saved = settings.savedDevice;
    return saved?.kind == TransportKind.bleElm327 ? saved : null;
  }

  List<Widget> _idle(
    ConnectionController c,
    DeviceDiscovery d,
    SettingsRepository settings,
  ) {
    final saved = _saved(settings);
    final text = Theme.of(context).textTheme;
    return [
      const ConnectHeader(),
      Text(
        'Look for this 16-pin socket under the dash, usually on the driver’s '
        'side.',
        textAlign: TextAlign.center,
        style: text.bodyMedium?.copyWith(color: AppColors.muted),
      ),
      ..._searchError(d),
      const SizedBox(height: Space.l),
      const ConnectSteps(),
      if (kIsWeb) const _BrowserListNote(),
      const SizedBox(height: Space.l),
      ..._quietRows(
        forget: saved == null ? null : (saved.name, c.forgetSavedDevice),
      ),
    ];
  }

  List<Widget> _search(ConnectionController c, DeviceDiscovery d) {
    final found = d.candidates;
    final others = d.others;
    // Two scanners with one name need their IDs to be told apart.
    bool twin(DiscoveredDevice dev) =>
        d.devices.where((o) => o.name == dev.name).length > 1;
    DeviceRow row(DiscoveredDevice dev) => DeviceRow(
      device: dev,
      showId: twin(dev),
      onTap: () => _connectBle(dev),
    );
    final (String title, String? subtitle) = switch (found.length) {
      // The reason, and the way out, are written underneath.
      0 when d.error != null => ('Couldn’t search', null),
      0 when d.scanning => (
        'Searching for scanners',
        'Keep your phone close to the scanner.',
      ),
      0 => (
        'No scanners found',
        'Check the scanner is pushed in and the ignition is on, then search '
            'again.',
      ),
      1 => ('1 scanner found', 'Tap it to connect.'),
      final n => ('$n scanners found', 'Tap yours to connect.'),
    };
    return [
      ConnectHeader(
        title: title,
        subtitle: subtitle,
        busy: d.scanning,
        portWidth: 200,
      ),
      ..._searchError(d),
      const SizedBox(height: Space.l),
      if (found.isNotEmpty)
        RowGroup(
          children: [
            for (final dev in found)
              Reveal(
                key: ValueKey(dev.id),
                duration: Motion.base,
                offset: const Offset(0, 8),
                child: row(dev),
              ),
          ],
        )
      else if (d.scanning)
        const RowGroup(children: [ScanSkeleton()])
      else
        const ConnectSteps(),
      const SizedBox(height: Space.l),
      if (others.isNotEmpty) ...[
        const Divider(height: 1),
        Disclosure(
          key: const ValueKey('others'),
          title: 'Other Bluetooth devices (${others.length})',
          children: [
            RowGroup(children: [for (final dev in others) row(dev)]),
          ],
        ),
      ],
      ..._quietRows(),
    ];
  }

  /// Why the search could not start, and the way to put it right.
  List<Widget> _searchError(DeviceDiscovery d) => [
    if (d.error != null) ...[
      const SizedBox(height: Space.m),
      InfoNote(
        live: true,
        text: d.error!,
        icon: Icons.error_outline,
        color: AppColors.caution,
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
  ];

  List<Widget> _quietRows({(String, Future<void> Function())? forget}) => [
    const Divider(height: 1),
    const Disclosure(
      key: ValueKey('help'),
      title: 'Can’t connect?',
      children: [ConnectTips()],
    ),
    const Divider(height: 1),
    if (!kIsWeb) QuietRow(title: 'Use a Wi-Fi scanner', onTap: _wifi),
    if (forget != null) ...[
      const Divider(height: 1),
      QuietRow(title: 'Forget ${forget.$1}', onTap: forget.$2),
    ],
  ];

  List<Widget> _searchActions(
    ConnectionController c,
    DeviceDiscovery d,
    SettingsRepository settings,
  ) {
    // While searching, choosing a scanner is the main action, so the button
    // steps back.
    if (d.scanning) {
      return [
        OutlinedButton(
          onPressed: () => _toggleSearch(d),
          child: const Text('Stop searching'),
        ),
      ];
    }
    final search = _searched ? 'Search again' : 'Search for scanners';
    final saved = _saved(settings);
    if (saved != null && !_searched) {
      return [
        FilledButton(
          onPressed: () async {
            await d.stop();
            await c.connectSavedBle(saved);
          },
          child: Text(
            'Reconnect to ${saved.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: Space.xs),
        QuietButton(label: search, onPressed: () => _toggleSearch(d)),
      ];
    }
    return [
      if (d.candidates.isEmpty)
        FilledButton(
          onPressed: () => _toggleSearch(d),
          child: Text(search, textAlign: TextAlign.center),
        )
      else
        OutlinedButton(
          onPressed: () => _toggleSearch(d),
          child: Text(search, textAlign: TextAlign.center),
        ),
    ];
  }

  // ---------------------------------------------------------- no Bluetooth

  List<Widget> _noRadio() => [
    const ConnectHeader(
      title: 'Bluetooth isn’t available',
      subtitle: kIsWeb
          ? 'This browser can’t use Bluetooth (Safari and all iPhone browsers '
                'can’t). Open this link in Chrome or Edge on a computer or '
                'Android phone to connect a scanner.'
          : 'This device has no Bluetooth, but a scanner with its own Wi-Fi '
                'can still connect.',
    ),
    if (!kIsWeb) ...[
      const SizedBox(height: Space.l),
      const ConnectSteps(wifiOnly: true),
    ],
  ];

  List<Widget> _noRadioActions() => [
    if (!kIsWeb)
      FilledButton(onPressed: _wifi, child: const Text('Use a Wi-Fi scanner')),
  ];
}

/// The browser shows its own device list, not ours.
class _BrowserListNote extends StatelessWidget {
  const _BrowserListNote();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(top: Space.m),
    child: InfoNote(
      text:
          'Your browser will show its own list of Bluetooth devices. Choose '
          'your scanner from it.',
    ),
  );
}

// -------------------------------------------------------------- connected

/// The technical facts of the link, for anyone who asks for them.
class _ConnectionDetails extends StatelessWidget {
  const _ConnectionDetails({required this.connection});
  final ConnectionController connection;

  @override
  Widget build(BuildContext context) {
    final d = connection.details;
    final s = connection.session;
    if (d == null || s == null) return const SizedBox.shrink();
    final rows = [
      ('Name', d.deviceName),
      ('Version', s.identity?.banner ?? '—'),
      (
        'Type',
        (s.identity?.verifiedByBehaviour ?? false)
            ? 'Works like an ELM327'
            : 'ELM327',
      ),
      ('Link', d.kind == TransportKind.wifiElm327 ? 'Wi-Fi' : 'Bluetooth LE'),
      if (d.profileName != null) ('Profile', d.profileName!),
      ('Car’s protocol', s.protocol.label),
      ('Device ID', Redactor.deviceId(d.deviceId)),
    ];
    return Column(
      children: [
        for (final (label, value) in rows)
          InfoRow(
            label: label,
            value: value,
            padding: const EdgeInsets.symmetric(vertical: Space.s),
          ),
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
                'For scanners that make their own Wi-Fi network. Join that '
                    'network in your phone’s Settings first.',
                // iPhones ask once before the app may reach the scanner.
                if (defaultTargetPlatform == TargetPlatform.iOS)
                  'If iOS asks about finding devices on your local network, '
                      'choose Allow. If you said no before, turn it on in '
                      'Settings › Privacy & Security › Local Network.',
                'Many scanners use 192.168.0.10 and port 35000. Check yours in '
                    'its manual.',
              ].join(' '),
              style: text.bodyMedium?.copyWith(color: AppColors.muted),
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
          'Open the Settings app, then ${AppConfig.displayName} › Bluetooth.',
        ),
      ),
    );
  }
}
