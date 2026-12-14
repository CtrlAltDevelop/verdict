import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

const _missing = UnknownFailure(title: 't', message: 'missing');

void main() {
  group('Result.fromNullable', () {
    test('wraps a non-null value in Ok', () {
      expect(Result.fromNullable<int>(3, () => _missing), const Ok(3));
    });

    test('returns Err from the supplier when the value is null', () {
      expect(
        Result.fromNullable<int>(null, () => _missing),
        const Err<int>(_missing),
      );
    });

    test('does not call the supplier for a non-null value', () {
      var calls = 0;
      Result.fromNullable<int>(1, () {
        calls++;
        return _missing;
      });
      expect(calls, 0);
    });
  });
}
