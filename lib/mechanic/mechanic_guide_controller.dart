import 'package:flutter/foundation.dart';

/// Carries a fault code from another screen (a fault's detail page) to the
/// Mechanic tab, which opens the built-in guide on that code.
class MechanicGuideController extends ChangeNotifier {
  String? _code;

  /// The code waiting to be shown on the Mechanic tab, if any.
  String? get pendingCode => _code;

  /// Asks the Mechanic tab to explain [code] next time it builds.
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
