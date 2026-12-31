/// How much a test whose length is the point runs.
///
/// Set with `--dart-define=TYPEWRITER_CASES=short|full`. Runs while someone
/// works and before a merge are short, and the night is full.
enum Cases {
  short,
  full;

  /// What this run asks for, which is [short] when it says nothing.
  static final Cases now = parse(_asked);

  static const _asked = String.fromEnvironment(
    "TYPEWRITER_CASES",
    defaultValue: "short",
  );

  /// The cases called [name]. An unknown name fails, since a night that asks
  /// wrongly would otherwise only prove the short form.
  static Cases parse(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(
        name,
        "TYPEWRITER_CASES",
        "is not short or full",
      ));

  /// At most [short] of [all] in a short run, two or more, spread evenly from
  /// the first to the last, and all of them in a full one.
  List<T> of<T>(List<T> all, {required int short}) =>
      this == full || all.length <= short
      ? all
      : [
          for (var index = 0; index < short; index++)
            all[index * (all.length - 1) ~/ (short - 1)],
        ];
}
