import 'dart:async';

import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

const _f1 = UnknownFailure(title: 't', message: 'one');
const _f2 = UnknownFailure(title: 't', message: 'two');

void main() {
  group('zipWith / zip4', () {
    test('zipWith combines two Oks', () {
      expect(
        Result.zipWith(const Ok(2), const Ok(3), (a, b) => a * b),
        const Ok(6),
      );
    });
    test('zipWith returns first failure', () {
      expect(
        Result.zipWith<int, int, int>(
          const Err(_f1),
          const Err(_f2),
          (a, b) => a + b,
        ),
        const Err<int>(_f1),
      );
    });
    test('zip4 combines four Oks', () {
      expect(
        Result.zip4(const Ok(1), const Ok('a'), const Ok(true), const Ok(2.0)),
        const Ok((1, 'a', true, 2.0)),
      );
    });
    test('zip4 returns the first failure', () {
      final r = Result.zip4<int, int, int, int>(
        const Ok(1),
        const Err(_f2),
        const Err(_f1),
        const Ok(4),
      );
      expect(r.failureOrNull, _f2);
    });
  });

  group('mapBoth / mapError', () {
    test('mapBoth transforms Ok value', () {
      final r = const Ok<int>(1).mapBoth(onOk: (v) => '$v', onErr: (f) => f);
      expect(r, const Ok('1'));
    });
    test('mapBoth transforms Err failure', () {
      final r = const Err<int>(_f1).mapBoth(onOk: (v) => v, onErr: (_) => _f2);
      expect(r, const Err<int>(_f2));
    });
    test('mapError is mapFailure', () {
      expect(const Err<int>(_f1).mapError((_) => _f2), const Err<int>(_f2));
      const ok = Ok<int>(1);
      expect(identical(ok.mapError((_) => _f2), ok), isTrue);
    });
  });

  group('Result.retry', () {
    test('retries Err results until Ok', () async {
      var calls = 0;
      final r = await Result.retry<int>(
        () async => ++calls < 3 ? const Err<int>(_f1) : const Ok(7),
        maxAttempts: 5,
      );
      expect(r, const Ok(7));
      expect(calls, 3);
    });
    test('returns last Err after maxAttempts', () async {
      var calls = 0;
      final r = await Result.retry<int>(() async {
        calls++;
        return const Err<int>(_f1);
      }, maxAttempts: 2);
      expect(r, const Err<int>(_f1));
      expect(calls, 2);
    });
    test('retryIf false stops immediately', () async {
      var calls = 0;
      await Result.retry<int>(() async {
        calls++;
        return const Err<int>(_f1);
      }, retryIf: (_) => false);
      expect(calls, 1);
    });
    test('delay runs between attempts only', () async {
      final delays = <int>[];
      await Result.retry<int>(
        () async => const Err<int>(_f1),
        maxAttempts: 3,
        delayBetweenAttempts: (a) {
          delays.add(a);
          return Duration.zero;
        },
      );
      expect(delays, [1, 2]);
    });
    test('thrown errors are not caught', () {
      expect(
        Result.retry<int>(() async => throw StateError('x')),
        throwsStateError,
      );
    });
  });

  group('Result.guard', () {
    test('wraps value', () async {
      expect(await Result.guard(() async => 1), const Ok(1));
    });
    test('maps thrown error with mapper', () async {
      final r = await Result.guard<int>(
        () async => throw TimeoutException('x'),
        const CompositeFailureMapper([
          TimeoutFailureMapper(),
        ], fallback: DefaultFailureMapper()),
      );
      expect(r.failureOrNull, isA<NetworkFailure>());
    });
    test('guardSync', () {
      expect(Result.guardSync(() => 2), const Ok(2));
      expect(Result.guardSync<int>(() => throw StateError('x')).isErr, isTrue);
    });
  });

  group('Result.unit', () {
    test('is a canonical const Ok', () {
      expect(identical(Result.unit, Result.unit), isTrue);
      expect(Result.unit, const Ok(unit));
    });
  });

  group('failureForHttpStatus', () {
    test('401 and 403 are AuthFailure', () {
      expect(failureForHttpStatus(401), isA<AuthFailure>());
      expect(failureForHttpStatus(403), isA<AuthFailure>());
    });
    test('408 and 504 are NetworkFailure with code', () {
      for (final s in [408, 504]) {
        final f = failureForHttpStatus(s);
        expect(f, isA<NetworkFailure>());
        expect(f.code, s);
      }
    });
    test('429, other 4xx and 5xx are ApiFailure with code', () {
      for (final s in [400, 404, 409, 422, 429, 500, 502, 503]) {
        final f = failureForHttpStatus(s);
        expect(f, isA<ApiFailure>());
        expect(f.code, s);
      }
    });
    test('uses supplied message, title and referenceId', () {
      final f = failureForHttpStatus(
        404,
        message: 'gone',
        title: 'getUser',
        referenceId: 'r1',
      );
      expect(f.message, 'gone');
      expect(f.title, 'getUser');
      expect(f.referenceId, 'r1');
    });
    test('unmapped status code falls back to ApiFailure', () {
      expect(failureForHttpStatus(999), isA<ApiFailure>());
    });
  });

  group('TimeoutFailureMapper', () {
    test('maps TimeoutException', () {
      final f = const TimeoutFailureMapper().tryMap(TimeoutException('t'));
      expect(f, isA<NetworkFailure>());
    });
    test('declines other errors', () {
      expect(const TimeoutFailureMapper().tryMap(StateError('x')), isNull);
    });
  });
}
