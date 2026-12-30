import 'dart:math' as math;

/// Builds an exponential backoff with jitter, for the `delayBetweenAttempts`
/// of `Result.retry` and `guardWithRetry`.
///
/// Attempt `n` waits `base * factor^(n - 1)`, capped at [max], then shortened
/// by a random share of up to [jitter] (0 is none, 1 is anywhere from zero to
/// the full delay) so that clients which failed together do not retry
/// together. Pass [random] to make the delays repeatable in a test.
///
/// ```dart
/// await Result.retry(
///   () => repo.getUser(id),
///   delayBetweenAttempts: exponentialBackoff(),
///   retryIf: (failure) => failure.isRetryable,
/// );
/// ```
Duration Function(int attempt) exponentialBackoff({
  Duration base = const Duration(milliseconds: 200),
  double factor = 2,
  Duration max = const Duration(seconds: 30),
  double jitter = 0.5,
  math.Random? random,
}) {
  if (!(jitter >= 0 && jitter <= 1)) {
    throw ArgumentError.value(jitter, 'jitter', 'must be between 0 and 1');
  }
  final source = random ?? math.Random();
  return (attempt) {
    // `min` also absorbs the infinity a very large attempt number produces.
    final capped = base == Duration.zero
        ? 0.0
        : math.min(
            base.inMicroseconds * math.pow(factor, attempt - 1).toDouble(),
            max.inMicroseconds.toDouble(),
          );
    final scale = 1 - jitter * source.nextDouble();
    return Duration(microseconds: (capped * scale).round());
  };
}
