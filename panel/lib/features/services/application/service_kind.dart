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

  /// What it is, in one line.
  String get meaning => switch (this) {
    host => "The machine or server program that realms and engines run on.",
    realm => "Keeps your books, and sends what you publish to its engines.",
    engine => "The part your players are on, such as a Paper server.",
    other =>
      "A program that connects to your organization, such as a "
          "Discord bot.",
  };

  /// One thing worth knowing about it.
  String get detail => switch (this) {
    host =>
      "It keeps them up to date by itself. Only the Typewriter jar is "
          "yours to update.",
    realm => "It also remembers what your players did, on your own hardware.",
    engine => "It plays what you publish, and gets that from one realm.",
    other =>
      "Or an MCP server, which lets an AI assistant work with your "
          "organization.",
  };

  /// Tells somebody who never heard the word what it is and what it does.
  String get explanation => "$meaning $detail";
}
