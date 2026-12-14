import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

const _f1 = UnknownFailure(title: 't', message: 'one');
const _f2 = UnknownFailure(title: 't', message: 'two');

Future<Result<int>> _after(int ms, Result<int> r) =>
    Future.delayed(Duration(milliseconds: ms), () => r);

void main() {
  group('Result.firstOk', () {
    test('returns the first Ok to complete, ignoring earlier Errs', () async {
      final r = await Result.firstOk([
        _after(0, const Err(_f1)),
        _after(30, const Ok(2)),
        _after(300, const Ok(3)),
      ]);
      expect(r, const Ok(2));
    });

    test('returns the last failure when every future fails', () async {
      final r = await Result.firstOk([
        _after(0, const Err(_f1)),
        _after(30, const Err(_f2)),
      ]);
      expect(r, const Err<int>(_f2));
    });

    test('returns Err for an empty list', () async {
      final r = await Result.firstOk<int>([]);
      expect(r.failureOrNull, isA<UnknownFailure>());
    });
  });
}
