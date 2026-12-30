import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app/app_services.dart';
import '../../core/settings/settings_repository.dart';
import '../widgets/design_system.dart';
import 'onboarding_pages.dart';

/// First run: what the app does, then Bluetooth and what stays on the phone –
/// then straight on to connecting the scanner (or looking around first).
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;
  static const _lastPage = 1;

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

  @override
  Widget build(BuildContext context) {
    final last = _page == _lastPage;
    return PopScope(
      // Android's back button returns to the first page.
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _go(0, Motion.base);
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (i) => setState(() => _page = i),
                  children: const [IntroPage(), SetupPage()],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.screen,
                  Space.l,
                  Space.screen,
                  Space.s,
                ),
                child: Column(
                  children: [
                    _Dots(count: _lastPage + 1, index: _page),
                    const SizedBox(height: Space.l),
                    FilledButton(
                      onPressed: last ? () => _finish() : _next,
                      child: Text(last ? 'Connect scanner' : 'Continue'),
                    ),
                    const SizedBox(height: Space.xs),
                    // Its space is kept on the first page too, so the main
                    // button never moves under a finger.
                    Visibility.maintain(
                      visible: last,
                      child: TextButton(
                        onPressed: () => _finish(openConnect: false),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.muted,
                          minimumSize: const Size.fromHeight(48),
                        ),
                        child: const Text('Look around first'),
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
                  color: i == index ? AppColors.accent : AppColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
