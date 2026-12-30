import 'dart:async' show Completer, TimeoutException;

import 'failure.dart';
import 'failure_mapper.dart' as mapping;

/// The outcome of an operation that can fail: either an [Ok] carrying a
/// value, or an [Err] carrying a [Failure].
///
/// Returning a [Result] keeps failures in the type signature instead of in
/// the control flow, so a caller cannot forget that an operation can fail.
/// The type is sealed, so a `switch` over it is exhaustive:
///
/// ```dart
/// final result = await repository.getUser();
/// switch (result) {
///   case Ok(:final value):
///     print(value.name);
///   case Err(:final failure):
///     log(failure.message);
/// }
/// ```
sealed class Result<T> {
  /// Creates a result. Use [Ok] or [Err].
  const Result();

  /// A successful result carrying [value]. An alias for [Ok].
  const factory Result.ok(T value) = Ok<T>;

  /// A failed result carrying [failure]. An alias for [Err].
  const factory Result.err(Failure failure) = Err<T>;

  /// Collects [results] into a single result holding every value, in order.
  ///
  /// Short-circuits on the first [Err] and returns it, so the values are
  /// either all present or none are:
  ///
  /// ```dart
  /// Result.collect([Ok(1), Ok(2)]);        // Ok([1, 2])
  /// Result.collect([Ok(1), Err(failure)]); // Err(failure)
  /// ```
  static Result<List<T>> collect<T>(Iterable<Result<T>> results) {
    final values = <T>[];
    for (final result in results) {
      switch (result) {
        case Ok(:final value):
          values.add(value);
        case Err(:final failure):
          return Err<List<T>>(failure);
      }
    }
    return Ok<List<T>>(values);
  }

  /// Awaits every future in [results] concurrently, then [collect]s them.
  ///
  /// All the futures run at once, so this is the batch counterpart to
  /// chaining with [flatMapAsync] — which runs them one after another:
  ///
  /// ```dart
  /// await Result.collectAsync(ids.map(repository.getUser)); // Result<List<User>>
  /// ```
  ///
  /// Every future is awaited before the first [Err] is returned, so no call
  /// is left running after this returns.
  static Future<Result<List<T>>> collectAsync<T>(
    Iterable<Future<Result<T>>> results,
  ) async =>
      collect(await Future.wait(results));

  /// [collect] for a map: every value under its original key, or the first
  /// [Err] in the map's iteration order.
  ///
  /// ```dart
  /// Result.collectMap({'age': parseAge(a), 'size': parseSize(s)});
  /// ```
  static Result<Map<K, V>> collectMap<K, V>(Map<K, Result<V>> results) {
    final values = <K, V>{};
    for (final entry in results.entries) {
      switch (entry.value) {
        case Ok(:final value):
          values[entry.key] = value;
        case Err(:final failure):
          return Err<Map<K, V>>(failure);
      }
    }
    return Ok<Map<K, V>>(values);
  }

  /// Awaits every future in [results] concurrently, then [collectMap]s them.
  static Future<Result<Map<K, V>>> collectMapAsync<K, V>(
    Map<K, Future<Result<V>>> results,
  ) async {
    final keys = results.keys.toList();
    final settled = await Future.wait([for (final key in keys) results[key]!]);
    return collectMap(Map<K, Result<V>>.fromIterables(keys, settled));
  }

  /// Folds [items] into one value with a step that may fail, stopping at the
  /// first [Err].
  ///
  /// ```dart
  /// Result.foldAll(lines, Cart.empty(), (cart, line) => cart.add(line));
  /// ```
  static Result<S> foldAll<S, T>(
    Iterable<T> items,
    S initial,
    Result<S> Function(S accumulated, T item) combine,
  ) {
    var accumulated = initial;
    for (final item in items) {
      switch (combine(accumulated, item)) {
        case Ok(:final value):
          accumulated = value;
        case Err(:final failure):
          return Err<S>(failure);
      }
    }
    return Ok<S>(accumulated);
  }

  /// Rebuilds a result from the map [ResultSerialization.toMap] produced.
  ///
  /// [decode] reads the `ok` entry; the `error` entry goes through
  /// [Failure.fromJson]. A map with neither yields an [UnknownFailure]. A
  /// throw from [decode] is not caught.
  static Result<T> fromJson<T>(
    Map<String, Object?> json,
    T Function(Object? value) decode,
  ) {
    if (json.containsKey('ok')) return Ok<T>(decode(json['ok']));
    final error = json['error'];
    return Err<T>(
      error is Map
          ? Failure.fromJson(error.cast<String, Object?>())
          : const UnknownFailure(
              title: 'Result.fromJson',
              message: 'Neither an "ok" nor an "error" entry.',
            ),
    );
  }

  /// Collects every [Failure] in [results], instead of stopping at the first
  /// one like [collect] does.
  ///
  /// For validating a form or a batch where the caller wants to show every
  /// problem at once rather than just the first:
  ///
  /// ```dart
  /// Result.collectFailures([Ok(1), Err(a), Ok(2), Err(b)]); // [a, b]
  /// Result.collectFailures([Ok(1), Ok(2)]);                 // []
  /// ```
  static List<Failure> collectFailures<T>(Iterable<Result<T>> results) => [
        for (final result in results)
          if (result case Err(:final failure)) failure,
      ];

  /// Like [collectFailures], but keyed by each failing result's position in
  /// [results] — for reporting which field or row a failure belongs to:
  ///
  /// ```dart
  /// Result.collectFailuresIndexed([Ok(1), Err(a), Ok(2), Err(b)]);
  /// // {1: a, 3: b}
  /// ```
  static Map<int, Failure> collectFailuresIndexed<T>(
    Iterable<Result<T>> results,
  ) =>
      {
        for (final (index, result) in results.indexed)
          if (result case Err(:final failure)) index: failure,
      };

  /// Splits [results] into the successful values and the failures, each in
  /// input order — for keeping what worked while reporting what did not.
  ///
  /// ```dart
  /// final (users, failures) = Result.partition(results);
  /// ```
  static (List<T>, List<Failure>) partition<T>(Iterable<Result<T>> results) {
    final values = <T>[];
    final failures = <Failure>[];
    for (final result in results) {
      switch (result) {
        case Ok(:final value):
          values.add(value);
        case Err(:final failure):
          failures.add(failure);
      }
    }
    return (values, failures);
  }

  /// Applies [transform] to each of [items] and [collect]s the results,
  /// calling it no further after the first [Err].
  ///
  /// ```dart
  /// Result.traverse(['1', '2'], parseInt); // Ok([1, 2])
  /// ```
  static Result<List<R>> traverse<T, R>(
    Iterable<T> items,
    Result<R> Function(T item) transform,
  ) {
    final values = <R>[];
    for (final item in items) {
      switch (transform(item)) {
        case Ok(:final value):
          values.add(value);
        case Err(:final failure):
          return Err<List<R>>(failure);
      }
    }
    return Ok<List<R>>(values);
  }

  /// The asynchronous [traverse], with at most [concurrency] calls of
  /// [transform] in flight. Values come back in input order.
  ///
  /// After an [Err] (or a throw) no further item is started; calls already
  /// running are awaited first. With several failures, the one for the
  /// earliest item is returned.
  ///
  /// ```dart
  /// await Result.traverseAsync(ids, repository.getUser, concurrency: 4);
  /// ```
  static Future<Result<List<R>>> traverseAsync<T, R>(
    Iterable<T> items,
    Future<Result<R>> Function(T item) transform, {
    required int concurrency,
  }) async {
    if (concurrency < 1) {
      throw ArgumentError.value(concurrency, 'concurrency', 'must be >= 1');
    }
    final pending = items.toList();
    final results = List<Result<R>?>.filled(pending.length, null);
    var next = 0;
    var stopped = false;
    Future<void> worker() async {
      while (!stopped && next < pending.length) {
        final index = next++;
        try {
          final result = await transform(pending[index]);
          results[index] = result;
          if (result.isErr) stopped = true;
        } catch (_) {
          stopped = true;
          rethrow;
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < concurrency && i < pending.length; i++) worker(),
    ]);
    // Items never started are null, and only exist after an earlier `Err`.
    return collect(results.nonNulls);
  }

  /// The concurrent [zip] of two futures: both are awaited, and on failure
  /// [a]'s wins.
  ///
  /// ```dart
  /// await Result.zipAsync(repo.getUser(id), repo.getCart(id));
  /// ```
  static Future<Result<(A, B)>> zipAsync<A, B>(
    Future<Result<A>> a,
    Future<Result<B>> b,
  ) async {
    late final Result<A> first;
    late final Result<B> second;
    await Future.wait<void>([
      a.then<void>((result) => first = result),
      b.then<void>((result) => second = result),
    ]);
    return zip(first, second);
  }

  /// Combines two independent results into a record of both values.
  ///
  /// Unlike [flatMap], neither result depends on the other, so both are
  /// always evaluated; on failure, [a]'s failure wins:
  ///
  /// ```dart
  /// Result.zip(getName(), getAge()); // Result<(String, int)>
  /// ```
  static Result<(A, B)> zip<A, B>(Result<A> a, Result<B> b) => switch ((a, b)) {
        (Ok(value: final valueA), Ok(value: final valueB)) =>
          Ok((valueA, valueB)),
        (Err(:final failure), _) => Err<(A, B)>(failure),
        (_, Err(:final failure)) => Err<(A, B)>(failure),
      };

  /// The three-result counterpart to [zip].
  ///
  /// Matched in one go rather than as `zip(zip(a, b), c)`, which built two
  /// throwaway results, a throwaway record and a closure to unpack them.
  static Result<(A, B, C)> zip3<A, B, C>(
    Result<A> a,
    Result<B> b,
    Result<C> c,
  ) =>
      switch ((a, b, c)) {
        (
          Ok(value: final valueA),
          Ok(value: final valueB),
          Ok(value: final valueC),
        ) =>
          Ok((valueA, valueB, valueC)),
        (Err(:final failure), _, _) => Err<(A, B, C)>(failure),
        (_, Err(:final failure), _) => Err<(A, B, C)>(failure),
        (_, _, Err(:final failure)) => Err<(A, B, C)>(failure),
      };

  /// A shared `Ok(unit)`, so a success with no payload allocates nothing.
  static const Result<Unit> unit = Ok<Unit>(Unit());

  /// Combines two results with [combine]; on failure, [a]'s failure wins.
  ///
  /// Like [zip], but without building the intermediate record.
  static Result<R> zipWith<A, B, R>(
    Result<A> a,
    Result<B> b,
    R Function(A a, B b) combine,
  ) =>
      switch ((a, b)) {
        (Ok(value: final valueA), Ok(value: final valueB)) => Ok<R>(
            combine(valueA, valueB),
          ),
        (Err(:final failure), _) => Err<R>(failure),
        (_, Err(:final failure)) => Err<R>(failure),
      };

  /// The four-result counterpart to [zip3]; the first failure wins.
  static Result<(A, B, C, D)> zip4<A, B, C, D>(
    Result<A> a,
    Result<B> b,
    Result<C> c,
    Result<D> d,
  ) =>
      switch ((a, b, c, d)) {
        (
          Ok(value: final valueA),
          Ok(value: final valueB),
          Ok(value: final valueC),
          Ok(value: final valueD),
        ) =>
          Ok((valueA, valueB, valueC, valueD)),
        (Err(:final failure), _, _, _) => Err<(A, B, C, D)>(failure),
        (_, Err(:final failure), _, _) => Err<(A, B, C, D)>(failure),
        (_, _, Err(:final failure), _) => Err<(A, B, C, D)>(failure),
        (_, _, _, Err(:final failure)) => Err<(A, B, C, D)>(failure),
      };

  /// Runs [body] again while it returns an [Err], up to [maxAttempts] times,
  /// and returns the last result.
  ///
  /// Unlike `guardWithRetry`, this retries failures a call *returned*, not
  /// exceptions it threw. [retryIf] sees the [Failure] and decides whether
  /// another attempt is worthwhile; [delayBetweenAttempts] runs between
  /// attempts only.
  static Future<Result<T>> retry<T>(
    Future<Result<T>> Function() body, {
    int maxAttempts = 3,
    Duration Function(int attempt)? delayBetweenAttempts,
    bool Function(Failure failure)? retryIf,
  }) async {
    assert(maxAttempts >= 1, 'maxAttempts must be at least 1');
    for (var attempt = 1;; attempt++) {
      final result = await body();
      if (result case Err(:final failure)) {
        if (attempt >= maxAttempts || !(retryIf?.call(failure) ?? true)) {
          return result;
        }
        if (delayBetweenAttempts != null) {
          await Future<void>.delayed(delayBetweenAttempts(attempt));
        }
      } else {
        return result;
      }
    }
  }

  /// Runs async [body], converting a throw into an [Err]. See `guard`.
  static Future<Result<T>> guard<T>(
    Future<T> Function() body, [
    mapping.FailureMapper mapper = const mapping.DefaultFailureMapper(),
  ]) =>
      mapping.guard(body, mapper);

  /// Runs [body], converting a throw into an [Err]. See `guardSync`.
  static Result<T> guardSync<T>(
    T Function() body, [
    mapping.FailureMapper mapper = const mapping.DefaultFailureMapper(),
  ]) =>
      mapping.guardSync(body, mapper);

  /// [Ok] of [value], or an [Err] from [onNull] when it is null.
  ///
  /// [onNull] runs only for null, so building the failure costs nothing on
  /// the happy path.
  static Result<T> fromNullable<T extends Object>(
    T? value,
    Failure Function() onNull,
  ) =>
      value == null ? Err<T>(onNull()) : Ok<T>(value);

  /// Races [attempts], resolving with the first [Ok] to complete.
  ///
  /// Failures are skipped while another attempt may still succeed; if every
  /// attempt fails, the last failure to arrive is returned, and an empty
  /// list gives an [UnknownFailure]. Slower attempts are not cancelled.
  static Future<Result<T>> firstOk<T>(Iterable<Future<Result<T>>> attempts) {
    final futures = attempts.toList();
    if (futures.isEmpty) {
      return Future.value(
        Err<T>(
          const UnknownFailure(
            title: 'firstOk',
            message: 'No attempts were supplied.',
          ),
        ),
      );
    }
    final done = Completer<Result<T>>();
    var pending = futures.length;
    for (final attempt in futures) {
      attempt.then(
        (result) {
          pending--;
          if (done.isCompleted) return;
          if (result.isOk || pending == 0) done.complete(result);
        },
        onError: (Object error, StackTrace stackTrace) {
          // A loser that throws after the race is decided has nowhere to go.
          if (!done.isCompleted) done.completeError(error, stackTrace);
        },
      );
    }
    return done.future;
  }

  /// Whether this is an [Ok].
  bool get isOk;

  /// Whether this is an [Err].
  bool get isErr;

  /// The value when this is an [Ok], or `null` when it is an [Err].
  ///
  /// Note that a successful `Result<T?>` may itself hold `null`, so a `null`
  /// here does not on its own prove failure — check [isErr] when the
  /// distinction matters.
  T? get valueOrNull => switch (this) {
        Ok(:final value) => value,
        Err() => null,
      };

  /// The failure when this is an [Err], or `null` when it is an [Ok].
  Failure? get failureOrNull => switch (this) {
        Ok() => null,
        Err(:final failure) => failure,
      };

  /// The value when this is an [Ok], otherwise throws a [FailureException].
  ///
  /// Only for the edges where a failure genuinely cannot be handled — a test
  /// assertion, or a `main` that should crash loudly. Everywhere else,
  /// prefer [fold], [getOrElse] or a `switch`: throwing here puts the error
  /// back into the control flow this package exists to keep it out of.
  T get valueOrThrow => switch (this) {
        Ok(:final value) => value,
        Err(:final failure) => throw FailureException(failure),
      };

  /// The value when this is an [Ok], otherwise [fallback].
  T getOrElse(T fallback) => switch (this) {
        Ok(:final value) => value,
        Err() => fallback,
      };

  /// The value when this is an [Ok], otherwise the result of [fallback].
  ///
  /// The lazy counterpart to [getOrElse]: use it when the fallback is
  /// expensive, or when it depends on what went wrong.
  T getOrElseWith(T Function(Failure failure) fallback) => switch (this) {
        Ok(:final value) => value,
        Err(:final failure) => fallback(failure),
      };

  /// Collapses both branches into a single value of type [R].
  ///
  /// ```dart
  /// final label = result.fold(
  ///   onOk: (user) => user.name,
  ///   onErr: (failure) => failure.message,
  /// );
  /// ```
  R fold<R>({
    required R Function(T value) onOk,
    required R Function(Failure failure) onErr,
  }) =>
      switch (this) {
        Ok(:final value) => onOk(value),
        Err(:final failure) => onErr(failure),
      };

  /// Applies [transform] to the value of an [Ok], passing an [Err] through
  /// untouched.
  Result<R> map<R>(R Function(T value) transform) => switch (this) {
        Ok(:final value) => Ok<R>(transform(value)),
        Err(:final failure) => Err<R>(failure),
      };

  /// The asynchronous counterpart to [map].
  Future<Result<R>> mapAsync<R>(Future<R> Function(T value) transform) async =>
      switch (this) {
        Ok(:final value) => Ok<R>(await transform(value)),
        Err(:final failure) => Err<R>(failure),
      };

  /// Chains another fallible operation onto an [Ok], passing an [Err]
  /// through untouched.
  Result<R> flatMap<R>(Result<R> Function(T value) transform) => switch (this) {
        Ok(:final value) => transform(value),
        Err(:final failure) => Err<R>(failure),
      };

  /// The asynchronous counterpart to [flatMap].
  ///
  /// ```dart
  /// final profile = await (await repository.getUser(id))
  ///     .flatMapAsync((user) => repository.getProfile(user.id));
  /// ```
  Future<Result<R>> flatMapAsync<R>(
    Future<Result<R>> Function(T value) transform,
  ) async =>
      switch (this) {
        Ok(:final value) => await transform(value),
        Err(:final failure) => Err<R>(failure),
      };

  /// Fails an [Ok] whose value does not satisfy [predicate], passing an
  /// [Err] through untouched.
  ///
  /// For a value that arrived successfully but is not usable — an empty cart,
  /// a negative balance — without breaking the chain to write an `if`:
  ///
  /// ```dart
  /// (await getCart())
  ///     .ensure((cart) => cart.isNotEmpty, (_) => const CartEmptyFailure());
  /// ```
  Result<T> ensure(
    bool Function(T value) predicate,
    Failure Function(T value) onUnsatisfied,
  ) =>
      switch (this) {
        Ok(:final value) =>
          predicate(value) ? this : Err<T>(onUnsatisfied(value)),
        Err() => this,
      };

  /// Applies [transform] to the failure of an [Err], passing an [Ok] through
  /// untouched.
  ///
  /// Useful at a layer boundary, to re-label a failure with the origin or
  /// wording that makes sense one level up.
  Result<T> mapFailure(Failure Function(Failure failure) transform) =>
      switch (this) {
        Ok() => this,
        Err(:final failure) => Err<T>(transform(failure)),
      };

  /// Turns an [Err] back into an [Ok] using [transform], leaving an [Ok]
  /// untouched.
  ///
  /// ```dart
  /// final settings = (await load()).recover((_) => Settings.defaults());
  /// ```
  Result<T> recover(T Function(Failure failure) transform) => switch (this) {
        Ok() => this,
        Err(:final failure) => Ok<T>(transform(failure)),
      };

  /// Like [recover], but [transform] may itself fail — a retry, or a fall
  /// back to a cache that might be empty.
  Result<T> recoverWith(Result<T> Function(Failure failure) transform) =>
      switch (this) {
        Ok() => this,
        Err(:final failure) => transform(failure),
      };

  /// The asynchronous counterpart to [recover].
  ///
  /// [transform] runs only on an [Err], so an [Ok] costs nothing beyond the
  /// future this returns.
  Future<Result<T>> recoverAsync(
    Future<T> Function(Failure failure) transform,
  ) async =>
      switch (this) {
        Ok() => this,
        Err(:final failure) => Ok<T>(await transform(failure)),
      };

  /// The asynchronous counterpart to [recoverWith] — the fallback that may
  /// itself fail, when reaching it is asynchronous.
  ///
  /// This is the usual shape of a cache fallback, since reading the cache is
  /// a future and may come back empty:
  ///
  /// ```dart
  /// final user = await api
  ///     .getUser(id)
  ///     .recoverWithAsync((_) => cache.getUser(id));
  /// ```
  Future<Result<T>> recoverWithAsync(
    Future<Result<T>> Function(Failure failure) transform,
  ) async =>
      switch (this) {
        Ok() => this,
        Err(:final failure) => await transform(failure),
      };

  /// The asynchronous counterpart to [mapFailure].
  ///
  /// For a re-label that has to go and look something up first — resolving a
  /// server error code into a localised message, say.
  Future<Result<T>> mapFailureAsync(
    Future<Failure> Function(Failure failure) transform,
  ) async =>
      switch (this) {
        Ok() => this,
        Err(:final failure) => Err<T>(await transform(failure)),
      };

  /// Transforms the value of an [Ok] with [onOk] or the failure of an [Err]
  /// with [onErr], staying a [Result] either way.
  Result<R> mapBoth<R>({
    required R Function(T value) onOk,
    required Failure Function(Failure failure) onErr,
  }) =>
      switch (this) {
        Ok(:final value) => Ok<R>(onOk(value)),
        Err(:final failure) => Err<R>(onErr(failure)),
      };

  /// An alias for [mapFailure].
  Result<T> mapError(Failure Function(Failure failure) transform) =>
      mapFailure(transform);

  /// Runs [action] when this is an [Ok] and returns this result unchanged.
  ///
  /// For side effects — logging, analytics, a cache write — in the middle of
  /// a chain.
  Result<T> onOk(void Function(T value) action) {
    if (this case Ok(:final value)) action(value);
    return this;
  }

  /// Runs [action] when this is an [Err] and returns this result unchanged.
  Result<T> onErr(void Function(Failure failure) action) {
    if (this case Err(:final failure)) action(failure);
    return this;
  }

  /// Runs [action] regardless of whether this is an [Ok] or an [Err], and
  /// returns this result unchanged.
  ///
  /// For a side effect that does not care which branch it was — logging that
  /// an operation finished, stopping a spinner — without writing it twice via
  /// [onOk] and [onErr].
  Result<T> tap(void Function(Result<T> result) action) {
    action(this);
    return this;
  }
}

/// A successful [Result] carrying its [value].
final class Ok<T> extends Result<T> {
  /// Creates a successful result carrying [value].
  const Ok(this.value);

  /// The value the operation produced.
  final T value;

  @override
  bool get isOk => true;

  @override
  bool get isErr => false;

  @override
  String toString() => 'Ok($value)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Ok<Object?> && other.value == value;

  @override
  int get hashCode => Object.hash(Ok, value);
}

/// A failed [Result] carrying its [failure].
final class Err<T> extends Result<T> {
  /// Creates a failed result carrying [failure].
  const Err(this.failure);

  /// What went wrong.
  final Failure failure;

  @override
  bool get isOk => false;

  @override
  bool get isErr => true;

  @override
  String toString() => 'Err($failure)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Err<Object?> && other.failure == failure;

  @override
  int get hashCode => Object.hash(Err, failure);
}

/// Thrown by [Result.valueOrThrow] when the result is an [Err].
///
/// Carries the [failure] itself, so a `catch` at the top of the app can still
/// report it properly instead of losing it to a string.
class FailureException implements Exception {
  /// Wraps [failure] so it can cross a throwing boundary.
  const FailureException(this.failure);

  /// The failure this exception was built from.
  final Failure failure;

  @override
  String toString() => 'FailureException($failure)';
}

/// Flattens a nested result, as produced by mapping with a fallible
/// transform where [Result.flatMap] was wanted.
extension NestedResult<T> on Result<Result<T>> {
  /// Collapses `Result<Result<T>>` into `Result<T>`.
  Result<T> flatten() => switch (this) {
        Ok(:final value) => value,
        Err(:final failure) => Err<T>(failure),
      };
}

/// Chaining for results that have not been awaited yet, so a pipeline reads
/// forwards instead of nesting `await`s:
///
/// ```dart
/// final name = await repository
///     .getUser(id)
///     .flatMapAsync((user) => repository.getProfile(user.id))
///     .map((profile) => profile.displayName)
///     .getOrElse('anonymous');
/// ```
extension FutureResult<T> on Future<Result<T>> {
  /// Awaits this result, then applies [Result.map].
  Future<Result<R>> map<R>(R Function(T value) transform) =>
      then((result) => result.map(transform));

  /// Awaits this result, then applies [Result.mapAsync].
  Future<Result<R>> mapAsync<R>(Future<R> Function(T value) transform) =>
      then((result) => result.mapAsync(transform));

  /// Awaits this result, then applies [Result.flatMap].
  Future<Result<R>> flatMap<R>(Result<R> Function(T value) transform) =>
      then((result) => result.flatMap(transform));

  /// Awaits this result, then applies [Result.flatMapAsync].
  Future<Result<R>> flatMapAsync<R>(
    Future<Result<R>> Function(T value) transform,
  ) =>
      then((result) => result.flatMapAsync(transform));

  /// Awaits this result, then applies [Result.ensure].
  Future<Result<T>> ensure(
    bool Function(T value) predicate,
    Failure Function(T value) onUnsatisfied,
  ) =>
      then((result) => result.ensure(predicate, onUnsatisfied));

  /// Awaits this result, then applies [Result.mapFailure].
  Future<Result<T>> mapFailure(Failure Function(Failure failure) transform) =>
      then((result) => result.mapFailure(transform));

  /// Awaits this result, then applies [Result.recover].
  Future<Result<T>> recover(T Function(Failure failure) transform) =>
      then((result) => result.recover(transform));

  /// Awaits this result, then applies [Result.recoverWith].
  Future<Result<T>> recoverWith(
    Result<T> Function(Failure failure) transform,
  ) =>
      then((result) => result.recoverWith(transform));

  /// Awaits this result, then applies [Result.recoverAsync].
  Future<Result<T>> recoverAsync(
    Future<T> Function(Failure failure) transform,
  ) =>
      then((result) => result.recoverAsync(transform));

  /// Awaits this result, then applies [Result.recoverWithAsync].
  Future<Result<T>> recoverWithAsync(
    Future<Result<T>> Function(Failure failure) transform,
  ) =>
      then((result) => result.recoverWithAsync(transform));

  /// Awaits this result, then applies [Result.mapFailureAsync].
  Future<Result<T>> mapFailureAsync(
    Future<Failure> Function(Failure failure) transform,
  ) =>
      then((result) => result.mapFailureAsync(transform));

  /// Awaits this result, then applies [Result.onOk].
  Future<Result<T>> onOk(void Function(T value) action) =>
      then((result) => result.onOk(action));

  /// Awaits this result, then applies [Result.onErr].
  Future<Result<T>> onErr(void Function(Failure failure) action) =>
      then((result) => result.onErr(action));

  /// Awaits this result, then applies [Result.fold].
  Future<R> fold<R>({
    required R Function(T value) onOk,
    required R Function(Failure failure) onErr,
  }) =>
      then((result) => result.fold(onOk: onOk, onErr: onErr));

  /// Awaits this result, then applies [Result.getOrElse].
  Future<T> getOrElse(T fallback) =>
      then((result) => result.getOrElse(fallback));

  /// Awaits this result, then applies [Result.getOrElseWith].
  Future<T> getOrElseWith(T Function(Failure failure) fallback) =>
      then((result) => result.getOrElseWith(fallback));

  /// Awaits this result, but gives up after [duration].
  ///
  /// On expiry the future completes with an [Err] from [onTimeout], or a
  /// [NetworkFailure] wrapping the [TimeoutException] by default. The
  /// underlying call is not cancelled; its late result is discarded.
  Future<Result<T>> withTimeout(
    Duration duration, {
    Failure Function()? onTimeout,
    // `then<Result<T>>` first: on a `Future<Ok<T>>` receiver, `timeout` would
    // otherwise demand an `Ok<T>` from `onTimeout` and throw a `TypeError`.
  }) =>
      then<Result<T>>((result) => result).timeout(
        duration,
        onTimeout: () {
          final error = TimeoutException('Timed out after $duration', duration);
          return Err<T>(
            onTimeout?.call() ??
                NetworkFailure(
                  title: 'withTimeout',
                  message: error.message!,
                  cause: error,
                ),
          );
        },
      );

  /// Awaits this result, then applies [Result.tap].
  Future<Result<T>> tap(void Function(Result<T> result) action) =>
      then((result) => result.tap(action));

  /// Awaits this result, then reads [Result.valueOrThrow].
  Future<T> get valueOrThrow => then((result) => result.valueOrThrow);

  /// Awaits this result, then reads [Result.isOk].
  Future<bool> get isOk => then((result) => result.isOk);

  /// Awaits this result, then reads [Result.isErr].
  Future<bool> get isErr => then((result) => result.isErr);

  /// Awaits this result, then reads [Result.valueOrNull].
  Future<T?> get valueOrNull => then((result) => result.valueOrNull);

  /// Awaits this result, then reads [Result.failureOrNull].
  Future<Failure?> get failureOrNull => then((result) => result.failureOrNull);
}

/// Helpers for streams of results.
extension StreamResult<T> on Stream<Result<T>> {
  /// The values of the [Ok] events, dropping failures.
  ///
  /// A broadcast stream stays broadcast, and cancelling cancels the source at
  /// once. Stream errors are passed on and do not end the stream.
  Stream<T> get oks => where((result) => result is Ok<T>)
      .map((result) => (result as Ok<T>).value);

  /// The failures of the [Err] events, dropping values.
  ///
  /// Behaves like [oks] with respect to broadcasting, cancelling and errors.
  Stream<Failure> get failures => where((result) => result is Err<T>)
      .map((result) => (result as Err<T>).failure);

  /// Drains the stream into one result, like [Result.collect].
  ///
  /// Stops listening at the first [Err] and returns it.
  Future<Result<List<T>>> collect() async {
    final values = <T>[];
    await for (final result in this) {
      switch (result) {
        case Ok(:final value):
          values.add(value);
        case Err(:final failure):
          return Err<List<T>>(failure);
      }
    }
    return Ok<List<T>>(values);
  }
}

/// Stand-in for the absence of a value, since Dart has no `Unit` of its own.
///
/// Use `Result<Unit>` for operations whose success carries no payload — a
/// logout or a delete — and return [unit] on the success path.
final class Unit {
  /// Creates the unit value. Prefer the [unit] constant.
  const Unit();

  @override
  String toString() => '()';

  @override
  bool operator ==(Object other) => other is Unit;

  @override
  int get hashCode => (Unit).hashCode;
}

/// The single [Unit] value.
const Unit unit = Unit();
