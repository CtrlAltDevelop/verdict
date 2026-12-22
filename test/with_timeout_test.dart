import 'dart:async';

import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

Future<Result<int>> _after(Duration d, Result<int> r) =>
    Future.delayed(d, () => r);

void main() {
  _covariantTimeout();

  group('Future<Result>.withTimeout', () {
    test('passes through a result that arrives in time', () async {
      final r = await _after(
        Duration.zero,
        const Ok(1),
      ).withTimeout(const Duration(seconds: 1));
      expect(r, const Ok(1));
    });

    test('returns a NetworkFailure when too slow', () async {
      final r = await _after(
        const Duration(milliseconds: 200),
        const Ok(1),
      ).withTimeout(const Duration(milliseconds: 10));
      expect(r.failureOrNull, isA<NetworkFailure>());
      expect(r.failureOrNull?.cause, isA<TimeoutException>());
    });

    test('uses onTimeout when supplied', () async {
      const custom = UnknownFailure(title: 't', message: 'slow');
      final r = await _after(
        const Duration(milliseconds: 200),
        const Ok(1),
      ).withTimeout(const Duration(milliseconds: 10), onTimeout: () => custom);
      expect(r, const Err<int>(custom));
    });
  });
}

void _covariantTimeout() {
  test('times out a Future<Ok<T>> without a TypeError', () async {
    final Future<Ok<int>> slow = Future.delayed(
      const Duration(milliseconds: 200),
      () => const Ok(1),
    );
    final r = await slow.withTimeout(const Duration(milliseconds: 10));
    expect(r.failureOrNull, isA<NetworkFailure>());
  });
}
