import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_services.dart';
import '../../core/settings/settings_repository.dart';
import '../widgets/design_system.dart';
import 'onboarding_pages.dart';

/// First run: four pages – the promise and the live dashboard, what the app
/// does for you, your data, and Bluetooth – then straight on to connecting
/// (or exploring first).
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;
  static const _lastPage = 3;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _finish({bool openConnect = true}) async {
    final settings = context.read<SettingsRepository>();
    // The home shell opens the connect flow once it has been built.
    settings.openConnectOnHome = openConnect;
    context.read<AppServices>().telemetry.count('onboarding.complete', {
      'connect_now': openConnect,
    });
    Haptics.success();
    await settings.completeOnboarding();
  }

  /// Moves to [page]: a short slide, or straight there under Reduce Motion
  /// (a scroll animation cannot have zero length).
  void _go(int page, Duration duration) {
    if (Motion.reduced(context)) {
      _pages.jumpToPage(page);
    } else {
      _pages.animateToPage(page, duration: duration, curve: Motion.enter);
    }
  }

  void _next() {
    if (_page < _lastPage) _go(_page + 1, Motion.base);
  }

  // It jumps to the last page, not out of onboarding.
  void _skip() => _go(_lastPage, Motion.slow);

  @override
  Widget build(BuildContext context) {
    final last = _page == _lastPage;
    return Scaffold(
      body: MghBackdrop(
        intensity: 1.5,
        child: SafeArea(
          child: Column(
            children: [
              _TopBar(showSkip: !last, onSkip: _skip),
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (i) => setState(() => _page = i),
                  children: [
                    IntroPage(play: _page == 0),
                    FeaturesPage(play: _page == 1),
                    PrivacyPage(play: _page == 2),
                    BluetoothPage(play: _page == 3),
                  ],
                ),
              ),
              Padding(
                // Short phones (iPhone SE) give the page a little more room.
                padding: EdgeInsets.symmetric(
                  vertical: MediaQuery.sizeOf(context).height < 700
                      ? Space.m
                      : Space.l,
                ),
                child: _Dots(count: _lastPage + 1, index: _page),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.xl,
                  0,
                  Space.xl,
                  Space.s,
                ),
                child: Column(
                  children: [
                    FilledButton(
                      onPressed: last ? () => _finish() : _next,
                      child: AnimatedSwitcher(
                        duration: Motion.quick,
                        child: last
                            ? const Row(
                                key: ValueKey('final'),
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.bluetooth_searching, size: 20),
                                  SizedBox(width: Space.s),
                                  Flexible(
                                    child: Text(
                                      'Connect My IQ',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              )
                            : const Text('Continue', key: ValueKey('next')),
                      ),
                    ),
                    // Reserved on every page so the main button never moves.
                    SizedBox(
                      height: 52,
                      child: AnimatedSwitcher(
                        duration: Motion.quick,
                        child: last
                            ? TextButton(
                                key: const ValueKey('explore'),
                                onPressed: () => _finish(openConnect: false),
                                style: TextButton.styleFrom(
                                  foregroundColor: BrandColors.muted,
                                ),
                                child: const Text('Explore the app first'),
                              )
                            : const SizedBox.shrink(key: ValueKey('none')),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.showSkip, required this.onSkip});
  final bool showSkip;
  final VoidCallback onSkip;

  // A fixed-height bar: its label stops growing at 130% so it cannot push the
  // brand off the screen; the page itself follows the system text size.
  @override
  Widget build(BuildContext context) =>
      MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: _bar());

  Widget _bar() {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.only(left: Space.xl, right: Space.m),
        child: Row(
          children: [
            // The page header's signature: mark, lettering and the IQ badge,
            // read once as the brand. It keeps one size on every page and
            // shrinks only if it must.
            Expanded(
              child: Semantics(
                label: 'My Garage Hero IQ',
                excludeSemantics: true,
                child: const Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: BrandWordmark(size: 0.9),
                  ),
                ),
              ),
            ),
            AnimatedSwitcher(
              duration: Motion.quick,
              child: showSkip
                  ? TextButton(
                      key: const ValueKey('skip'),
                      onPressed: onSkip,
                      style: TextButton.styleFrom(
                        foregroundColor: BrandColors.muted,
                        minimumSize: const Size(64, 44),
                      ),
                      // It jumps to the last page, not out of onboarding.
                      child: const Text('Skip intro'),
                    )
                  : const SizedBox.shrink(key: ValueKey('no-skip')),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index});
  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final duration = Motion.reduced(context) ? Duration.zero : Motion.base;
    return Semantics(
      label: 'Step ${index + 1} of $count',
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: duration,
                curve: Motion.enter,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == index ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == index
                      ? BrandColors.yellow
                      : BrandColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
