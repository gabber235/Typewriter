/// A failure with a message written for the person who runs into it.
abstract interface class ToldFailure implements Exception {
  const factory ToldFailure(String message) = _Told;

  String get message;
}

/// A [ToldFailure] with more for us than for the person.
abstract interface class DetailedFailure implements ToldFailure {
  /// What the support details say about it. Only identifiers and fixed words,
  /// never the text of an error, because that can hold anything.
  List<String> get details;
}

final class _Told implements ToldFailure {
  const _Told(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}
