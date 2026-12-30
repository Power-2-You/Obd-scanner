import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../mechanic/mechanic_guide.dart';
import '../../mechanic/mechanic_guide_controller.dart';
import 'mechanic_guide_view.dart';

/// Diagnose: what's wrong, what to check first, whether to drive, the cost
/// and inspection readiness, worked out on the phone from the scan and the
/// app's own knowledge. The first answer is open from the start.
class MechanicScreen extends StatefulWidget {
  const MechanicScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const MechanicScreen()));

  @override
  State<MechanicScreen> createState() => _MechanicScreenState();
}

class _MechanicScreenState extends State<MechanicScreen> {
  final _open = {GuideQuestion.checkFirst};
  final _scroll = ScrollController();

  /// A code asked about from its own page: shown first.
  String? _focusCode;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toggle(GuideQuestion q) {
    setState(() {
      if (!_open.remove(q)) _open.add(q);
    });
  }

  void _focus(String code) {
    _focusCode = MechanicGuide.codeIn(code);
    _open.add(GuideQuestion.checkFirst);
    // The code leads the page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final code = context.watch<MechanicGuideController>().takeCode();
    if (code != null) _focus(code);

    return Scaffold(
      appBar: AppBar(title: const Text('Diagnose')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(
            Space.screen,
            Space.s,
            Space.screen,
            Space.xl,
          ),
          child: MechanicGuideView(
            open: _open,
            onToggle: _toggle,
            focusCode: _focusCode,
          ),
        ),
      ),
    );
  }
}
