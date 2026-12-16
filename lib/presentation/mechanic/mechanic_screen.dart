import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../mechanic/mechanic_guide.dart';
import '../../mechanic/mechanic_guide_controller.dart';
import '../account/account_screen.dart';
import '../motion/motion.dart';
import '../widgets/connection_pill.dart';
import '../widgets/tab_header.dart';
import 'mechanic_guide_view.dart';

/// The Mechanic tab: the built-in guide, which answers plain-English
/// questions from the scan and the app's own knowledge, on the phone and
/// offline.
class MechanicScreen extends StatefulWidget {
  const MechanicScreen({super.key});

  @override
  State<MechanicScreen> createState() => _MechanicScreenState();
}

class _MechanicScreenState extends State<MechanicScreen> {
  final _guideKeys = {for (final q in GuideQuestion.values) q: GlobalKey()};
  final _open = <GuideQuestion>{};

  /// A code asked about from another screen, explained first by the guide.
  String? _focusCode;

  void _toggle(GuideQuestion q) {
    setState(() {
      if (!_open.remove(q)) _open.add(q);
    });
  }

  /// A code passed from another screen (a fault's detail page): open the
  /// guide's answers about codes, with that code first, and bring them into
  /// view.
  void _answerInGuide(String code) {
    _focusCode = MechanicGuide.codeIn(code);
    _open
      ..add(GuideQuestion.codes)
      ..add(GuideQuestion.checkFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _guideKeys[GuideQuestion.codes]!.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.05,
        duration: Motion.of(context, Motion.base),
        curve: Motion.enter,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final code = context.watch<MechanicGuideController>().takeCode();
    if (code != null) _answerInGuide(code);
    // The tab bar may float over the page (Scaffold.extendBody); this is the
    // room it takes, or zero when it does not.
    final barInset = MediaQuery.paddingOf(context).bottom;

    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: Space.xl + barInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: TabHeader.margin,
              child: TabHeader(
                title: 'Mechanic guide',
                subtitle: 'Plain-English answers from your scan.',
                actions: [ConnectionPill(), AccountButton()],
              ),
            ),
            const SizedBox(height: Space.xl),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.screen),
              child: MechanicGuideView(
                open: _open,
                onToggle: _toggle,
                focusCode: _focusCode,
                keyFor: (q) => _guideKeys[q]!,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
