import "package:typewriter_panel/typewriter_panel.dart";

/// Whether [error] says the reader may not see what it asked for.
///
/// What such a reader was shown before must go as well. Any other failure says
/// nothing about access, so earlier results may stay.
bool isAccessRefusal(Object error) => switch (error) {
  NatsClientException(
    kind: NatsFailureKind.permission || NatsFailureKind.authentication,
  ) ||
  ApiException(code: 401 || 403) => true,
  _ => false,
};
