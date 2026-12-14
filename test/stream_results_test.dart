import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

const _f = UnknownFailure(title: 't', message: 'boom');

Stream<Result<int>> _source() =>
    Stream.fromIterable(const [Ok(1), Err<int>(_f), Ok(2)]);

void main() {
  group('Stream<Result>', () {
    test('oks emits only success values', () {
      expect(_source().oks, emitsInOrder([1, 2, emitsDone]));
    });

    test('failures emits only failures', () {
      expect(_source().failures, emitsInOrder([_f, emitsDone]));
    });

    test('collect gathers values, short-circuiting on the first Err', () async {
      expect(await _source().collect(), const Err<List<int>>(_f));
      final ok = await Stream<Result<int>>.fromIterable(const [
        Ok(1),
        Ok(2),
      ]).collect();
      expect(ok.valueOrNull, [1, 2]);
    });
  });
}
