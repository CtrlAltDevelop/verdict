import 'failure.dart';
import 'result.dart';

/// The [Result] combinators, applied to each event of a stream.
///
/// A broadcast stream stays broadcast.
extension StreamResultChaining<T> on Stream<Result<T>> {
  /// Applies [Result.map] to each event.
  Stream<Result<R>> mapOk<R>(R Function(T value) transform) =>
      map((result) => result.map(transform));

  /// Applies [Result.flatMap] to each event.
  Stream<Result<R>> flatMapOk<R>(Result<R> Function(T value) transform) =>
      map((result) => result.flatMap(transform));

  /// Applies [Result.flatMapAsync] to each event, one at a time and in order.
  Stream<Result<R>> asyncFlatMapOk<R>(
    Future<Result<R>> Function(T value) transform,
  ) =>
      asyncMap((result) => result.flatMapAsync(transform));

  /// Drains the stream into its values and failures, like [Result.partition].
  Future<(List<T>, List<Failure>)> partition() async =>
      Result.partition(await toList());
}
