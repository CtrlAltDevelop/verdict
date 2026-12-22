import 'dart:async';

import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

void main() {
  group('Future.toResult', () {
    test('wraps a value in Ok', () async {
      expect(await Future.value(1).toResult(), const Ok<int>(1));
    });

    test('maps an error with the supplied mapper', () async {
      final result = await Future<int>.error(TimeoutException('slow')).toResult(
        const CompositeFailureMapper([
          TimeoutFailureMapper(),
        ], fallback: DefaultFailureMapper()),
      );

      expect(result.failureOrNull, isA<NetworkFailure>());
    });
  });

  group('Stream.toResults', () {
    test('turns errors into Err events and keeps listening', () async {
      final controller = StreamController<int>();
      final events = controller.stream.toResults().toList();
      controller
        ..add(1)
        ..addError(Exception('boom'))
        ..add(2);
      await controller.close();

      final results = await events;
      expect(results, hasLength(3));
      expect(results[0], const Ok<int>(1));
      expect(results[1].failureOrNull?.message, 'boom');
      expect(results[2], const Ok<int>(2));
    });

    test('stays a broadcast stream', () {
      final controller = StreamController<int>.broadcast();
      addTearDown(controller.close);

      expect(controller.stream.toResults().isBroadcast, isTrue);
    });
  });
}
