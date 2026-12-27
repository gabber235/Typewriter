/// A failure with a message written for the person who runs into it.
abstract interface class ToldFailure implements Exception {
  const factory ToldFailure(String message) = _Told;

  String get message;
}

final class _Told implements ToldFailure {
  const _Told(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}
