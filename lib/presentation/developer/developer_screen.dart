import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/telemetry/diagnostic_log.dart';
import '../../core/telemetry/redactor.dart';
import '../../device/connection_controller.dart';
import '../widgets/design_system.dart';
import '../widgets/connection_pill.dart';

/// The connection log: how the scanner connection stands, and a log the
/// person can choose to share with support (personal details are taken out
/// before anything is logged).
class DeveloperScreen extends StatelessWidget {
  const DeveloperScreen({super.key});

  /// The screen's name, wherever it is offered.
  static const title = 'Connection log';

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const DeveloperScreen()));

  @override
  Widget build(BuildContext context) {
    final tabs = <(String, Widget)>[
      ('Status', const _StatusTab()),
      ('Log', const _LogTab()),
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
  const _StatusTab();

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
              _kv('Service UUID', d?.serviceUuid, mono: true),
              _kv('Notify char.', d?.notifyUuid, mono: true),
              _kv('Write char.', d?.writeUuid, mono: true),
              _kv(
                'GATT services',
                d == null ? null : '${d.gattServices.length} discovered',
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
