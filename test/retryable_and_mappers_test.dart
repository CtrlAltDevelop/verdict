import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

const _fallback = DefaultFailureMapper();

void main() {
  group('Failure.isRetryable', () {
    test('is true for transport errors and transient statuses', () {
      expect(
        const NetworkFailure(title: 't', message: 'm').isRetryable,
        isTrue,
      );
      for (final status in [429, 500, 502, 503]) {
        expect(failureForHttpStatus(status).isRetryable, isTrue);
      }
    });

    test('is false for everything else', () {
      const failures = <Failure>[
        ApiFailure(title: 't', message: 'm', code: 404),
        ApiFailure(title: 't', message: 'm'),
        UnknownFailure(title: 't', message: 'm'),
        AuthFailure(title: 't', message: 'm'),
        CancelledFailure(),
      ];

      expect(failures.where((f) => f.isRetryable), isEmpty);
    });
  });

  group('TypedFailureMapper', () {
    final mapper = TypedFailureMapper<FormatException>(
      (error, _) => UnknownFailure(title: 'parse', message: error.message),
    );

    test('maps its own error type', () {
      expect(mapper.tryMap(const FormatException('bad'))?.message, 'bad');
    });

    test('declines anything else', () {
      expect(mapper.tryMap(StateError('x')), isNull);
    });
  });

  group('CompositeFailureMapper.onFailure', () {
    test('sees chained and fallback failures', () {
      final seen = <(Failure, Object)>[];
      final composite = CompositeFailureMapper(
        const [TimeoutFailureMapper()],
        fallback: _fallback,
        onFailure: (failure, error, _) => seen.add((failure, error)),
      );

      final first = composite.map('raw');
      final error = const FormatException('x');
      final second = CompositeFailureMapper(
        [TypedFailureMapper<FormatException>((e, _) => first)],
        fallback: _fallback,
        onFailure: (failure, error, _) => seen.add((failure, error)),
      ).map(error);

      expect(seen, [(first, 'raw'), (second, error)]);
    });
  });
}
