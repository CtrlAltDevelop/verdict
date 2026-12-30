import 'dart:async' show Completer;

import 'result.dart';

/// Shares one in-flight call between everyone asking for the same key, so
/// five widgets wanting the same user cause one request.
///
/// Nothing is cached: once the call settles, the next [run] starts afresh.
///
/// ```dart
/// final _users = SingleFlight<String, User>();
///
/// Future<Result<User>> getUser(String id) =>
///     _users.run(id, () => _repository.getUser(id));
/// ```
class SingleFlight<K, T> {
  final Map<K, Future<Result<T>>> _pending = {};

  /// Returns the call already running for [key], or starts [body].
  ///
  /// If [body] throws, every caller sharing it receives the error. [body] must
  /// not await [run] for its own [key]: that would be waiting on itself.
  Future<Result<T>> run(K key, Future<Result<T>> Function() body) {
    final running = _pending[key];
    if (running != null) return running;
    // Registered before [body] starts, so a `run` made from its synchronous
    // part (say by a listener it notifies) shares this call too.
    final done = Completer<Result<T>>();
    late final Future<Result<T>> call;
    call = done.future.whenComplete(() {
      // A block body: returning the removed future would await itself.
      if (identical(_pending[key], call)) _pending.remove(key);
    });
    _pending[key] = call;
    done.complete(Future.sync(body));
    return call;
  }

  /// Whether a call for [key] is in flight.
  bool isRunning(K key) => _pending.containsKey(key);

  /// Makes the next [run] for [key] start a new call, say after a write.
  ///
  /// The call already running is not cancelled.
  void forget(K key) {
    _pending.remove(key);
  }
}
