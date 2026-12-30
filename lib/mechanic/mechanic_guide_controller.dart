import 'package:flutter/foundation.dart';

/// Carries a fault code from another screen (a fault's detail page) to the
/// Diagnose screen, which starts with that code.
class MechanicGuideController extends ChangeNotifier {
  String? _code;

  /// The code waiting to be shown on the Diagnose screen, if any.
  String? get pendingCode => _code;

  /// Asks the Diagnose screen to explain [code] next time it builds.
  void askAbout(String code) {
    _code = code;
    notifyListeners();
  }

  /// Returns and clears the pending code.
  String? takeCode() {
    final c = _code;
    _code = null;
    return c;
  }
}
