# verdict

<p align="center">
  <a href="https://ctrlaltdev.me/verdict/">
    <img src="https://img.shields.io/badge/%E2%96%B6_LIVE_DEMO-Try_it_in_your_browser-0175C2?style=for-the-badge&logo=dart&logoColor=white&labelColor=0F172A" alt="Live demo: try it in your browser" height="44">
  </a>
</p>

The demo is a `switch` over `Result`, running in your browser, with
a button per failure path.

[![pub package](https://img.shields.io/pub/v/verdict.svg)](https://pub.dev/packages/verdict)
[![pub points](https://img.shields.io/pub/points/verdict)](https://pub.dev/packages/verdict/score)
[![pub likes](https://img.shields.io/pub/likes/verdict)](https://pub.dev/packages/verdict/score)
[![CI](https://github.com/CtrlAltDevelop/verdict/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/CtrlAltDevelop/verdict/actions/workflows/ci.yml?query=branch%3Amain)
[![license: BSD-3-Clause](https://img.shields.io/badge/license-BSD--3--Clause-blue.svg)](https://github.com/CtrlAltDevelop/verdict/blob/main/LICENSE)
[![live demo](https://img.shields.io/badge/demo-live-brightgreen)](https://ctrlaltdev.me/verdict/)
[![Dart](https://img.shields.io/badge/Dart-%5E3.4-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![last commit](https://img.shields.io/github/last-commit/CtrlAltDevelop/verdict/main)](https://github.com/CtrlAltDevelop/verdict/commits/main)

A sealed `Result` type and a structured `Failure` hierarchy for Dart, so
fallible calls return a typed verdict instead of throwing across layer
boundaries.

No code generation, no Flutter dependency, one small dependency
(`equatable`). Works in Flutter apps, server code, CLIs and shared domain
packages alike.

```dart
Future<Result<User>> getUser(String id) =>
    guard(() async => _api.fetchUser(id), mapper);

switch (await getUser('ada')) {
  case Ok(:final value):
    print('welcome, ${value.name}');
  case Err(:final failure):
    log(failure.message);
}
```

## Why

Exceptions do not appear in a function's type, so nothing stops a caller from
forgetting the error path — the compiler certainly will not. `Result<T>` puts
the failure back in the signature, and because both `Result` and `Failure` are
**sealed**, a `switch` over either is exhaustive: add a failure variant and the
analyzer points at every site that must now handle it.

## Install

```yaml
dependencies:
  verdict: ">=2.3.0 <3.0.0"
```

Requires Dart 3.4.0 or newer (Flutter 3.22.0 or newer, if you are on
Flutter). Dependency bounds are ranges rather than carets, so upgrading
`verdict` does not drag the rest of your resolution forward with it. There is
no `flutter` constraint in `pubspec.yaml`, so the package still resolves in
server and CLI projects with no Flutter SDK installed.

## Result

`Result<T>` is either `Ok<T>` carrying a value or `Err<T>` carrying a
`Failure`.

```dart
const result = Ok<int>(2);

result.isOk;                       // true
result.valueOrNull;                // 2
result.failureOrNull;              // null
result.getOrElse(0);               // 2

result.map((n) => n * 2);          // Ok(4)
result.flatMap((n) => Ok('$n'));   // Ok('2')

result.fold(                       // collapse both branches to one value
  onOk: (n) => 'got $n',
  onErr: (f) => f.message,
);
```

Pattern matching is the idiomatic way to consume one:

```dart
switch (result) {
  case Ok(:final value):   // …
  case Err(:final failure): // …
}
```

On the error side, `mapFailure` re-labels a failure, `recover` turns one back
into a value, and `recoverWith` retries into another `Result`:

```dart
final err = Err<int>(failure);

err.mapFailure((f) => f.copyWith(title: 'loadCount'));  // Err(…)
err.recover((f) => 0);                                  // Ok(0)
err.recoverWith((f) => cache.read());                   // Ok(…) or Err(…)
err.getOrElseWith((f) => f.code ?? -1);                 // fallback from f
```

Each of those three has an async counterpart, for when reaching the fallback
is itself a future — which a cache read usually is:

```dart
await err.recoverAsync((f) async => await defaults.load());
await err.recoverWithAsync((f) => cache.read());        // Ok(…) or Err(…)
await err.mapFailureAsync((f) => localise(f));
```

`onOk` / `onErr` run a side effect and hand the result straight back, and
`valueOrThrow` throws a `FailureException` for the rare edge — a test, a
`main` — where a failure genuinely cannot be handled.

`ensure` fails an `Ok` whose value arrived fine but is not usable, without
breaking the chain to write an `if`:

```dart
cart.ensure((c) => c.isNotEmpty, (_) => const CartEmptyFailure());
```

Several results collapse into one with `Result.collect`, which short-circuits
on the first failure, and a nested `Result<Result<T>>` collapses with
`flatten()`:

```dart
Result.collect([Ok(1), Ok(2)]);        // Ok([1, 2])
Result.collect([Ok(1), Err(failure)]); // Err(failure)
```

### Async chaining

Every combinator has an async counterpart (`mapAsync`, `flatMapAsync`,
`recoverAsync`, `recoverWithAsync`, `mapFailureAsync`), and the same names
exist on `Future<Result<T>>` — so a pipeline reads forwards instead of
nesting `await`s:

```dart
final name = await repository
    .getUser(id)                                          // Future<Result<User>>
    .flatMapAsync((user) => repository.getProfile(user.id))
    .map((profile) => profile.displayName)
    .onErr(logger.warn)
    .getOrElse('anonymous');
```

The first failure short-circuits the rest of the chain, untouched.

`Result.collectAsync` is the batch counterpart: every future runs
concurrently, and the values are collected once all of them settle.

```dart
await Result.collectAsync(ids.map(repository.getUser)); // Result<List<User>>
```

For operations whose success carries no payload, use `Result<Unit>` and return
`const Ok(unit)`:

```dart
Future<Result<Unit>> logout() => guard(() async {
  await _session.clear();
  return unit;
}, mapper);
```

### More combinators

```dart
Result.zipWith(getA(), getB(), (a, b) => a + b); // first failure wins
Result.zip4(a, b, c, d);                          // Result<(A, B, C, D)>
result.mapBoth(onOk: (v) => '$v', onErr: (f) => f);
result.mapError((f) => wrap(f));                  // alias of mapFailure

// Re-run a call that returns Err (guardWithRetry retries thrown errors).
await Result.retry(() => repo.getUser(id),
    maxAttempts: 3, retryIf: (f) => f is NetworkFailure);

await Result.guard(() async => api.fetch(), mapper); // same as guard()
Result.unit; // const Ok(unit), no allocation
```

### Timeouts, racing and nullables

```dart
// Give up after a duration: Err(NetworkFailure) by default.
await repo.getUser(id).withTimeout(const Duration(seconds: 5));

// First Ok wins; if all fail, the last failure is returned.
await Result.firstOk([mirrorA.get(id), mirrorB.get(id)]);

// Null becomes a typed failure.
Result.fromNullable(cache[id], () => notFound);
```

### Streams and JSON

```dart
stream.oks;            // Stream<T> of success values
stream.failures;       // Stream<Failure>
await stream.collect(); // Result<List<T>>, stops at the first Err

Failure.fromJson(jsonDecode(body) as Map<String, Object?>); // inverse of toJson
```

### Batches, backoff and throwing APIs

```dart
final (users, failures) = Result.partition(results);  // keep what worked
Result.traverse(['1', '2'], parseInt);                // stops at the first Err
await Result.traverseAsync(ids, repo.getUser, concurrency: 4);
await Result.zipAsync(repo.getUser(id), repo.getCart(id));

await api.fetchUser(id).toResult(mapper);             // Future<Result<User>>
socket.messages.toResults(mapper);                    // errors become Err events

await Result.retry(
  () => repo.getUser(id),
  delayBetweenAttempts: exponentialBackoff(),         // capped, with jitter
  retryIf: (failure) => failure.isRetryable,          // network, 429, 5xx
);
```

### Chaining extras

```dart
result.recoverOn<NetworkFailure>((f) => cached); // only that variant
saveUser(user).flatTap(audit.record);             // keeps the user
await result.onOkAsync(cache.write);              // awaited side effect
await result.onErrAsync(reporter.send);
findUser(id).requireNotNull(() => notFound);      // Result<User?> to Result<User>
```

All of them also work on `Future<Result<T>>`; `flatTapAsync` is the
`flatTap` for an action that returns a future.

### Maps and folds

```dart
Result.collectMap({'age': parseAge(a), 'size': parseSize(s)});
await Result.collectMapAsync({'user': repo.getUser(id)});  // concurrent
Result.foldAll(lines, Cart.empty(), (cart, l) => cart.add(l)); // stops at Err
```

### Sharing in-flight calls

`SingleFlight` gives everyone who asks for the same key the call already
running. It caches nothing: the next request after it settles starts afresh.

```dart
final users = SingleFlight<String, User>();

Future<Result<User>> getUser(String id) =>
    users.run(id, () => repository.getUser(id));
```

### Stream pipelines

```dart
results.mapOk((user) => user.name);          // Stream<Result<String>>
results.flatMapOk(validate);
results.asyncFlatMapOk(repo.getProfile);     // one at a time, in order
final (values, failures) = await results.partition();
```

### Serialising a result

```dart
final text = jsonEncode(result.toMap((user) => user.toJson()));

Result.fromJson(
  jsonDecode(text) as Map<String, Object?>,
  (value) => User.fromJson(value! as Map<String, Object?>),
);
```

## Failure

Five variants, chosen so the UI can pick a different response for each:

| Variant           | Meaning                                    | Typical response          |
| ----------------- | ------------------------------------------ | ------------------------- |
| `ApiFailure`      | Server answered and reported a failure     | Show the server's message |
| `NetworkFailure`  | Server unreachable, timed out, DNS, etc.   | Offer a retry             |
| `AuthFailure`     | No session, or one no longer usable        | Route to sign-in          |
| `CancelledFailure`| User backed out of a flow                  | Return to idle, silently  |
| `UnknownFailure`  | Anything else (parse errors, bugs)         | Generic error copy        |

Each carries `title`, `message`, and optional `referenceId` and `code`, plus
optional `cause` and `stackTrace` diagnostics holding the original error.
Those two are **excluded from equality**, so a failure compares the same
whether or not the error that produced it was kept — tests can match on
failures without reconstructing exceptions. `copyWith` works on any `Failure`
and keeps its variant.

> **`title` is a diagnostic origin, not display copy.** It holds the call site
> that produced the failure (see `failureOrigin`) so logs and bug reports can
> say *where*. Only `ApiFailure.message` is generally fit to show a user
> as-is; for the other variants, pick your own copy from the failure's type:
>
> ```dart
> String describe(Failure failure) => switch (failure) {
>   ApiFailure(:final message) => message,
>   NetworkFailure()  => 'Check your connection and try again.',
>   AuthFailure()     => 'Please sign in again.',
>   CancelledFailure()=> 'Cancelled.',
>   UnknownFailure()  => 'Something went wrong.',
> };
> ```

## Mapping errors

`verdict` deliberately ships **no** mappers for specific SDKs — that is what
keeps it dependency-free and usable anywhere. Instead you implement
`ChainedFailureMapper` per error source and compose them, so each SDK's
imports stay in one small file.

```dart
class HttpFailureMapper implements ChainedFailureMapper {
  const HttpFailureMapper();

  @override
  Failure? tryMap(Object error, [StackTrace? stackTrace]) {
    // Decline anything this mapper does not own; the next one gets a turn.
    if (error is! HttpException) return null;

    final origin = failureOrigin(stackTrace: stackTrace);
    return switch (error) {
      HttpException(isTimeout: true) => NetworkFailure(
        title: origin,
        message: 'The server did not answer in time.',
      ),
      HttpException(status: 401) => AuthFailure(
        title: origin,
        message: 'Session expired.',
      ),
      HttpException(:final status, :final body) => ApiFailure(
        title: origin,
        message: body,
        code: status,
      ),
    };
  }
}

const mapper = CompositeFailureMapper(
  [HttpFailureMapper(), SignInFailureMapper()],
  fallback: DefaultFailureMapper(),
);
```

`CompositeFailureMapper` tries each mapper in order and uses the first that
does not return `null`; `DefaultFailureMapper` is a catch-all that surfaces an
`Exception`'s message as an `UnknownFailure`.

For a one-expression mapping, `TypedFailureMapper` saves the class, and
`onFailure` sees every failure the composite produces:

```dart
final mapper = CompositeFailureMapper(
  [TypedFailureMapper<FormatException>(
    (error, _) => UnknownFailure(title: 'parse', message: error.message),
  )],
  fallback: const DefaultFailureMapper(),
  onFailure: (failure, error, stackTrace) => log(failure.message),
);
```

### HTTP statuses and timeouts

`failureForHttpStatus(status)` maps a status code to a failure (401/403 to
`AuthFailure`, 408/504 to `NetworkFailure`, everything else to `ApiFailure`),
and `TimeoutFailureMapper` turns a `TimeoutException` into a `NetworkFailure`;
add it to a `CompositeFailureMapper` like any other chained mapper.

`FailureExceptionMapper` gives back the failure inside a `FailureException`,
so a `valueOrThrow` inside `guard` keeps its variant. Put it first:

```dart
const mapper = CompositeFailureMapper(
  [FailureExceptionMapper()],
  fallback: DefaultFailureMapper(),
);
```

### guard

`guard` is the one place a repository needs a `try`/`catch`:

```dart
Future<Result<User>> getUser(String id) =>
    guard(() async => (await _api.fetchUser(id)).toDomain(), mapper);
```

`guardSync` is the synchronous counterpart. The mapper is optional and
defaults to `DefaultFailureMapper` — fine for a script, but pass your own
anywhere the caller must tell a timeout apart from an expired session.

`guardWithRetry` retries a flaky call first. Give it a `retryIf` whenever the
call can also fail in ways no retry will fix — a rejected password, a 404 —
so those fail immediately instead of sleeping through every attempt:

```dart
guardWithRetry(
  () => _api.fetchUser(id),
  mapper,
  3,
  (attempt) => Duration(milliseconds: 200 * attempt),
  (error) => error is SocketException,
);
```

### failureOrigin

Returns a best-effort name of the call site, for use as `Failure.title`:

```dart
NetworkFailure(title: failureOrigin(stackTrace: stackTrace), message: '…');
```

**Pass the error's own `stackTrace` whenever you have one.** It names where
the error was *thrown*; without it the function falls back to
`StackTrace.current`, which inside a mapper is where the error was *caught* —
by that point the throwing frame has already unwound.

Use `skipFiles` for your own helper files whose frames would otherwise shadow
the real origin. Closures are reported as `caller.<anonymous closure>`, so
call it from a named method when you want a precise label. It parses a stack
trace, so keep it on error paths only.

## Example

[`example/verdict_example.dart`](example/verdict_example.dart) walks a
repository through every failure path. It runs in the browser at
**[ctrlaltdev.me/verdict](https://ctrlaltdev.me/verdict/)** —
the same file, compiled with `dart compile js`, with a button per id so you
can see which `Failure` each error maps to.

Locally:

```sh
dart run example/verdict_example.dart
```

## With BLoC

[`verdict_bloc`](https://pub.dev/packages/verdict_bloc) applies the same ideas
to Flutter: a base state that keeps the last-known good data through transient
error and success states, plus a ready-made paginated list bloc.

It is a **standalone** package, not a companion — it carries its own copy of
these types rather than depending on this one, so a Flutter app needs only
that package. The trade-off is that the two `Failure` types are unrelated: a
`Failure` from one will not satisfy an API expecting the other, and a file
importing both needs a prefix. Use this package for pure-Dart layers and
`verdict_bloc` for Flutter ones, rather than mixing them in a single layer.

## License

BSD-3-Clause — see [LICENSE](LICENSE).
