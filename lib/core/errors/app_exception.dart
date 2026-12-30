/// Typed failures surfaced to the UI. Each carries a short, plain-English
/// [userMessage] and a [detail] string for the developer screen.
sealed class AppException implements Exception {
  const AppException(this.userMessage, {this.detail});

  final String userMessage;
  final String? detail;

  @override
  String toString() =>
      '$runtimeType: $userMessage${detail == null ? '' : ' ($detail)'}';
}

enum TransportFailure {
  bluetoothUnavailable,
  bluetoothOff,
  permissionDenied,
  deviceNotFound,
  connectFailed,
  timeout,
  disconnected,
  unsupportedProfile,
  writeFailed,
  notVerified,
}

class TransportException extends AppException {
  const TransportException(this.failure, super.userMessage, {super.detail});
  final TransportFailure failure;
}

enum ObdFailure {
  timeout,
  noData,
  unableToConnect,
  notElmCompatible,
  busError,
  malformedResponse,
  unsupported,
  notReady,
  adapterError,
  commandBlocked,

  /// The vehicle turned a request down.
  rejected,

  /// The vehicle turned a request down for now (code 22): usually the
  /// engine is running or the car is moving.
  conditionsNotCorrect,
}

class ObdException extends AppException {
  const ObdException(this.failure, super.userMessage, {super.detail});
  final ObdFailure failure;
}

class StorageException extends AppException {
  const StorageException(super.userMessage, {super.detail});
}

/// Sign-in, sign-up and other account failures.
class AccountException extends AppException {
  const AccountException(super.userMessage, {super.detail});
}

/// The website catalogue could not be loaded.
class ShopException extends AppException {
  const ShopException(
    super.userMessage, {
    super.detail,
    this.rateLimited = false,
  });
  final bool rateLimited;
}
