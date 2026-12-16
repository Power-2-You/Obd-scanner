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
import '../developer/developer_screen.dart';
import '../garage/up_next_card.dart';
import '../home/home_shell.dart';
import '../widgets/connection_pill.dart';
import '../widgets/design_system.dart';
import 'cockpit_card.dart';
import 'dashboard_cards.dart';
import 'not_connected_view.dart';
import 'pinned_section.dart';
import 'reading_feed.dart';
import 'reading_sections.dart';
import 'status_row.dart';

/// The Dashboard tab: a calm instrument cluster for the connected car –
/// dials, health, pinned readings and every reading the vehicle reports,
/// grouped and filterable – or, before connecting, an invitation to connect
/// with the last scan and a preview.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, this.developerTools});

  /// Whether a long-press on the logo opens the scanner diagnostics with the
  /// developer tools. Left unset it follows the build
  /// ([DeveloperScreen.toolsInThisBuild]): never in an App Store build, where
  /// the diagnostics are offered openly from Account instead.
  final bool? developerTools;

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
    final vehicle = context.watch<VehicleRepository>().active;
    _maybeAutoStart(c, live);
    final header = _Header(
      developerTools: widget.developerTools ?? DeveloperScreen.toolsInThisBuild,
    );

    return SafeArea(
      bottom: false,
      child: c.isReady
          ? _ConnectedDashboard(
              header: header,
              vehicleName: vehicle?.displayName,
              simulated: c.isSimulated,
            )
          : _NotConnectedDashboard(
              header: header,
              vehicleName: vehicle?.displayName,
              connection: c,
            ),
    );
  }
}

/// Room under the content for the floating tab bar (the shell extends the
/// page under it).
double _bottomPadding(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + Space.xxl;

class _NotConnectedDashboard extends StatelessWidget {
  const _NotConnectedDashboard({
    required this.header,
    required this.vehicleName,
    required this.connection,
  });

  final Widget header;
  final String? vehicleName;
  final ConnectionController connection;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          // Right inset leaves the account button flush with the page margin.
          padding: const EdgeInsets.fromLTRB(Space.screen, Space.s, Space.l, 0),
          sliver: SliverToBoxAdapter(child: header),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.m,
            Space.screen,
            0,
          ),
          sliver: SliverToBoxAdapter(child: _VehicleTitle(name: vehicleName)),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            Space.screen,
            Space.l,
            Space.screen,
            _bottomPadding(context),
          ),
          sliver: SliverToBoxAdapter(
            child: NotConnectedView(connection: connection),
          ),
        ),
      ],
    );
  }
}

class _ConnectedDashboard extends StatefulWidget {
  const _ConnectedDashboard({
    required this.header,
    required this.vehicleName,
    required this.simulated,
  });

  final Widget header;
  final String? vehicleName;
  final bool simulated;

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
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.s,
              Space.l,
              0,
            ),
            sliver: SliverToBoxAdapter(child: widget.header),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Space.screen,
              Space.m,
              Space.screen,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: _VehicleTitle(
                name: widget.vehicleName,
                facts: const _VehicleFacts(),
              ),
            ),
          ),
          SliverPadding(
            padding: side.copyWith(top: Space.l),
            sliver: SliverList.list(
              children: [
                if (widget.simulated)
                  const Padding(
                    padding: EdgeInsets.only(bottom: Space.m),
                    child: SimulatedBanner(),
                  ),
                // Once, the first time live data is on screen.
                const LiveDataSafetyNotice(),
                const Reveal(child: CockpitCard()),
                const _LiveError(),
                const SizedBox(height: Space.m),
                const Reveal(index: 1, child: StatusRow()),
                const Reveal(index: 2, child: PinnedSection()),
                const SizedBox(height: Space.l),
              ],
            ),
          ),
          SliverToBoxAdapter(child: SizedBox(key: _sectionsTop)),
          ReadingSections(filter: _filter, onFilter: _setFilter),
          SliverPadding(
            padding: side.copyWith(bottom: _bottomPadding(context)),
            sliver: SliverList.list(
              children: const [
                SectionHeader(title: 'Checks', icon: Icons.fact_check_outlined),
                ReadinessCard(),
                SizedBox(height: Space.m),
                BatteryTestCard(),
                // Renders nothing when there is nothing coming up.
                Padding(
                  padding: EdgeInsets.only(top: Space.m),
                  child: UpNextCard(),
                ),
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
                color: BrandColors.caution,
              ),
            ),
    );
  }
}

String _greeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Good morning';
  if (h < 18) return 'Good afternoon';
  return 'Good evening';
}

/// Logo on the left; connection and account on the right. In a build with
/// the developer tools (never an App Store build) a long-press on the logo
/// opens the scanner diagnostics; otherwise the logo is just the logo.
class _Header extends StatelessWidget {
  const _Header({required this.developerTools});
  final bool developerTools;

  // A fixed-height row of chrome: its labels stop growing at 130% so the
  // wordmark, status pill and account button always fit side by side.
  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: _row(context),
  );

  Widget _row(BuildContext context) {
    const wordmark = SizedBox(
      height: 44,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: BrandWordmark(size: 0.85),
      ),
    );
    return Row(
      children: [
        Expanded(
          child: developerTools
              ? Semantics(
                  label: 'My Garage Hero IQ',
                  excludeSemantics: true,
                  onLongPress: () => DeveloperScreen.open(context),
                  onLongPressHint: 'Open scanner diagnostics',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPress: () {
                      Haptics.select();
                      DeveloperScreen.open(context);
                    },
                    child: wordmark,
                  ),
                )
              : Semantics(
                  label: 'My Garage Hero IQ',
                  excludeSemantics: true,
                  child: wordmark,
                ),
        ),
        const SizedBox(width: Space.s),
        const ConnectionPill(),
        const AccountButton(),
      ],
    );
  }
}

/// Quiet greeting over the vehicle name (which opens the Garage tab), and
/// under it, when connected, the facts the car reports about itself.
class _VehicleTitle extends StatelessWidget {
  const _VehicleTitle({required this.name, this.facts});
  final String? name;
  final Widget? facts;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          hint: 'Opens your garage',
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            onTap: () => HomeTabs.of(context)?.select(HomeTabs.garage),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _greeting(),
                    style: text.bodyMedium?.copyWith(color: BrandColors.muted),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name ?? 'Add your vehicle',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.headlineMedium,
                        ),
                      ),
                      const SizedBox(width: Space.xs),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 24,
                        color: BrandColors.faint,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        ?facts,
      ],
    );
  }
}

/// One quiet line of facts the car reports: odometer, fuel, OBD bus.
class _VehicleFacts extends StatelessWidget {
  const _VehicleFacts();

  @override
  Widget build(BuildContext context) {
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
        final shown = [?odometer, ?fuel, ?bus];
        if (shown.isEmpty) return null;
        return (
          shown.join(' · '),
          [
            if (odometer != null) 'Odometer $odometer',
            ?fuel,
            if (bus != null) 'Diagnostic bus $bus',
          ].join(', '),
        );
      },
      builder: (context, facts) => facts == null
          ? const SizedBox.shrink()
          : Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Semantics(
                label: facts.$2,
                excludeSemantics: true,
                child: Text(
                  facts.$1,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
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
