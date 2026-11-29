import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

const _failure = ApiFailure(title: 'test', message: 'boom', code: 400);
const _other = NetworkFailure(title: 'test', message: 'offline');

void main() {
  group('factories', () {
    test('Result.ok and Result.err build the matching variants', () {
      expect(const Result<int>.ok(1), const Ok<int>(1));
      expect(const Result<int>.err(_failure), const Err<int>(_failure));
    });
  });

  group('valueOrThrow', () {
    test('returns the value of an Ok', () {
      expect(const Ok<int>(1).valueOrThrow, 1);
    });

    test('throws a FailureException carrying the failure of an Err', () {
      expect(
        () => const Err<int>(_failure).valueOrThrow,
        throwsA(
          isA<FailureException>().having((e) => e.failure, 'failure', _failure),
        ),
      );
    });
  });

  group('getOrElseWith', () {
    test('returns the value and never calls the fallback on an Ok', () {
      var called = false;
      final value = const Ok<int>(1).getOrElseWith((_) {
        called = true;
        return 9;
      });

      expect(value, 1);
      expect(called, isFalse);
    });

    test('derives the fallback from the failure on an Err', () {
      expect(const Err<int>(_failure).getOrElseWith((f) => f.code ?? 0), 400);
    });
  });

  group('mapFailure', () {
    test('replaces the failure of an Err', () {
      expect(
        const Err<int>(_failure).mapFailure((_) => _other),
        const Err<int>(_other),
      );
    });

    test('passes an Ok through untouched', () {
      expect(const Ok<int>(1).mapFailure((_) => _other), const Ok<int>(1));
    });
  });

  group('recover', () {
    test('turns an Err into an Ok', () {
      expect(
        const Err<int>(_failure).recover((f) => f.code ?? 0),
        const Ok(400),
      );
    });

    test('leaves an Ok untouched', () {
      expect(const Ok<int>(1).recover((_) => 9), const Ok<int>(1));
    });
  });

  group('recoverWith', () {
    test('can recover into another Ok', () {
      expect(
        const Err<int>(_failure).recoverWith((_) => const Ok<int>(2)),
        const Ok<int>(2),
      );
    });

    test('can fail again with a different failure', () {
      expect(
        const Err<int>(_failure).recoverWith((_) => const Err<int>(_other)),
        const Err<int>(_other),
      );
    });

    test('leaves an Ok untouched', () {
      expect(
        const Ok<int>(1).recoverWith((_) => const Err<int>(_other)),
        const Ok<int>(1),
      );
    });
  });

  group('onOk / onErr', () {
    test('onOk runs only for an Ok and returns the result unchanged', () {
      final seen = <int>[];

      expect(const Ok<int>(1).onOk(seen.add), const Ok<int>(1));
      expect(const Err<int>(_failure).onOk(seen.add), const Err<int>(_failure));
      expect(seen, [1]);
    });

    test('onErr runs only for an Err and returns the result unchanged', () {
      final seen = <Failure>[];

      expect(
        const Err<int>(_failure).onErr(seen.add),
        const Err<int>(_failure),
      );
      expect(const Ok<int>(1).onErr(seen.add), const Ok<int>(1));
      expect(seen, [_failure]);
    });
  });

  group('async combinators', () {
    test('mapAsync transforms an Ok', () async {
      expect(await const Ok<int>(1).mapAsync((n) async => n + 1), const Ok(2));
    });

    test(
      'mapAsync passes an Err through without calling the transform',
      () async {
        var called = false;
        final result = await const Err<int>(_failure).mapAsync((n) async {
          called = true;
          return n;
        });

        expect(result, const Err<int>(_failure));
        expect(called, isFalse);
      },
    );

    test('flatMapAsync chains a fallible async step', () async {
      expect(
        await const Ok<int>(1).flatMapAsync((n) async => Ok<String>('$n')),
        const Ok<String>('1'),
      );
      expect(
        await const Err<int>(
          _failure,
        ).flatMapAsync((n) async => Ok<String>('$n')),
        const Err<String>(_failure),
      );
    });
  });

  group('Result.collect', () {
    test('gathers every value in order', () {
      // Compared through the value: `Ok` equality is `==` on the payload,
      // and two distinct lists are never `==`.
      expect(
        Result.collect(const [Ok<int>(1), Ok<int>(2), Ok<int>(3)]).valueOrThrow,
        [1, 2, 3],
      );
    });

    test('short-circuits on the first failure', () {
      var evaluated = 0;
      Iterable<Result<int>> results() sync* {
        evaluated++;
        yield const Ok<int>(1);
        evaluated++;
        yield const Err<int>(_failure);
        evaluated++;
        yield const Err<int>(_other);
      }

      expect(Result.collect(results()), const Err<List<int>>(_failure));
      expect(evaluated, 2, reason: 'the third element must not be pulled');
    });

    test('an empty iterable collects to an empty Ok', () {
      expect(Result.collect(const <Result<int>>[]).valueOrThrow, isEmpty);
    });
  });

  group('Result.collectFailures', () {
    test('gathers every failure, not just the first', () {
      expect(
        Result.collectFailures(const [
          Ok<int>(1),
          Err<int>(_failure),
          Ok<int>(2),
          Err<int>(_other),
        ]),
        [_failure, _other],
      );
    });

    test('an iterable with no failures collects to an empty list', () {
      expect(Result.collectFailures(const [Ok<int>(1), Ok<int>(2)]), isEmpty);
    });
  });

  group('Result.collectFailuresIndexed', () {
    test('keys each failure by its position', () {
      expect(
        Result.collectFailuresIndexed(const [
          Ok<int>(1),
          Err<int>(_failure),
          Ok<int>(2),
          Err<int>(_other),
        ]),
        {1: _failure, 3: _other},
      );
    });

    test('an iterable with no failures collects to an empty map', () {
      expect(
        Result.collectFailuresIndexed(const [Ok<int>(1), Ok<int>(2)]),
        isEmpty,
      );
    });
  });

  group('Result.zip', () {
    test('combines two Ok values into a record', () {
      expect(
        Result.zip(const Ok<int>(1), const Ok<String>('a')),
        const Ok((1, 'a')),
      );
    });

    test('fails with the first failure when both fail', () {
      expect(
        Result.zip(const Err<int>(_failure), const Err<String>(_other)),
        const Err<(int, String)>(_failure),
      );
    });

    test('fails with the second failure when only it fails', () {
      expect(
        Result.zip(const Ok<int>(1), const Err<String>(_other)),
        const Err<(int, String)>(_other),
      );
    });
  });

  group('Result.zip3', () {
    test('combines three Ok values into a record', () {
      expect(
        Result.zip3(
          const Ok<int>(1),
          const Ok<String>('a'),
          const Ok<bool>(true),
        ),
        const Ok((1, 'a', true)),
      );
    });

    test('fails with the first failure encountered', () {
      expect(
        Result.zip3(
          const Ok<int>(1),
          const Err<String>(_failure),
          const Err<bool>(_other),
        ),
        const Err<(int, String, bool)>(_failure),
      );
    });
  });

  group('tap', () {
    test('runs the action for an Ok and returns the result unchanged', () {
      Result<int>? seen;
      final result = const Ok<int>(1).tap((r) => seen = r);

      expect(result, const Ok<int>(1));
      expect(seen, const Ok<int>(1));
    });

    test('runs the action for an Err and returns the result unchanged', () {
      Result<int>? seen;
      final result = const Err<int>(_failure).tap((r) => seen = r);

      expect(result, const Err<int>(_failure));
      expect(seen, const Err<int>(_failure));
    });
  });

  group('flatten', () {
    test('collapses a nested Ok', () {
      expect(const Ok<Result<int>>(Ok<int>(1)).flatten(), const Ok<int>(1));
    });

    test('collapses an inner Err', () {
      expect(
        const Ok<Result<int>>(Err<int>(_failure)).flatten(),
        const Err<int>(_failure),
      );
    });

    test('collapses an outer Err', () {
      expect(
        const Err<Result<int>>(_failure).flatten(),
        const Err<int>(_failure),
      );
    });
  });

  group('FutureResult', () {
    Future<Result<int>> ok() async => const Ok<int>(1);
    Future<Result<int>> err() async => const Err<int>(_failure);

    test('chains without intermediate awaits', () async {
      final name = await ok()
          .flatMapAsync((n) async => Ok<int>(n + 1))
          .map((n) => 'n=$n')
          .getOrElse('none');

      expect(name, 'n=2');
    });

    test('a failure short-circuits the whole chain', () async {
      var called = false;
      final name = await err()
          .map((n) {
            called = true;
            return 'n=$n';
          })
          .getOrElseWith((f) => f.message);

      expect(name, 'boom');
      expect(called, isFalse);
    });

    test('exposes fold, taps, recovery and the nullable accessors', () async {
      expect(await ok().fold(onOk: (n) => '$n', onErr: (f) => f.message), '1');
      expect(await err().recover((_) => 7), const Ok<int>(7));
      expect(
        await err().recoverWith((_) => const Ok<int>(8)),
        const Ok<int>(8),
      );
      expect(await err().mapFailure((_) => _other), const Err<int>(_other));
      expect(await ok().valueOrNull, 1);
      expect(await err().failureOrNull, _failure);
      expect(await ok().mapAsync((n) async => n * 2), const Ok<int>(2));

      final seen = <int>[];
      await ok().onOk(seen.add);
      final failures = <Failure>[];
      await err().onErr(failures.add);
      expect(seen, [1]);
      expect(failures, [_failure]);
    });
  });

  group('ensure', () {
    test('keeps an Ok whose value satisfies the predicate', () {
      expect(
        const Ok<int>(2).ensure((value) => value.isEven, (_) => _failure),
        const Ok<int>(2),
      );
    });

    test('turns an Ok whose value fails the predicate into an Err', () {
      expect(
        const Ok<int>(3).ensure((value) => value.isEven, (_) => _failure),
        const Err<int>(_failure),
      );
    });

    test('passes the offending value to the failure builder', () {
      final result = const Ok<int>(3).ensure(
        (value) => value.isEven,
        (value) => ApiFailure(title: 'odd', message: '$value is odd'),
      );
      expect(result.failureOrNull?.message, '3 is odd');
    });

    test('passes an Err through without calling the predicate', () {
      var called = false;
      final result = const Err<int>(_other).ensure((_) {
        called = true;
        return true;
      }, (_) => _failure);
      expect(result, const Err<int>(_other));
      expect(called, isFalse);
    });

    test('is available on an un-awaited result', () async {
      final result = await Future.value(
        const Ok<int>(3),
      ).ensure((value) => value.isEven, (_) => _failure);
      expect(result, const Err<int>(_failure));
    });
  });

  group('collectAsync', () {
    test('collects every value when all results are Ok', () async {
      final result = await Result.collectAsync([
        Future.value(const Ok<int>(1)),
        Future.value(const Ok<int>(2)),
      ]);
      expect(result.valueOrNull, [1, 2]);
    });

    test(
      'returns the first failure in order when any result is an Err',
      () async {
        final result = await Result.collectAsync([
          Future.value(const Ok<int>(1)),
          Future.value(const Err<int>(_failure)),
          Future.value(const Err<int>(_other)),
        ]);
        expect(result, const Err<List<int>>(_failure));
      },
    );

    test('awaits every future rather than short-circuiting', () async {
      var completed = 0;
      await Result.collectAsync([
        Future.value(const Err<int>(_failure)),
        Future(() {
          completed++;
          return const Ok<int>(2);
        }),
      ]);
      expect(completed, 1);
    });

    test('returns an empty Ok for no results', () async {
      expect((await Result.collectAsync<int>(const [])).valueOrNull, isEmpty);
    });
  });

  group('future extension gaps', () {
    test('tap sees the result and passes it through', () async {
      Result<int>? seen;
      final result = await Future.value(
        const Ok<int>(1),
      ).tap((value) => seen = value);
      expect(seen, const Ok<int>(1));
      expect(result, const Ok<int>(1));
    });

    test('valueOrThrow unwraps an Ok and throws on an Err', () async {
      expect(await Future.value(const Ok<int>(1)).valueOrThrow, 1);
      expect(
        Future.value(const Err<int>(_failure)).valueOrThrow,
        throwsA(isA<FailureException>()),
      );
    });

    test('isOk and isErr report the awaited branch', () async {
      expect(await Future.value(const Ok<int>(1)).isOk, isTrue);
      expect(await Future.value(const Err<int>(_failure)).isErr, isTrue);
    });
  });

  group('async recovery', () {
    test('recoverAsync turns an Err into an Ok', () async {
      expect(
        await const Err<int>(_failure).recoverAsync((f) async => f.code ?? 0),
        const Ok<int>(400),
      );
    });

    test(
      'recoverAsync leaves an Ok untouched without calling transform',
      () async {
        var called = false;
        final result = await const Ok<int>(1).recoverAsync((_) async {
          called = true;
          return 9;
        });

        expect(result, const Ok<int>(1));
        expect(called, isFalse);
      },
    );

    test('recoverWithAsync can recover into another Ok', () async {
      expect(
        await const Err<int>(
          _failure,
        ).recoverWithAsync((_) async => const Ok<int>(2)),
        const Ok<int>(2),
      );
    });

    test('recoverWithAsync can fail again with a different failure', () async {
      expect(
        await const Err<int>(
          _failure,
        ).recoverWithAsync((_) async => const Err<int>(_other)),
        const Err<int>(_other),
      );
    });

    test('recoverWithAsync leaves an Ok untouched', () async {
      expect(
        await const Ok<int>(
          1,
        ).recoverWithAsync((_) async => const Err<int>(_other)),
        const Ok<int>(1),
      );
    });

    test('mapFailureAsync replaces the failure of an Err', () async {
      expect(
        await const Err<int>(_failure).mapFailureAsync((_) async => _other),
        const Err<int>(_other),
      );
    });

    test('mapFailureAsync leaves an Ok untouched', () async {
      expect(
        await const Ok<int>(1).mapFailureAsync((_) async => _other),
        const Ok<int>(1),
      );
    });

    test('the future extension chains all three', () async {
      Future<Result<int>> err() async => const Err<int>(_failure);
      Future<Result<int>> ok() async => const Ok<int>(1);

      expect(await err().recoverAsync((_) async => 7), const Ok<int>(7));
      expect(
        await err().recoverWithAsync((_) async => const Ok<int>(8)),
        const Ok<int>(8),
      );
      expect(
        await err().mapFailureAsync((_) async => _other),
        const Err<int>(_other),
      );
      expect(await ok().recoverAsync((_) async => 7), const Ok<int>(1));
    });

    test('recoverWithAsync falls back to a cache mid-chain', () async {
      Future<Result<int>> fetch() async => const Err<int>(_failure);
      Future<Result<int>> cache() async => const Ok<int>(42);

      final value = await fetch()
          .recoverWithAsync((_) => cache())
          .map((n) => n + 1)
          .getOrElse(-1);

      expect(value, 43);
    });
  });
}
