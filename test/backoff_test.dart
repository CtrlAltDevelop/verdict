import 'dart:math';

import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

class _FixedRandom implements Random {
  _FixedRandom(this.value);
  final double value;

  @override
  double nextDouble() => value;

  @override
  bool nextBool() => false;

  @override
  int nextInt(int max) => 0;
}

void main() {
  group('exponentialBackoff', () {
    test('doubles from base and caps at max', () {
      final delay = exponentialBackoff(
        base: const Duration(milliseconds: 100),
        max: const Duration(milliseconds: 500),
        jitter: 0,
      );

      expect([1, 2, 3, 4, 5000].map((n) => delay(n).inMilliseconds), [
        100,
        200,
        400,
        500,
        500,
      ]);
    });

    test('jitter only shortens the delay, by at most its fraction', () {
      final delay = exponentialBackoff(
        base: const Duration(milliseconds: 100),
        jitter: 0.5,
        random: _FixedRandom(1),
      );

      expect(delay(1), const Duration(milliseconds: 50));
    });

    test('rejects a jitter outside 0..1', () {
      expect(() => exponentialBackoff(jitter: 2), throwsArgumentError);
    });

    test('plugs into Result.retry', () async {
      var calls = 0;

      await Result.retry(() async {
        calls++;
        return const Err<int>(NetworkFailure(title: 't', message: 'm'));
      }, delayBetweenAttempts: exponentialBackoff(base: Duration.zero));

      expect(calls, 3);
    });
  });
}
