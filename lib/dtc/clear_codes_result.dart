import 'dtc.dart';

/// How a request to clear the car's codes ended. [message] says it in plain
/// English and is safe to show as is.
sealed class ClearCodesResult {
  const ClearCodesResult(this.message);
  final String message;
}

/// The car cleared its codes and a new scan found none.
final class CodesCleared extends ClearCodesResult {
  const CodesCleared() : super('Codes cleared. A new scan found none.');
}

/// The car cleared its codes, but the new scan still lists [codes]: faults
/// that came straight back, and permanent codes, which only the car's own
/// self-tests can remove.
final class ClearedWithRemaining extends ClearCodesResult {
  ClearedWithRemaining(this.codes) : super(_text(codes));
  final List<DiagnosticTroubleCode> codes;

  /// Only permanent codes are left: no fault has come back.
  bool get onlyPermanent => codes.every((c) => c.status == DtcStatus.permanent);

  static String _text(List<DiagnosticTroubleCode> codes) {
    final one = codes.length == 1;
    final n = one ? '1 code' : '${codes.length} codes';
    if (codes.every((c) => c.status == DtcStatus.permanent)) {
      return 'Codes cleared. $n will stay until your car’s own self-tests '
          'confirm the fix.';
    }
    return 'Your car cleared its codes, but $n ${one ? 'is' : 'are'} still '
        'there. The fault still needs fixing.';
  }
}

/// Nothing was sent: the engine is running.
final class ClearEngineRunning extends ClearCodesResult {
  const ClearEngineRunning()
    : super(
        'Turn the engine off but leave the ignition on, then clear the '
        'codes.',
      );
}

/// The car said no. Its codes are unchanged.
final class ClearRefused extends ClearCodesResult {
  const ClearRefused(super.message);
}

/// Unknown: the codes may or may not be gone, or could not all be read
/// back. The user should scan again.
final class ClearNotConfirmed extends ClearCodesResult {
  const ClearNotConfirmed({this.accepted = false})
    : super(
        accepted
            ? 'Your car accepted the request, but its codes couldn’t all be '
                  'read back. Scan again to check.'
            : 'Your car didn’t confirm that its codes were cleared. Scan '
                  'again to check.',
      );

  /// The car said it cleared the codes; only the check afterwards failed.
  final bool accepted;
}

/// The scanner isn't connected, or the link dropped part-way.
final class ClearDisconnected extends ClearCodesResult {
  const ClearDisconnected({this.requestSent = false})
    : super(
        requestSent
            ? 'The scanner disconnected before the result came back. '
                  'Reconnect and scan again to check.'
            : 'The scanner isn’t connected, so nothing was cleared.',
      );

  /// The request may have reached the car, so its codes may be gone.
  final bool requestSent;
}

/// Something else went wrong and nothing was cleared.
final class ClearFailed extends ClearCodesResult {
  const ClearFailed(super.message);
}
