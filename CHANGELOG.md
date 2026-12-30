## 2.6.0 - 2026-12-30

- Added `recoverOn`, `flatTap`, `flatTapAsync`, `onOkAsync` and `onErrAsync`,
  on `Result` and `Future<Result>`.
- Added `requireNotNull`, turning an `Ok` holding `null` into an `Err`, on
  `Result` and `Future<Result>`.
- Added `Result.collectMap`, `Result.collectMapAsync` and `Result.foldAll`.
- Added `SingleFlight`, sharing one in-flight call per key.
- Added `mapOk`, `flatMapOk`, `asyncFlatMapOk` and `partition` on
  `Stream<Result>`.
- Added `Result.toMap` and `Result.fromJson`.
- Added `copyWith` on `Failure` itself, keeping the variant.
- Added `FailureExceptionMapper`.
- Performance: `Stream<Result>.oks` and `failures` no longer use `async*`
  (about 3.5x faster in an AOT benchmark of synchronous sources).
- Fixed: cancelling `oks` or `failures` left the source subscribed until its
  next matching event, for ever if none came.
- Fixed: `oks` and `failures` turned a broadcast stream into a
  single-subscription one.
- **Behaviour change:** a stream error no longer ends `oks` or `failures`; it
  is passed on and later events still arrive, as with `toResults`.
- Fixed: `Failure.fromJson` threw a `TypeError` for a `code` decoded as a
  double, such as `500.0`.
- Fixed: `Failure.toString` printed renamed types in minified web builds.
- Fixed: `exponentialBackoff` accepted a `NaN` jitter and threw only when
  the delay was first computed.
- Fixed: the README's `copyWith` example on a `Failure` did not compile.

## 2.5.1

No change to the package's API or behaviour.

- Search engines: canonical URL, clearer title and description on the published web page.
- CI: updated the GitHub Actions versions used by the workflows.

## 2.5.0

- Lowered the SDK floor to Dart 3.4.0.
- Added `Result.partition`, `Result.traverse`, `Result.traverseAsync` (with a
  concurrency limit) and `Result.zipAsync`.
- Added `Future<T>.toResult` and `Stream<T>.toResults`.
- Added `TypedFailureMapper` and `CompositeFailureMapper.onFailure`.
- Added `exponentialBackoff` (with jitter) and `Failure.isRetryable`.
- Fixed: a `firstOk` attempt that threw after the race was decided raised an
  uncaught `StateError`.
- Fixed: `withTimeout` threw a `TypeError` on a `Future<Ok<T>>`.
- Fixed: minified web builds wrote renamed types in `toJson`, so `fromJson`
  returned an `UnknownFailure`.
- Fixed: `failureOrigin` returned `Unknown Location` for web stack traces.
  Minified builds now yield minified names there.
- **Behaviour change:** `Ok` and `Err` equality now ignores the type argument
  in both directions (`Ok<int>(1) == Ok<num>(1)` was true one way round only),
  and their `hashCode`s match.

## 2.4.0

- Added `Result.zipWith` and `Result.zip4`, combining results without an
  intermediate record where one is not needed.
- Added `Result.retry`, re-running a call that *returns* an `Err` (where
  `guardWithRetry` retries calls that throw), with `retryIf` and a delay.
- Added `mapBoth` and `mapError` (an alias of `mapFailure`) on `Result`.
- Added `Result.guard` and `Result.guardSync`, delegating to the top-level
  functions.
- Added `failureForHttpStatus` (401/403 to `AuthFailure`, 408/504 to
  `NetworkFailure`, the rest to `ApiFailure`) and `TimeoutFailureMapper`.
- Added the const `Result.unit`, a shared `Ok(unit)` that allocates nothing.
- Added `Failure.fromJson`, the inverse of `toJson`; an unknown `type` yields
  an `UnknownFailure`. `cause` and `stackTrace` are not serialised.
- Added `Result.fromNullable`, turning a null into a lazily built `Err`.
- Added `Future<Result<T>>.withTimeout`, yielding a `NetworkFailure` (or your
  own failure) when the call is too slow.
- Added `Result.firstOk`, racing result futures for the first `Ok`.
- Added `Stream<Result<T>>` helpers `oks`, `failures` and `collect`.
- Backward compatible: no existing API changed.

## 2.3.2

- Licensed under BSD-3-Clause. Requires a newer Dart SDK; dependencies upgraded. No change to the public API.

## 2.3.1

- No change to the public API. The README now links the live example at
  ctrlaltdevelop.github.io/verdict from under the opening code sample, rather
  than only from a badge and a section at the foot of the page. Documentation
  reaches pub.dev only with a release, hence the version.

## 2.3.0

**Relicensed from MIT to AGPL-3.0-only.** The API is unchanged, but the terms
are not: upgrading into this version moves a project from a permissive licence
to a copyleft one. Staying on 2.2.1 keeps the MIT terms.

- Added `Result.ensure`, failing an `Ok` whose value does not satisfy a
  predicate — for a value that arrived successfully but is not usable.
- Added `Result.collectAsync`, awaiting a batch of `Future<Result<T>>`
  concurrently and collecting them, where chaining `flatMapAsync` would run
  them one after another.
- Added a `retryIf` predicate to `guardWithRetry`, so errors no retry will
  fix fail on the first attempt instead of sleeping through every one.
- Filled the gaps in the `Future<Result<T>>` extension: `ensure`, `tap`,
  `valueOrThrow`, `isOk` and `isErr` now exist there too.
- Added `recoverAsync`, `recoverWithAsync` and `mapFailureAsync`, on both
  `Result<T>` and `Future<Result<T>>`. The failure-side combinators were the
  only ones with no async counterpart, yet the fallback they exist for — a
  cache read, a reload, a lookup to localise a message — is usually a future.
- Fixed `DefaultFailureMapper` mangling the message of every named exception
  in `dart:core`. It stripped `'Exception: '` with `replaceFirst`, which
  matches anywhere in the string, so `FormatException: bad input` came out as
  `Formatbad input`. The prefix is now anchored at the start and covers the
  class name, so `FormatException('bad input')` yields `bad input` — the same
  treatment `Exception('boom')` already got.
- Performance: `Result.zip3` matches all three results in one switch instead
  of nesting `zip(zip(a, b), c)` and unpacking it through a closure, which
  built two throwaway results and a throwaway record on every call. Measured
  ~30% faster when every result is an `Ok`, ~59% when the first is an `Err`.
- Performance: `failureOrigin` no longer rebuilds its regular expressions on
  every call, and walks the stack trace line by line instead of splitting the
  whole thing into a list to read one frame from it.
- Performance: the `Future<Result<T>>` combinators are now `then`-based
  rather than `async`, dropping an async body per link in a chain, and
  `isOk` / `isErr` are constants on `Ok` and `Err` instead of type tests.
- The example now runs in the browser: `example/web` compiles
  `example/verdict_example.dart` with `dart compile js`, and a `Pages`
  workflow deploys it to ctrlaltdevelop.github.io/verdict. The published
  package is untouched by it — no new pubspec, dependency or Flutter.

## 2.2.1

- No change to the public API. `lib/src/result.dart` and two test files
  weren't `dart format`-clean, which cost pana its static-analysis points
  on 2.2.0; this release is the formatted, full-score equivalent.

## 2.2.0

- Added `Result.collectFailuresIndexed`, keying each failure by its position
  in the batch — for reporting which field or row a failure belongs to.
- Added `Result.zip` and `Result.zip3`, combining two or three independent
  results into a record, both/all evaluated regardless of order.
- Added `Result.tap`, running a side effect on either branch without writing
  it twice via `onOk` and `onErr`.
- Added `Failure.toMap()` / `Failure.toJson()`, a JSON-safe map of a
  failure's displayable fields for logging or an error response —
  deliberately excluding `cause` and `stackTrace`.
- Added `guardWithRetry`, the retrying counterpart to `guard`, for a flaky
  call worth a second try before mapping the last error.

## 2.1.0

- Added `Result.collectFailures`, the complement to `Result.collect`: gathers
  every `Failure` in a list of results instead of stopping at the first one,
  for validating a batch where every problem should be shown at once.
- Added a `publish.yml` workflow: pushing a `vX.Y.Z` tag on `main` verifies
  the tag matches `pubspec.yaml` and has a `CHANGELOG.md` entry, then
  publishes to pub.dev via OIDC (no stored token).

## 2.0.0

- No change to the published code. CI moved to the shared reusable workflow in
  CtrlAltDevelop/ci-workflows: formatting, `analyze --fatal-infos`, the tests,
  the example, a changelog entry per version, and a pana score with no points
  lost — the same gate across every package here.
- **The SDK floor moves to Dart 3.12.0 / Flutter 3.44.0**, from Dart 3.0.0 /
  Flutter 3.10.0. This is the floor every package here is gated on rather than
  something the code needs — sealed classes and pattern matching are all it
  uses.
- Dependency bounds are explicit ranges rather than carets — a floor that
  resolves on the supported SDK, the next major as the ceiling — so a consumer
  already on an older version in the same major is not forced to move.
- The README carries the pub, pub points, CI and licence badges the other
  packages here carry.

## 1.1.0

Additive only — nothing in 1.0.0 changed shape, so the upgrade is a version
bump.

- Lowered the minimum Dart SDK to `>=3.0.0 <4.0.0`. 1.0.0 required `^3.13.0`,
  but nothing in the package uses a language feature newer than Dart 3.0's
  sealed classes and pattern matching, so the bound was far stricter than the
  code needed. Widening it is not breaking: every 1.0.0 consumer still
  resolves.
- Floated the dependency bounds — `equatable: '>=2.0.0 <3.0.0'` — so
  upgrading `verdict` no longer forces the rest of a resolution forward.

- `Result` gained `mapFailure`, `recover`, `recoverWith`, `getOrElseWith`,
  `valueOrThrow`, the `onOk` / `onErr` side-effect taps, the `mapAsync` /
  `flatMapAsync` async counterparts, and the `Result.ok` / `Result.err`
  constructors.
- `Result.collect` turns an `Iterable<Result<T>>` into a `Result<List<T>>`,
  short-circuiting on the first failure.
- `flatten()` collapses a nested `Result<Result<T>>`.
- A `FutureResult` extension mirrors the whole surface on
  `Future<Result<T>>`, so an async pipeline chains forwards instead of
  nesting `await`s.
- `FailureException` carries a `Failure` across a throwing boundary; it is
  what `valueOrThrow` throws.
- `Failure` gained optional `cause` and `stackTrace` diagnostics, and every
  variant gained `copyWith`. Both new fields are **excluded from equality**,
  so failures compare the same whether or not the original error was kept.
- `DefaultFailureMapper` now records the error and its trace as `cause` and
  `stackTrace`.
- The `mapper` argument of `guard` / `guardSync` is now optional and defaults
  to `DefaultFailureMapper`.

## 1.0.0

First stable release. The API is unchanged from 0.1.0 and is now covered by
semantic versioning: no breaking change to `Result`, `Failure`, the mappers,
`guard` or `failureOrigin` will land outside a 2.0.0.

- **Breaking:** raised the minimum Dart SDK to `^3.13.0`, the version Flutter
  3.47.0 ships. Stay on 0.1.0 if you need Dart 3.6–3.12.

## 0.1.0

Initial release.

- `Result<T>` — a sealed type that is either `Ok<T>` or `Err<T>`, with
  `map`, `flatMap`, `fold`, `getOrElse`, `valueOrNull` and `failureOrNull`.
- `Unit` / `unit` for operations whose success carries no payload.
- `Failure` — a sealed hierarchy of `ApiFailure`, `NetworkFailure`,
  `AuthFailure`, `CancelledFailure` and `UnknownFailure`, each carrying
  `title`, `message` and optional `referenceId` and `code`.
- `FailureMapper` / `ChainedFailureMapper` / `CompositeFailureMapper` /
  `DefaultFailureMapper` for turning SDK-specific errors into `Failure`s
  without the package itself depending on any SDK.
- `guard` and `guardSync` to convert a throwing body into a `Result`.
- `failureOrigin` to label a failure with the call site that produced it.
