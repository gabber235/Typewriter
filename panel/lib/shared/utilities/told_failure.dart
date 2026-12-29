import "package:typewriter_panel/typewriter_panel.dart";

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

/// Asks the panel to copy what a person can send us about a problem, with these
/// [details] of it first. The shell around every page answers it.
class CopySupportDetailsIntent extends Intent {
  const CopySupportDetailsIntent(this.details);

  final List<String> details;
}

final class _Told implements ToldFailure {
  const _Told(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}
