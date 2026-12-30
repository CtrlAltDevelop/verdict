import 'failure.dart';
import 'result.dart';

/// Recovery, side effects and null checks in the middle of a chain.
extension ResultChaining<T> on Result<T> {
  /// Like [Result.recover], but only for failures of type [F]; any other
  /// failure passes through.
  ///
  /// ```dart
  /// result.recoverOn<NetworkFailure>((_) => cached);
  /// ```
  Result<T> recoverOn<F extends Failure>(T Function(F failure) transform) =>
      switch (this) {
        Err(failure: final F failure) => Ok<T>(transform(failure)),
        _ => this,
      };

  /// Runs a fallible [action] on the value of an [Ok] and keeps the original
  /// value: the result is this [Ok], or the action's [Err].
  ///
  /// ```dart
  /// saveUser(user).flatTap((u) => audit.record(u));
  /// ```
  Result<T> flatTap(Result<Object?> Function(T value) action) => switch (this) {
        Ok(:final value) => switch (action(value)) {
            Ok() => this,
            Err(:final failure) => Err<T>(failure),
          },
        Err() => this,
      };

  /// The asynchronous counterpart to [flatTap].
  Future<Result<T>> flatTapAsync(
    Future<Result<Object?>> Function(T value) action,
  ) async =>
      switch (this) {
        Ok(:final value) => switch (await action(value)) {
            Ok() => this,
            Err(:final failure) => Err<T>(failure),
          },
        Err() => this,
      };

  /// Awaits [action] when this is an [Ok], then returns this result.
  Future<Result<T>> onOkAsync(Future<void> Function(T value) action) async {
    if (this case Ok(:final value)) await action(value);
    return this;
  }

  /// Awaits [action] when this is an [Err], then returns this result.
  Future<Result<T>> onErrAsync(
    Future<void> Function(Failure failure) action,
  ) async {
    if (this case Err(:final failure)) await action(failure);
    return this;
  }
}

/// [ResultChaining] on results that have not been awaited yet.
extension FutureResultChaining<T> on Future<Result<T>> {
  /// Awaits this result, then applies [ResultChaining.recoverOn].
  Future<Result<T>> recoverOn<F extends Failure>(
    T Function(F failure) transform,
  ) =>
      then((result) => result.recoverOn<F>(transform));

  /// Awaits this result, then applies [ResultChaining.flatTap].
  Future<Result<T>> flatTap(Result<Object?> Function(T value) action) =>
      then((result) => result.flatTap(action));

  /// Awaits this result, then applies [ResultChaining.flatTapAsync].
  Future<Result<T>> flatTapAsync(
    Future<Result<Object?>> Function(T value) action,
  ) =>
      then((result) => result.flatTapAsync(action));

  /// Awaits this result, then applies [ResultChaining.onOkAsync].
  Future<Result<T>> onOkAsync(Future<void> Function(T value) action) =>
      then((result) => result.onOkAsync(action));

  /// Awaits this result, then applies [ResultChaining.onErrAsync].
  Future<Result<T>> onErrAsync(
    Future<void> Function(Failure failure) action,
  ) =>
      then((result) => result.onErrAsync(action));
}

/// Turns a successful `null` into a failure.
extension NullableResult<T extends Object> on Result<T?> {
  /// A non-nullable result: an [Ok] holding `null` becomes an [Err] from
  /// [onNull].
  ///
  /// ```dart
  /// final Result<User> user = findUser(id).requireNotNull(() => notFound);
  /// ```
  Result<T> requireNotNull(Failure Function() onNull) => switch (this) {
        Ok(:final value) => Result.fromNullable<T>(value, onNull),
        Err(:final failure) => Err<T>(failure),
      };
}

/// [NullableResult] on results that have not been awaited yet.
extension FutureNullableResult<T extends Object> on Future<Result<T?>> {
  /// Awaits this result, then applies [NullableResult.requireNotNull].
  Future<Result<T>> requireNotNull(Failure Function() onNull) =>
      then((result) => result.requireNotNull(onNull));
}
