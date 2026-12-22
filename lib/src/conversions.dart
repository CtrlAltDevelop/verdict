import 'dart:async' show StreamTransformer;

import 'failure_mapper.dart';
import 'result.dart';

/// Turns a throwing future into a [Result].
extension FutureToResult<T> on Future<T> {
  /// Awaits this future as `guard` does: an [Ok] of its value, or an [Err]
  /// from [mapper] when it completes with an error.
  ///
  /// ```dart
  /// final user = await api.fetchUser(id).toResult(mapper);
  /// ```
  Future<Result<T>> toResult([
    FailureMapper mapper = const DefaultFailureMapper(),
  ]) =>
      guard(() => this, mapper);
}

/// Turns a throwing stream into a stream of [Result]s.
extension StreamToResults<T> on Stream<T> {
  /// Emits each value as an [Ok] and each error as an [Err] from [mapper].
  ///
  /// An error does not end the stream: later events still arrive, and a
  /// broadcast stream stays broadcast.
  Stream<Result<T>> toResults([
    FailureMapper mapper = const DefaultFailureMapper(),
  ]) =>
      transform(
        StreamTransformer<T, Result<T>>.fromHandlers(
          handleData: (value, sink) => sink.add(Ok<T>(value)),
          handleError: (error, stackTrace, sink) =>
              sink.add(Err<T>(mapper.map(error, stackTrace))),
        ),
      );
}
