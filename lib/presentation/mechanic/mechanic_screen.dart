import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../mechanic/mechanic_guide.dart';
import '../../mechanic/mechanic_guide_controller.dart';
import '../motion/motion.dart';
import 'mechanic_guide_view.dart';

/// Diagnose: the built-in guide, which answers plain-English
/// questions from the scan and the app's own knowledge, on the phone and
/// offline.
class MechanicScreen extends StatefulWidget {
  const MechanicScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const MechanicScreen()));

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

    return Scaffold(
      appBar: AppBar(title: const Text('Diagnose')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: Space.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: Space.s),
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
