import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Where a configuration counts.
extension ConfigurationScopeOf on skir.AuthoringRecord {
  /// What this configuration belongs to alone.
  skir.ResourceId? get managedTarget =>
      authoredField("scope")
          ?.authoredField("target")
          ?.authoredLink
          ?.target
          .resource;

  /// What this configuration was chosen for.
  List<skir.ResourceId> get chosenTargets => [
    for (final item
        in authoredField("scope")?.authoredField("targets")?.authoredItems ??
            const <skir.ListItem>[])
      ?item.value.authoredLink?.target.resource,
  ];
}

/// What a resource itself has of one kind of configuration. Taking that away
/// leaves what it gets from around it.
@immutable
final class ConfigurationUse {
  const ConfigurationUse._({required this.values, required this.chosen});

  factory ConfigurationUse.of(
    AuthoringDocument document, {
    required skir.ResourceId subject,
    required skir.InspectorSection section,
  }) {
    final local = section.local == subject ? null : section.local;
    final own = local == null ? null : document.resource(local);
    final chosen = [
      for (final source in section.sources)
        if (document.resource(source)?.chosenTargets case final targets?
            when targets.contains(subject))
          (name: document.nameOf(source), others: targets.toSet().length - 1),
    ];
    return ConfigurationUse._(
      values: switch (own?.authoredField("values")?.authoredPayload) {
        skir.DataValue_recordWrapper(:final value) => value.fields.length,
        _ => 0,
      },
      chosen: chosen,
    );
  }

  /// How many values are set for it alone.
  final int values;

  /// The configurations that were chosen for it, with how many others use each.
  /// One that nothing else uses is deleted with it.
  final List<({String name, int others})> chosen;

  bool get isEmpty => values == 0 && chosen.isEmpty;

  /// What taking it away leads to.
  String get outcome => [
    if (values == 1)
      "Deletes the value set here."
    else if (values > 1)
      "Deletes the $values values set here.",
    for (final (:name, :others) in chosen)
      switch (others) {
        0 => "Nothing else uses $name, so it is deleted too.",
        1 => "$name stays for 1 other.",
        _ => "$name stays for $others others.",
      },
    "You can undo this.",
  ].join(" ");
}
