import "dart:convert";

/// Validates caller supplied values before generated routes place them in a
/// NATS subject.
///
/// A token that contained whitespace, the `.` separator, a `*` or `>` wildcard
/// or template braces could split a subject or widen a subscription, so every
/// identity a route subject captures passes through [transportIdentity] first.
extension TransportSegment on String {
  static final _identity = RegExp(r"^[^\s.*>{}]+$");
  static final _session = RegExp(r"^[a-f0-9]{32}$");

  /// Whether this value can be one identity token of a subject.
  bool get isTransportIdentity => _identity.hasMatch(this);

  /// This value as a subject identity token.
  ///
  /// Throws an [ArgumentError] when it is not [isTransportIdentity].
  String get transportIdentity {
    if (!isTransportIdentity) {
      throw ArgumentError.value(this, "identity", "Invalid identity segment");
    }
    return this;
  }

  /// Encodes a free route value as the canonical UTF-8 base64url subject token.
  String get transportValue {
    if (isEmpty) {
      throw ArgumentError.value(
        this,
        "value",
        "A subject parameter cannot be empty",
      );
    }
    final bytes = utf8.encode(this);
    if (utf8.decode(bytes) != this) {
      throw ArgumentError.value(
        this,
        "value",
        "Invalid Unicode subject parameter",
      );
    }
    return "v${base64Url.encode(bytes).replaceAll("=", "")}";
  }

  /// This value as the 32 lowercase hexadecimal connection session of a
  /// persistent consumer name.
  String get transportSession {
    if (!_session.hasMatch(this)) {
      throw ArgumentError.value(
        this,
        "connectionSession",
        "Invalid connection session",
      );
    }
    return this;
  }
}
