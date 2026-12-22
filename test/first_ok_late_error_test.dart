import 'dart:async';

import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

void main() {
  test('an attempt that throws after firstOk resolved is ignored', () async {
    final errors = <Object>[];
    await runZonedGuarded(() async {
      final late = Completer<Result<int>>();
      final result = await Result.firstOk([
        Future<Result<int>>.value(const Ok(1)),
        late.future,
      ]);
      late.completeError(StateError('late'));
      await Future<void>.delayed(Duration.zero);
      expect(result, const Ok<int>(1));
    }, (error, _) => errors.add(error));

    expect(errors, isEmpty);
  });
}
