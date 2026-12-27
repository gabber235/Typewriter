/// A failure with a message written for the person who runs into it.
abstract interface class ToldFailure implements Exception {
  String get message;
}
