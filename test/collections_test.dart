import 'dart:async';

import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

const _a = UnknownFailure(title: 'a', message: 'a');
const _b = UnknownFailure(title: 'b', message: 'b');

void main() {
  group('Result.partition', () {
    test('splits values and failures, keeping order', () {
      final (values, failures) = Result.partition<int>(const [
        Ok(1),
        Err(_a),
        Ok(2),
        Err(_b),
      ]);

      expect(values, [1, 2]);
      expect(failures, [_a, _b]);
    });
  });

  group('Result.traverse', () {
    test('collects every transformed value', () {
      final result = Result.traverse([1, 2], (int n) => Ok('$n'));

      expect(result.valueOrNull, ['1', '2']);
    });

    test('stops calling transform at the first Err', () {
      final seen = <int>[];

      final result = Result.traverse([1, 2, 3], (int n) {
        seen.add(n);
        return n == 2 ? const Err<int>(_a) : Ok(n);
      });

      expect(result.failureOrNull, _a);
      expect(seen, [1, 2]);
    });
  });

  group('Result.traverseAsync', () {
    test('keeps input order and respects the limit', () async {
      var running = 0;
      var peak = 0;

      final result = await Result.traverseAsync([30, 1, 10, 2, 3], (
        int ms,
      ) async {
        running++;
        if (running > peak) peak = running;
        await Future<void>.delayed(Duration(milliseconds: ms));
        running--;
        return Ok(ms);
      }, concurrency: 2);

      expect(result.valueOrNull, [30, 1, 10, 2, 3]);
      expect(peak, 2);
    });

    test('starts nothing new after an Err and awaits what runs', () async {
      final started = <int>[];
      var finished = 0;

      final result = await Result.traverseAsync([1, 2, 3, 4], (int n) async {
        started.add(n);
        await Future<void>.delayed(Duration(milliseconds: n == 2 ? 1 : 20));
        finished++;
        return n == 2 ? const Err<int>(_a) : Ok(n);
      }, concurrency: 2);

      expect(result.failureOrNull, _a);
      expect(started, [1, 2]);
      expect(finished, 2);
    });

    test('rethrows a throw and starts nothing new', () async {
      final started = <int>[];

      await expectLater(
        Result.traverseAsync([1, 2, 3], (int n) async {
          started.add(n);
          if (n == 1) throw StateError('boom');
          return Ok(n);
        }, concurrency: 1),
        throwsStateError,
      );
      expect(started, [1]);
    });

    test('rejects a concurrency below 1', () {
      expect(
        Result.traverseAsync([1], (int n) async => Ok(n), concurrency: 0),
        throwsArgumentError,
      );
    });
  });

  group('Result.zipAsync', () {
    test('pairs both values, running concurrently', () async {
      final first = Completer<Result<int>>();
      final second = Completer<Result<String>>();
      final zipped = Result.zipAsync(first.future, second.future);
      second.complete(const Ok('x'));
      first.complete(const Ok(1));

      expect((await zipped).valueOrNull, (1, 'x'));
    });

    test('prefers the first failure by position', () async {
      final result = await Result.zipAsync(
        Future<Result<int>>.value(const Err(_a)),
        Future<Result<int>>.value(const Err(_b)),
      );

      expect(result.failureOrNull, _a);
    });

    test('forwards a thrown error', () {
      expect(
        Result.zipAsync(
          Future<Result<int>>.error(StateError('boom')),
          Future<Result<int>>.value(const Ok(1)),
        ),
        throwsStateError,
      );
    });
  });
}
