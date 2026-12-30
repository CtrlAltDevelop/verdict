import 'result.dart';

/// JSON-safe form of a whole result, for a cache or an isolate boundary.
extension ResultSerialization<T> on Result<T> {
  /// `{'ok': encode(value)}` or `{'error': failure.toMap()}`.
  ///
  /// The inverse is [Result.fromJson]:
  ///
  /// ```dart
  /// final text = jsonEncode(result.toMap((user) => user.toJson()));
  /// ```
  Map<String, Object?> toMap(Object? Function(T value) encode) =>
      switch (this) {
        Ok(:final value) => {'ok': encode(value)},
        Err(:final failure) => {'error': failure.toMap()},
      };
}
