import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../device/connection_controller.dart';
import '../../obd/live_data_controller.dart';
import '../../obd/metric_catalog.dart' show MetricCategory;
import '../../obd/obd_protocol.dart';
import '../../obd/pids.dart';
import '../../vehicle/vehicle_repository.dart';
import '../account/account_screen.dart';
import '../widgets/connection_pill.dart';
import '../widgets/design_system.dart';
import 'checks_section.dart';
import 'cockpit_card.dart';
import 'dashboard_cards.dart';
import 'not_connected_view.dart';
import 'pinned_section.dart';
import 'reading_feed.dart';
import 'reading_sections.dart';

/// The Live data tab: dials, the readings the person pinned, then every
/// reading the vehicle reports, grouped by system and filterable. Before
/// connecting it asks for the scanner.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DateTime? _autoStartedFor;

  /// Live data starts by itself once per connection.
  void _maybeAutoStart(ConnectionController c, LiveDataController live) {
    if (c.isReady &&
        !live.polling &&
        c.connectedAt != _autoStartedFor &&
        live.error == null) {
      _autoStartedFor = c.connectedAt;
      WidgetsBinding.instance.addPostFrameCallback((_) => live.start());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ConnectionController>();
    // Only what the auto-start decision needs; readings rebuild themselves.
    context.select<LiveDataController, (bool, String?)>(
      (l) => (l.polling, l.error),
    );
    final live = context.read<LiveDataController>();
    _maybeAutoStart(c, live);

    return SafeArea(
      bottom: false,
      child: c.isReady
          ? const _ConnectedDashboard()
          : _NotConnectedDashboard(connection: c),
    );
  }
}

const _header = Padding(
  padding: TabHeader.margin,
  child: TabHeader(
    title: 'Live data',
    actions: [ConnectionPill(), AccountButton()],
  ),
);

class _NotConnectedDashboard extends StatelessWidget {
  const _NotConnectedDashboard({required this.connection});

  final ConnectionController connection;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: Space.xxl),
    children: [
      _header,
      Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          Space.l,
          Space.screen,
          0,
        ),
        child: NotConnectedView(connection: connection),
      ),
    ],
  );
}

class _ConnectedDashboard extends StatefulWidget {
  const _ConnectedDashboard();

  @override
  State<_ConnectedDashboard> createState() => _ConnectedDashboardState();
}

class _ConnectedDashboardState extends State<_ConnectedDashboard> {
  final _scroll = ScrollController();
  final _sectionsTop = GlobalKey();
  MetricCategory? _filter;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Shows one category (or all). When the readings are scrolled up under
  /// the chips, the page moves back to the top of the readings so the new
  /// selection starts in view.
  void _setFilter(MetricCategory? category) {
    final marker = _sectionsTop.currentContext?.findRenderObject();
    double? top;
    if (marker is RenderBox && marker.attached) {
      top = RenderAbstractViewport.of(marker)
          .getOffsetToReveal(marker, 0)
          .offset;
    }
    setState(() => _filter = category);
    if (top == null || !_scroll.hasClients || _scroll.offset <= top) return;
    final target = top;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      _scroll.jumpTo(target.clamp(p.minScrollExtent, p.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    const side = EdgeInsets.symmetric(horizontal: Space.screen);
    return FreshnessTicker(
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          const SliverToBoxAdapter(child: _header),
          SliverPadding(
            padding: side,
            sliver: const SliverToBoxAdapter(child: _VehicleLine()),
          ),
          SliverPadding(
            padding: side.copyWith(top: Space.m),
            sliver: SliverList.list(
              children: [
                // Once, the first time live data is on screen.
                const LiveDataSafetyNotice(),
                const CockpitCard(),
                const _LiveError(),
                const PinnedSection(),
                const SizedBox(height: Space.l),
              ],
            ),
          ),
          SliverToBoxAdapter(child: SizedBox(key: _sectionsTop)),
          ReadingSections(filter: _filter, onFilter: _setFilter),
          SliverPadding(
            padding: side.copyWith(bottom: Space.xxl),
            sliver: SliverList.list(
              children: const [
                SectionHeader(title: 'Checks'),
                ChecksSection(),
                DashboardFootnote(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown when live data paused itself (the scanner stopped answering, the
/// link dropped). Announced to VoiceOver.
class _LiveError extends StatelessWidget {
  const _LiveError();

  @override
  Widget build(BuildContext context) {
    return FeedSelector<String?>(
      select: (r) => r.live.error,
      builder: (context, error) => error == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(top: Space.m),
              child: InfoNote(
                live: true,
                text: error,
                icon: Icons.pause_circle_outline,
                color: AppColors.caution,
              ),
            ),
    );
  }
}

/// Which car the readings are from, quietly under the title: its name, and
/// the facts it reports about itself (odometer, fuel, diagnostic bus).
class _VehicleLine extends StatelessWidget {
  const _VehicleLine();

  @override
  Widget build(BuildContext context) {
    final name = context.select<VehicleRepository, String?>(
      (v) => v.active?.displayName,
    );
    return FeedSelector<(String, String)?>(
      select: (r) {
        final live = r.live;
        final km = live.freshValue(Pids.odometer);
        final odometer = km == null
            ? null
            : '${NumberFormat.decimalPattern('en_AU').format(km.floor())} km';
        final fuel = r.view('fuel_type').text;
        final protocol = live.connection.session?.protocol;
        final bus = protocol == null || protocol == ObdProtocol.unknown
            ? null
            : _shortProtocol(protocol);
        if (odometer == null && fuel == null && bus == null) return null;
        return (
          [?fuel, ?odometer, ?bus].join(', '),
          [
            ?fuel,
            if (odometer != null) 'Odometer $odometer',
            if (bus != null) 'Diagnostic bus $bus',
          ].join(', '),
        );
      },
      builder: (context, facts) {
        final text = Theme.of(context).textTheme;
        if (name == null && facts == null) return const SizedBox.shrink();
        return MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (name != null)
                Text(
                  name,
                  style: text.bodyLarge?.copyWith(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              if (facts != null)
                Text(facts.$1, semanticsLabel: facts.$2, style: text.bodySmall),
            ],
          ),
        );
      },
    );
  }

  static String _shortProtocol(ObdProtocol p) {
    if (p.isCan) return 'CAN';
    return switch (p) {
      ObdProtocol.iso9141 => 'ISO 9141-2',
      ObdProtocol.kwp5Baud || ObdProtocol.kwpFast => 'KWP2000',
      ObdProtocol.j1850Pwm || ObdProtocol.j1850Vpw => 'J1850',
      _ => p.label,
    };
  }
}
