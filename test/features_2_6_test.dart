import 'dart:async';
import 'dart:convert';

import 'package:test/test.dart';
import 'package:verdict/verdict.dart';

const _net = NetworkFailure(title: 't', message: 'm');
const _auth = AuthFailure(title: 't', message: 'a');

void main() {
  group('collectMap', () {
    test('keeps keys, or returns the first failure', () {
      expect(
        Result.collectMap({'a': const Ok(1), 'b': const Ok(2)}).valueOrNull,
        {'a': 1, 'b': 2},
      );
      expect(
        Result.collectMap<String, int>(
          {'a': const Err(_net), 'b': const Err(_auth)},
        ),
        const Err<Map<String, int>>(_net),
      );
    });

    test('async form pairs each value with its key', () async {
      final result = await Result.collectMapAsync({
        'slow': Future.delayed(const Duration(milliseconds: 5), () {
          return const Ok(1);
        }),
        'fast': Future.value(const Ok(2)),
      });
      expect(result.valueOrNull, {'slow': 1, 'fast': 2});
    });
  });

  test('foldAll stops at the first failure', () {
    var calls = 0;
    Result<int> add(int sum, int n) {
      calls++;
      return n < 0 ? const Err(_net) : Ok(sum + n);
    }

    expect(Result.foldAll([1, 2], 0, add), const Ok(3));
    calls = 0;
    expect(Result.foldAll([1, -1, 2], 0, add), const Err<int>(_net));
    expect(calls, 2);
  });

  group('serialization', () {
    test('round-trips both branches through JSON', () {
      Result<int> trip(Result<int> r) => Result.fromJson(
            jsonDecode(jsonEncode(r.toMap((v) => v))) as Map<String, Object?>,
            (v) => v! as int,
          );
      expect(trip(const Ok(3)), const Ok(3));
      expect(trip(const Err(_auth)), const Err<int>(_auth));
    });

    test('keeps an Ok holding null apart from an error', () {
      final map = const Ok<int?>(null).toMap((v) => v);
      expect(
          Result.fromJson<int?>(map, (v) => v as int?), const Ok<int?>(null));
    });

    test('a map with neither entry is an UnknownFailure', () {
      final result = Result.fromJson<int>({}, (v) => v! as int);
      expect(result.failureOrNull, isA<UnknownFailure>());
    });

    test('accepts a code decoded as a double', () {
      final failure =
          Failure.fromJson({'type': 'ApiFailure', 'code': jsonDecode('500.0')});
      expect(failure.code, 500);
    });
  });

  group('chaining', () {
    test('recoverOn handles only the named variant', () async {
      const Result<int> net = Err(_net);
      const Result<int> auth = Err(_auth);
      expect(net.recoverOn<NetworkFailure>((f) => 0), const Ok(0));
      expect(auth.recoverOn<NetworkFailure>((f) => 0), auth);
      expect(const Ok(1).recoverOn<NetworkFailure>((f) => 0), const Ok(1));
      expect(
        await Future.value(net).recoverOn<NetworkFailure>((f) => 2),
        const Ok(2),
      );
    });

    test('flatTap keeps the value unless the action fails', () async {
      const Result<int> ok = Ok(1);
      expect(ok.flatTap((_) => const Ok('ignored')), ok);
      expect(ok.flatTap((_) => const Err<int>(_net)), const Err<int>(_net));
      expect(await ok.flatTapAsync((_) async => const Ok(unit)), ok);
      expect(
        await Future.value(ok)
            .flatTapAsync((_) async => const Err<Unit>(_auth))
            .flatTap((_) => fail('must not run')),
        const Err<int>(_auth),
      );
    });

    test('onOkAsync and onErrAsync await only their branch', () async {
      final seen = <Object>[];
      Future<void> record(Object o) async {
        await Future<void>.delayed(Duration.zero);
        seen.add(o);
      }

      await Future.value(const Ok(1) as Result<int>)
          .onOkAsync(record)
          .onErrAsync(record);
      expect(seen, [1]);
      await const Err<int>(_net).onErrAsync(record);
      expect(seen, [1, _net]);
    });

    test('requireNotNull turns Ok(null) into a failure', () {
      expect(const Ok<int?>(1).requireNotNull(() => _net), const Ok(1));
      expect(
        const Ok<int?>(null).requireNotNull(() => _net),
        const Err<int>(_net),
      );
      expect(
        const Err<int?>(_auth).requireNotNull(() => _net),
        const Err<int>(_auth),
      );
    });

    test('requireNotNull on a future result', () async {
      final Future<Result<int?>> pending = Future.value(const Ok(null));
      expect(await pending.requireNotNull(() => _net), const Err<int>(_net));
    });
  });

  group('Failure', () {
    test('copyWith on the base type keeps the variant', () {
      const failures = <Failure>[
        _net,
        _auth,
        ApiFailure(title: 't', message: 'm', code: 500),
        UnknownFailure(title: 't', message: 'm'),
        CancelledFailure(),
      ];
      for (final failure in failures) {
        final copy = failure.copyWith(title: 'new');
        expect(copy.runtimeType, failure.runtimeType);
        expect(copy.title, 'new');
        expect(copy.code, failure.code);
      }
    });

    test('toString names the variant', () {
      expect(_net.toString(), startsWith('NetworkFailure(title: t'));
    });

    test('FailureExceptionMapper keeps the original failure', () async {
      const mapper = CompositeFailureMapper(
        [FailureExceptionMapper()],
        fallback: DefaultFailureMapper(),
      );
      final result = await guard(
        () async => const Err<int>(_auth).valueOrThrow,
        mapper,
      );
      expect(result, const Err<int>(_auth));
      expect(const FailureExceptionMapper().tryMap(StateError('x')), isNull);
    });
  });

  test('exponentialBackoff rejects a NaN jitter', () {
    expect(() => exponentialBackoff(jitter: double.nan), throwsArgumentError);
  });

  group('SingleFlight', () {
    test('shares a running call and starts afresh afterwards', () async {
      final flight = SingleFlight<String, int>();
      var calls = 0;
      final gate = Completer<void>();
      Future<Result<int>> body() async {
        final call = ++calls;
        await gate.future;
        return Ok(call);
      }

      final a = flight.run('k', body);
      final b = flight.run('k', body);
      expect(flight.isRunning('k'), isTrue);
      gate.complete();
      expect(await a, const Ok(1));
      expect(await b, const Ok(1));
      expect(flight.isRunning('k'), isFalse);
      expect(await flight.run('k', body), const Ok(2));
    });

    test('a forgotten call does not evict its replacement', () async {
      final flight = SingleFlight<String, int>();
      final first = Completer<Result<int>>();
      final second = Completer<Result<int>>();
      final a = flight.run('k', () => first.future);
      flight.forget('k');
      final b = flight.run('k', () => second.future);
      first.complete(const Ok(1));
      await a;
      expect(flight.isRunning('k'), isTrue);
      second.complete(const Ok(2));
      expect(await b, const Ok(2));
    });

    test('a throwing body reaches the caller and clears the key', () async {
      final flight = SingleFlight<String, int>();
      await expectLater(
        flight.run('k', () => throw StateError('x')),
        throwsStateError,
      );
      expect(flight.isRunning('k'), isFalse);
    });
  });

  test('run from the synchronous part of body shares the call', () async {
    final flight = SingleFlight<String, int>();
    var calls = 0;
    Future<Result<int>>? inner;
    Future<Result<int>> body() async {
      if (++calls == 1) inner = flight.run('k', body);
      return Ok(calls);
    }

    final outer = flight.run('k', body);
    expect(inner, same(outer));
    expect(await outer, const Ok(1));
    expect(calls, 1);
    expect(flight.isRunning('k'), isFalse);
  });

  group('streams', () {
    Stream<Result<int>> source() =>
        Stream.fromIterable([const Ok(1), const Err(_net), const Ok(2)]);

    test('mapOk, flatMapOk and asyncFlatMapOk pass failures through', () async {
      expect(
        await source().mapOk((n) => n * 10).toList(),
        [const Ok(10), const Err<int>(_net), const Ok(20)],
      );
      expect(
        await source().flatMapOk((n) => Ok('$n')).toList(),
        [const Ok('1'), const Err<String>(_net), const Ok('2')],
      );
      expect(
        await source().asyncFlatMapOk((n) async => Ok(n + 1)).toList(),
        [const Ok(2), const Err<int>(_net), const Ok(3)],
      );
    });

    test('a stream error does not end oks or failures', () async {
      for (final pick in <Stream<Object> Function(Stream<Result<int>>)>[
        (s) => s.oks,
        (s) => s.failures,
      ]) {
        final controller = StreamController<Result<int>>();
        final seen = <Object>[];
        pick(controller.stream).listen(seen.add, onError: seen.add);
        controller
          ..addError('boom')
          ..add(const Ok(1))
          ..add(const Err(_net));
        await controller.close();
        expect(seen, hasLength(2));
        expect(seen.first, 'boom');
      }
    });

    test('asyncFlatMapOk stays ordered on a broadcast source', () async {
      final controller = StreamController<Result<int>>.broadcast();
      final done = controller.stream.asyncFlatMapOk((n) async {
        await Future<void>.delayed(Duration(milliseconds: 6 - 2 * n));
        return Ok(n);
      }).toList();
      controller
        ..add(const Ok(0))
        ..add(const Ok(1))
        ..add(const Ok(2));
      await controller.close();
      expect(await done, const [Ok(0), Ok(1), Ok(2)]);
    });

    test('partition splits values from failures', () async {
      final (values, failures) = await source().partition();
      expect(values, [1, 2]);
      expect(failures, [_net]);
    });

    test('oks and failures keep a broadcast stream broadcast', () {
      final stream = source().asBroadcastStream();
      expect(stream.oks.isBroadcast, isTrue);
      expect(stream.failures.isBroadcast, isTrue);
    });

    test('cancelling oks cancels the source without another event', () async {
      var cancelled = false;
      final controller =
          StreamController<Result<int>>(onCancel: () => cancelled = true);
      final subscription = controller.stream.oks.listen((_) {});
      await subscription.cancel();
      expect(cancelled, isTrue);
    });
  });
}
