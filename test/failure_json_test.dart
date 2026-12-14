import 'dart:convert';

import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

void main() {
  group('Failure.fromJson', () {
    test('round-trips every variant through toJson', () {
      const failures = <Failure>[
        ApiFailure(title: 't', message: 'm', code: 422, referenceId: 'r1'),
        NetworkFailure(title: 't', message: 'm', code: 503),
        UnknownFailure(title: 't', message: 'm'),
        AuthFailure(title: 't', message: 'm'),
        CancelledFailure(),
      ];
      for (final failure in failures) {
        final decoded = jsonDecode(jsonEncode(failure.toJson()));
        expect(Failure.fromJson(decoded as Map<String, Object?>), failure);
      }
    });

    test('falls back to UnknownFailure for an unrecognised type', () {
      final failure = Failure.fromJson({
        'type': 'Mystery',
        'title': 't',
        'message': 'm',
      });
      expect(failure, isA<UnknownFailure>());
      expect(failure.message, 'm');
    });

    test('tolerates missing title and message', () {
      final failure = Failure.fromJson({'type': 'ApiFailure'});
      expect(failure, isA<ApiFailure>());
      expect(failure.title, '');
      expect(failure.message, '');
    });
  });
}
