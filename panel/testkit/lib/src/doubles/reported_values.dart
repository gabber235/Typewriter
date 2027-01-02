import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// What the two game servers of a Realm double have of each kind a person can
/// choose from: how it is written, what it is, and which of them lack it.
const _onServers = <String, List<(String, Object, Set<String>)>>{
  "engine": [
    ("Lobby", {"id": "engine:lobby"}, {}),
    ("Dungeons", {"id": "engine:dungeons"}, {}),
  ],
  "world": [
    ("overworld", "minecraft:overworld", {}),
    ("the_nether", "minecraft:the_nether", {"Lobby"}),
    ("the_end", "minecraft:the_end", {"Lobby"}),
    ("harbour", "typewriter:harbour", {"Dungeons"}),
  ],
  "itemtype": [
    ("bread", "minecraft:bread", {}),
    ("compass", "minecraft:compass", {}),
    ("diamond_sword", "minecraft:diamond_sword", {}),
    ("lantern", "minecraft:lantern", {}),
    ("potion", "minecraft:potion", {}),
  ],
  "blocktype": [
    ("barrel", "minecraft:barrel", {}),
    ("lantern", "minecraft:lantern", {}),
    ("oak_door", "minecraft:oak_door", {}),
    ("stone", "minecraft:stone", {}),
  ],
  "textformat": [("MiniMessage", "MiniMessage", {})],
};

extension ReportedValues on CheckedEditorCatalog {
  /// What the servers say when a person asks for [source] with [text].
  skir.ReadCollectionResponse reportedValues(
    skir.ReportedCollection source,
    String text,
    skir.CollectionReadRange range,
  ) {
    final type = skir.TypeUse.wrapNamed(
      skir.NamedTypeUse(definition: source.type, arguments: const []),
    );
    final kind = typeDefinitionName(source.type)
        .toLowerCase()
        .replaceAll(" ", "");
    final values = _onServers[kind] ?? const [];
    final rows = [
      for (final (label, given, lacking) in values)
        if (label.toLowerCase().contains(text.toLowerCase()))
          if (example(type, given) case final key
              when source.only?.contains(key) ?? true)
            skir.ReportedRow(
              key: key,
              label: label,
              servers: kind == "engine"
                  ? const []
                  : [
                      for (final server in const ["Lobby", "Dungeons"])
                        reportedOn(
                          server,
                          says: lacking.contains(server)
                              ? skir.ServerFact.missing
                              : null,
                        ),
                    ],
              refusal: null,
            ),
    ];
    return skir.ReadCollectionResponse.createReported(
      rows: rows.skip(range.from).take(range.limit),
      total: rows.length,
      guidance: values.isEmpty ? "No server lists these yet." : null,
    );
  }
}
