/// Allow-list of everything the app is permitted to send to a scanner.
///
/// Enforced in [ElmChannel] for every command, so no screen or future feature
/// can accidentally transmit something outside this list.
///
/// The one request that changes anything in the car is [clearCodesCommand]
/// (mode 04 – clear trouble codes and reset the emission monitors).
/// [isAllowed] refuses it like any other write; only
/// [ElmChannel.sendClearCodes], which can send nothing else, gets it through.
///
/// The following are impossible by construction:
///  * Mode 08 – on-board actuator control
///  * UDS services (0x10, 0x11, 0x27, 0x2E, 0x2F, 0x31, 0x34-0x37, 0x3B …) –
///    session control, ECU reset, security access (immobiliser), coding,
///    routines, flashing
///  * Adapter commands that change persistent adapter settings or the bus
///    (ATPP, ATSH, ATCRA, ATMA, ATWS/ATD …)
///  * Requests for several PIDs at once, and freeze frames other than 0
class CommandPolicy {
  const CommandPolicy._();

  static const Set<String> allowedAt = {
    'ATZ', // reset interpreter (soft reset, identification banner)
    'ATI', // identify
    'ATE0', // echo off
    'ATL0', // linefeeds off
    'ATS0', // spaces off
    'ATH1', // headers on (identify responding ECU)
    'ATSP0', // automatic protocol selection
    'ATDP', // describe protocol
    'ATDPN', // describe protocol by number
    'ATRV', // read voltage at OBD pin 16
  };

  /// Read-only OBD-II services (SAE J1979).
  static const Set<String> allowedModes = {
    '01', // current data
    '02', // freeze frame data (frame 0 only, see [isAllowed])
    '03', // stored DTCs
    '07', // pending DTCs
    '0A', // permanent DTCs
  };

  static const Set<String> allowedMode09Pids = {'00', '02'};

  /// Mode 02 frame numbers that may be requested: only frame 0, the one
  /// OBD-II requires a vehicle to keep with an emission fault.
  static const Set<String> allowedFreezeFrames = {'00'};

  /// Mode 04, exactly: clear trouble codes. Not in the allow-list; see the
  /// class comment.
  static const String clearCodesCommand = '04';

  static final RegExp _hex = RegExp(r'^[0-9A-F]+$');

  static bool isAllowed(String command) {
    final c = command.replaceAll(' ', '').toUpperCase();
    if (c.startsWith('AT')) return allowedAt.contains(c);
    if (!_hex.hasMatch(c) || c.length < 2 || c.length.isOdd) return false;
    final mode = c.substring(0, 2);
    if (mode == '09') {
      return c.length == 4 && allowedMode09Pids.contains(c.substring(2));
    }
    if (!allowedModes.contains(mode)) return false;
    if (mode == '01') return c.length == 4;
    // Exactly one PID from one frame: 02 <pid> <frame>.
    if (mode == '02') {
      return c.length == 6 && allowedFreezeFrames.contains(c.substring(4));
    }
    return c.length == 2;
  }
}
