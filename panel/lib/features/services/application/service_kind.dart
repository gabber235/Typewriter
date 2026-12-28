import "package:typewriter_panel/typewriter_panel.dart";

/// What a service is, wherever the panel shows or explains one.
enum ServiceKind {
  host,
  realm,
  engine,
  other;

  String get label => switch (this) {
    host => "Host",
    realm => "Realm",
    engine => "Engine",
    other => "Other",
  };

  IconData get icon => switch (this) {
    host => Icons.dns_rounded,
    realm => Icons.auto_stories_rounded,
    engine => Icons.play_arrow_rounded,
    other => Icons.extension_rounded,
  };

  Color get color => switch (this) {
    host => standaloneServiceColor,
    realm => realmServiceRoleColor,
    engine => engineServiceRoleColor,
    other => customServiceRoleColor,
  };

  /// Tells somebody who never heard the word what it is and what it does.
  String get explanation => switch (this) {
    host =>
      "A server of yours that has Typewriter. It can run a realm, an engine "
          "or both. All of that updates by itself, only the Typewriter .jar "
          "on the server does not.",
    realm =>
      "Keeps your content and what your players did, on your own hardware. "
          "It keeps all of its engines the same.",
    engine =>
      "Plays the content you publish for your players. It gets that from one "
          "realm.",
    other =>
      "A program that connects to your organization and runs no realm or "
          "engine, such as a bot.",
  };
}
