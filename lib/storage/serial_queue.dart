import 'dart:async';

/// Runs async jobs one at a time, in the order they were queued. A job that
/// throws reports its error to its own caller and does not block the next.
class SerialQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() job) {
    final result = _tail.then((_) => job());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
