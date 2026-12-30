import 'dart:async' show TimeoutException;

import 'failure.dart';
import 'result.dart';

/// Turns an arbitrary thrown object into a typed [Failure].
///
/// Implement one per error source you care about — an HTTP client, a native
/// sign-in SDK, a database driver — and keep the source-specific imports
/// inside that implementation. Repositories then catch once and delegate,
/// so the rest of the app only ever sees [Failure]s:
///
/// ```dart
/// Future<Result<User>> getUser() => guard(() async {
///   final dto = await _api.fetchUser();
///   return dto.toDomain();
/// });
/// ```
abstract interface class FailureMapper {
  /// Maps [error] — optionally with its [stackTrace] — to a [Failure].
  Failure map(Object error, [StackTrace? stackTrace]);
}

/// A [FailureMapper] that delegates to [mappers] in order.
///
/// The first mapper whose [ChainedFailureMapper] entry claims the error wins;
/// if none does, [fallback] produces the failure. Use it to compose one
/// mapper per SDK without a single function that imports all of them.
class CompositeFailureMapper implements FailureMapper {
  /// Creates a mapper that tries each of [mappers] in order.
  const CompositeFailureMapper(
    this.mappers, {
    required this.fallback,
    this.onFailure,
  });

  /// Sees every failure this mapper produces, with the error it came from —
  /// one place to hang logging or crash reporting.
  ///
  /// Must not throw: a throw here escapes [map], and so `guard`.
  final void Function(Failure failure, Object error, StackTrace? stackTrace)?
      onFailure;

  /// The mappers to try, in priority order.
  final List<ChainedFailureMapper> mappers;

  /// Produces the failure when no mapper in [mappers] claims the error.
  final FailureMapper fallback;

  @override
  Failure map(Object error, [StackTrace? stackTrace]) {
    final failure = _claim(error, stackTrace);
    onFailure?.call(failure, error, stackTrace);
    return failure;
  }

  Failure _claim(Object error, StackTrace? stackTrace) {
    for (final mapper in mappers) {
      final failure = mapper.tryMap(error, stackTrace);
      if (failure != null) return failure;
    }
    return fallback.map(error, stackTrace);
  }
}

/// A [ChainedFailureMapper] built from a closure, claiming errors of type [E].
///
/// Saves writing a class for a mapping that is one expression. [convert] may
/// return `null` to decline an error of the right type.
///
/// ```dart
/// TypedFailureMapper<HttpException>(
///   (error, _) => failureForHttpStatus(error.status),
/// )
/// ```
class TypedFailureMapper<E extends Object> implements ChainedFailureMapper {
  /// Creates a mapper applying [convert] to every [E].
  const TypedFailureMapper(this.convert);

  /// Builds the failure for an error this mapper claims.
  final Failure? Function(E error, StackTrace? stackTrace) convert;

  @override
  Failure? tryMap(Object error, [StackTrace? stackTrace]) =>
      error is E ? convert(error, stackTrace) : null;
}

/// A mapper that handles only the errors it recognises.
///
/// Returning `null` from [tryMap] passes the error to the next mapper in a
/// [CompositeFailureMapper].
abstract interface class ChainedFailureMapper {
  /// Maps [error] to a [Failure], or returns `null` to decline it.
  Failure? tryMap(Object error, [StackTrace? stackTrace]);
}

/// Maps anything to an [UnknownFailure], surfacing an [Exception]'s message
/// where there is one.
///
/// Useful as the [CompositeFailureMapper.fallback].
class DefaultFailureMapper implements FailureMapper {
  /// Creates the catch-all mapper.
  const DefaultFailureMapper();

  @override
  Failure map(Object error, [StackTrace? stackTrace]) {
    final origin = failureOrigin(stackTrace: stackTrace);
    final text = error.toString();
    final message =
        error is Exception ? text.replaceFirst(_exceptionPrefix, '') : text;
    return UnknownFailure(
      title: origin,
      message: message,
      cause: error,
      stackTrace: stackTrace,
    );
  }
}

/// Runs [body] and converts anything it throws into an [Err] via [mapper].
///
/// This is the one place a repository needs a `try`/`catch`:
///
/// ```dart
/// Future<Result<User>> getUser() =>
///     guard(() async => (await _api.fetchUser()).toDomain(), mapper);
/// ```
///
/// [mapper] defaults to [DefaultFailureMapper], which turns everything into
/// an [UnknownFailure]. That is fine for a script or a first draft, but pass
/// your own mapper anywhere the caller is expected to tell a timeout apart
/// from an expired session.
Future<Result<T>> guard<T>(
  Future<T> Function() body, [
  FailureMapper mapper = const DefaultFailureMapper(),
]) async {
  try {
    return Ok<T>(await body());
  } catch (error, stackTrace) {
    return Err<T>(mapper.map(error, stackTrace));
  }
}

/// Like [guard], but retries [body] up to [maxAttempts] times before mapping
/// the last error.
///
/// For a flaky call worth a second try — a network request, a lock
/// contended by another process — rather than failing on the first blip:
///
/// ```dart
/// Future<Result<User>> getUser() =>
///     guardWithRetry(() async => _api.fetchUser(), mapper, maxAttempts: 3);
/// ```
///
/// [delayBetweenAttempts] runs between attempts, not before the first one or
/// after the last. [maxAttempts] must be at least 1, in which case this
/// behaves exactly like [guard].
///
/// [retryIf] decides which errors are worth another attempt; it defaults to
/// retrying everything. Pass one whenever the call can fail in ways no
/// number of retries will fix — a rejected password, a 404 — so those fail
/// immediately instead of sleeping through every attempt:
///
/// ```dart
/// guardWithRetry(
///   () => _api.fetchUser(),
///   mapper,
///   3,
///   (attempt) => Duration(milliseconds: 200 * attempt),
///   (error) => error is SocketException,
/// );
/// ```
Future<Result<T>> guardWithRetry<T>(
  Future<T> Function() body, [
  FailureMapper mapper = const DefaultFailureMapper(),
  int maxAttempts = 3,
  Duration Function(int attempt)? delayBetweenAttempts,
  bool Function(Object error)? retryIf,
]) async {
  assert(maxAttempts >= 1, 'maxAttempts must be at least 1');
  for (var attempt = 1;; attempt++) {
    try {
      return Ok<T>(await body());
    } catch (error, stackTrace) {
      final isLastAttempt = attempt >= maxAttempts;
      if (isLastAttempt || !(retryIf?.call(error) ?? true)) {
        return Err<T>(mapper.map(error, stackTrace));
      }
      if (delayBetweenAttempts != null) {
        await Future<void>.delayed(delayBetweenAttempts(attempt));
      }
    }
  }
}

/// The synchronous counterpart to [guard].
Result<T> guardSync<T>(
  T Function() body, [
  FailureMapper mapper = const DefaultFailureMapper(),
]) {
  try {
    return Ok<T>(body());
  } catch (error, stackTrace) {
    return Err<T>(mapper.map(error, stackTrace));
  }
}

// Compiled once: `failureOrigin` runs on every mapped error, and a `RegExp`
// literal in a function body is rebuilt on each call.
//
// `_framedMethod` keeps the whole method name even when it contains a space
// (`new Foo.bar`); `_bareMethod` is the fallback for frames with no `(...)`
// part, as obfuscated and web traces produce.
// Anchored at the start, and covering the class name, because every named
// exception in dart:core ends in `Exception`: a bare
// `replaceFirst('Exception: ', '')` matched mid-string and turned
// `FormatException: bad input` into `Formatbad input`. Stripping the whole
// prefix also keeps `Exception('x')` and `FormatException('x')` consistent
// with each other.
final RegExp _exceptionPrefix = RegExp(r'^\w*Exception: ');

final RegExp _framedMethod = RegExp(r'#\d+\s+(.+?)\s+\(');
final RegExp _bareMethod = RegExp(r'#\d+\s+(\S+)');

// Web traces are the JavaScript engine's own: `at name (url:1:2)` on V8,
// `name@url:1:2` on Firefox and Safari. Nameless frames match neither.
final RegExp _v8Method = RegExp(r'^\s*at (?:async |new )?(.+?) \(');
final RegExp _geckoMethod = RegExp(r'^([^@\s]+)@\S+:\d+');

// shortcut: dart2js runtime frames are recognised by their unminified names;
// a minified trace only yields minified names, so map it with source maps.
final RegExp _webRuntimeFrame = RegExp(
  r'throwExpression|wrapException|throw_|StackTrace_current|failureOrigin',
);

String? _webMethod(String line) {
  final match = _v8Method.firstMatch(line) ?? _geckoMethod.firstMatch(line);
  final method = match?.group(1)?.replaceFirst('Object.', '');
  return method == null || _webRuntimeFrame.hasMatch(method) ? null : method;
}

/// Best-effort name of the call site that produced a failure, for use as
/// [Failure.title].
///
/// Pass the [stackTrace] that came with the error whenever you have one — it
/// points at where the error was *thrown*. Without it this falls back to
/// [StackTrace.current], which inside a mapper is where the error was
/// *caught*: by then the throwing frame has already unwound.
///
/// Returns the first frame that is not part of `verdict` itself and not from
/// one of [skipFiles] — pass the file names of your own mapper helpers so
/// their frames do not shadow the real origin. Returns `'Unknown Location'`
/// when no frame can be read, as happens on some obfuscated release builds.
///
/// Frames without a name — closures, local functions — are reported by Dart
/// as `someFunction.<anonymous closure>`, so prefer calling this from a named
/// method if you want a precise label.
///
/// This parses a stack trace on every call, so it is meant for error paths
/// only — never call it on a hot path.
String failureOrigin({
  StackTrace? stackTrace,
  Set<String> skipFiles = const {},
}) {
  // Matched by package URI, not by file name: `result.dart` and
  // `failure.dart` are names a host app is very likely to use too, and
  // skipping those frames would hide the very call site we are looking for.
  const ownPackage = 'package:verdict/';

  // Walked line by line rather than `split`, so a deep stack trace does not
  // allocate a list of every frame to read only the first usable one.
  final trace = (stackTrace ?? StackTrace.current).toString();
  for (var start = 0; start < trace.length;) {
    final newline = trace.indexOf('\n', start);
    final end = newline == -1 ? trace.length : newline;
    final line = trace.substring(start, end);
    start = end + 1;

    // `isEmpty` rather than `trim().isEmpty`: a whitespace-only line matches
    // neither pattern below, so it falls through on its own, and this skips
    // the per-frame allocation trimming would cost.
    if (line.isEmpty) continue;
    if (line.contains(ownPackage)) continue;
    // `line.contains` is torn off into a closure before `any` runs, so the
    // guard keeps that allocation off the path callers who pass no
    // `skipFiles` take. Both are allocation savings; neither moves the clock
    // measurably, since this loop is dominated by the regex below.
    if (skipFiles.isNotEmpty && skipFiles.any(line.contains)) continue;

    final match =
        _framedMethod.firstMatch(line) ?? _bareMethod.firstMatch(line);
    final method = match?.group(1) ?? _webMethod(line);
    if (method != null) return method;
  }
  return 'Unknown Location';
}

/// Maps an HTTP [status] code to a [Failure].
///
/// 401 and 403 become [AuthFailure]; 408 and 504 (the request or the gateway
/// timed out) become [NetworkFailure]; everything else, including 429 and
/// the 5xx family, becomes [ApiFailure]. [code] is always [status].
Failure failureForHttpStatus(
  int status, {
  String title = 'HTTP',
  String? message,
  String? referenceId,
  Object? cause,
  StackTrace? stackTrace,
}) {
  switch (status) {
    case 401 || 403:
      return AuthFailure(
        title: title,
        message: message ?? 'Not authorised.',
        cause: cause,
        stackTrace: stackTrace,
      );
    case 408 || 504:
      return NetworkFailure(
        title: title,
        message: message ?? 'The request timed out.',
        code: status,
        cause: cause,
        stackTrace: stackTrace,
      );
    default:
      return ApiFailure(
        title: title,
        message: message ?? 'The server responded with $status.',
        code: status,
        referenceId: referenceId,
        cause: cause,
        stackTrace: stackTrace,
      );
  }
}

/// Maps a `dart:async` [TimeoutException] to a [NetworkFailure], declining
/// anything else. Web-safe, so it needs no `dart:io`.
class TimeoutFailureMapper implements ChainedFailureMapper {
  /// Creates the mapper.
  const TimeoutFailureMapper();

  @override
  Failure? tryMap(Object error, [StackTrace? stackTrace]) {
    if (error is! TimeoutException) return null;
    return NetworkFailure(
      title: failureOrigin(stackTrace: stackTrace),
      message: error.message ?? 'The operation timed out.',
      cause: error,
      stackTrace: stackTrace,
    );
  }
}

/// Gives back the [Failure] inside a [FailureException], declining anything
/// else.
///
/// Without it, a `valueOrThrow` inside `guard` arrives as an
/// [UnknownFailure] and the original variant is lost. Put it first in a
/// [CompositeFailureMapper].
class FailureExceptionMapper implements ChainedFailureMapper {
  /// Creates the mapper.
  const FailureExceptionMapper();

  @override
  Failure? tryMap(Object error, [StackTrace? stackTrace]) =>
      error is FailureException ? error.failure : null;
}
