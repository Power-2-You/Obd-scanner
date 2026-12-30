import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/settings/settings_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../customer/customer_repository.dart';
import '../../device/connection_controller.dart';
import '../motion/motion.dart';
import '../widgets/brand.dart';
import '../widgets/haptics.dart';
import 'customer_widgets.dart';
import 'register_product_screen.dart';

/// Wraps the signed-in app shell. Listens for moments worth a one-time,
/// well-timed prompt and shows them as a bottom sheet. Must always return
/// [child].
///
/// There is one moment: the first time a real scanner connects, the app offers
/// to register it (to save its details on this phone, when they would not
/// reach My Garage Hero). It is never shown during
/// onboarding, never to someone who has already registered something, never
/// twice, and not within three days of another prompt.
class CustomerMoments extends StatefulWidget {
  const CustomerMoments({super.key, required this.child});
  final Widget child;

  static const momentId = 'register_after_first_real_connect';

  @override
  State<CustomerMoments> createState() => _CustomerMomentsState();
}

class _CustomerMomentsState extends State<CustomerMoments> {
  ConnectionController? _connection;
  bool _routeIsCurrent = true;

  /// A real scanner has connected and the offer has not been decided yet.
  bool _pending = false;
  bool _showing = false;
  Timer? _beat;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Depends on the route so this runs again when the shell becomes the top
    // screen after the connect screen closes.
    _routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final next = readOptional<ConnectionController>(context);
    if (!identical(next, _connection)) {
      _connection?.removeListener(_onConnection);
      _connection = next;
      next?.addListener(_onConnection);
      _onConnection();
    } else {
      _consider();
    }
  }

  @override
  void dispose() {
    _beat?.cancel();
    _connection?.removeListener(_onConnection);
    super.dispose();
  }

  void _onConnection() {
    final c = _connection;
    if (c == null || !c.isReady) return;
    _pending = true;
    _consider();
  }

  /// Decides whether this is the moment. Waits quietly until it is.
  void _consider() {
    if (!_pending || _showing || !mounted) return;
    // Never on top of another screen (the connect screen is still showing its
    // own success state).
    if (!_routeIsCurrent) return;
    final settings = readOptional<SettingsRepository>(context);
    if (settings != null && !settings.onboardingComplete) return;
    final repo = readOptional<CustomerRepository>(context);
    if (repo == null || !repo.loaded) {
      _pending = false;
      return;
    }
    if (repo.hasSeenMoment(CustomerMoments.momentId) ||
        repo.profile.hasProduct ||
        !repo.promptAllowed()) {
      _pending = false;
      return;
    }
    _beat ??= Timer(
      Motion.reduced(context)
          ? const Duration(milliseconds: 400)
          : const Duration(milliseconds: 1200),
      _show,
    );
  }

  Future<void> _show() async {
    _beat = null;
    if (!mounted || _showing) return;
    final repo = readOptional<CustomerRepository>(context);
    if (repo == null || repo.hasSeenMoment(CustomerMoments.momentId)) {
      _pending = false;
      return;
    }
    // Something else came up during the pause: try again when it is closed.
    if (!_routeIsCurrent) return;
    _pending = false;
    _showing = true;
    // Recorded before it appears, so it can never be shown twice.
    await repo.markMomentSeen(CustomerMoments.momentId);
    if (!mounted) return;
    final register = await showModalBottomSheet<bool>(
      context: context,
      builder: (_) => const _RegisterSheet(),
    );
    _showing = false;
    if (register == true && mounted) {
      await RegisterProductScreen.open(context, source: 'moment');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _RegisterSheet extends StatelessWidget {
  const _RegisterSheet();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // Registering means My Garage Hero hears about it; otherwise the details
    // are only saved on this phone, and the sheet says so.
    final reaches = productsReachUs(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          Space.screen,
          Space.s,
          Space.screen,
          Space.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const MghMark(size: 36),
            const SizedBox(height: Space.l),
            Semantics(
              header: true,
              child: Text('Your IQ is connected', style: text.headlineSmall),
            ),
            const SizedBox(height: Space.s),
            Text(
              reaches
                  ? 'Register it so your purchase details are on file?'
                  : 'Save its serial number and purchase date on this phone? '
                        'Handy for a warranty claim.',
              style: text.bodyLarge?.copyWith(color: BrandColors.muted),
            ),
            const SizedBox(height: Space.xl),
            EqualChoice(
              yesLabel: reaches ? 'Register' : 'Add details',
              noLabel: 'Not now',
              height: 52,
              onYes: () {
                Haptics.tap();
                Navigator.of(context).pop(true);
              },
              onNo: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      ),
    );
  }
}
