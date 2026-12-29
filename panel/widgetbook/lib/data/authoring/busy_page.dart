import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// The resource the example Realm shows as [name], such as `Book: Market days`.
skir.ResourceId exampleResource(String name) =>
    ExampleRealm.named.firstWhere((it) => it.$1.endsWith(name)).$2;

/// The page "Arrival at the quay" of the example Realm.
final arrivalPage = exampleResource(": Arrival at the quay");

/// The example Realm with [count] entries on the [arrivalPage]: talks of the
/// people of the harbour. Each begins with an event, tells something, and goes
/// one of a few ways that come together again. Some talks lead to another.
AuthoringDocument busyPage(int count) {
  final talks = _Talks(AuthoringEdit.fromDocument(ExampleRealm.document))
    ..write(count);
  return talks.edit.toDocument();
}

final class _Talks {
  _Talks(this.edit);

  AuthoringEdit edit;
  int _written = 0;
  final _added = <skir.ResourceId>[];

  static final _event = exampleResource(": steps_ashore");
  static final _message = exampleResource(": calm_sea");
  static final _gate = exampleResource(": weather");

  static const _people = [
    "harbour_master",
    "fishmonger",
    "lamp_keeper",
    "net_mender",
    "smuggler",
    "ferryman",
    "innkeeper",
    "cartographer",
  ];
  static const _moments = ["morning", "storm", "market", "night", "feast"];
  static const _lines = [
    "You look like you came a long way.",
    "Mind the third plank, it gives way.",
    "Nobody has lit that lamp since spring.",
    "I would not sail out tonight if I were you.",
    "Bring me the logbook and we will talk about a price, and only then.",
    "Have you seen my brother? He left with the last tide.",
    "The market opens when the bell rings twice.",
  ];

  void write(int count) {
    // What stood there makes place, so every page has exactly its number.
    for (final id
        in edit.toDocument().relations.ownedBy(arrivalPage).toList()) {
      if (count > 6) continue;
      if (_keptOf(count).contains(id)) continue;
      edit.delete(id);
    }
    if (count <= 6) return;
    var talk = 0;
    _written = 6;
    skir.ResourceId? before;
    while (_written < count) {
      before = _talk(talk++, count, before);
      // An edit remembers all it read, so one for everything would be slow.
      edit = AuthoringEdit.fromDocument(edit.toDocument());
    }
    edit.linkDropped(
      skir.ValueLocation(
        resource: arrivalPage,
        path: editorRootPath.field("elements"),
      ),
      _added,
    );
  }

  /// The first [count] entries of the page as it is in the example.
  static List<skir.ResourceId> _keptOf(int count) => [
    _event,
    exampleResource(": welcome"),
    _gate,
    _message,
    exampleResource(": storm_warning"),
    exampleResource(": ask_about_the_light"),
  ].take(count).toList();

  skir.ResourceId _talk(int number, int count, skir.ResourceId? before) {
    final person = _people[number % _people.length];
    final moment = _moments[number ~/ _people.length % _moments.length];
    // Three talks stand next to each other, then the next row begins.
    final x = number % 3 * 28;
    final y = 8 + number ~/ 3 * 8;
    skir.ResourceId? add(
      skir.ResourceId template,
      String name,
      int dx,
      int dy, {
      List<skir.ResourceId?> after = const [],
      String? line,
    }) {
      if (_written >= count) return null;
      _written++;
      final id = skir.ResourceId(value: "entry:busy_$_written");
      edit.create(id, blankOf(template));
      _added.add(id);
      skir.ValueLocation at(String field) =>
          skir.ValueLocation(resource: id, path: editorRootPath.field(field));
      edit
        ..set(at("name"), skir.DataValue.wrapStringValue(name))
        ..moveGraphPlacement(id, x + dx, y + dy);
      if (line != null) {
        edit.set(
          skir.ValueLocation(
            resource: id,
            path: editorRootPath.field("message").field("value"),
          ),
          skir.DataValue.wrapStringValue(line),
        );
      }
      for (final source in after.nonNulls) {
        final outlet = edit.toDocument().linkOutletsOf(source).first;
        edit.linkThrough(source, outlet, id);
      }
      return id;
    }

    String line(int offset) => _lines[(number + offset) % _lines.length];
    final start = add(_event, "${person}_$moment", 0, 2);
    final greeting = add(
      _message,
      "${person}_greets",
      5,
      2,
      after: [start],
      line: line(0),
    );
    final gate = add(_gate, "${person}_mood", 10, 2, after: [greeting]);
    final ways = [
      for (var way = 0; way < 2 + number % 2; way++)
        add(
          _message,
          "${person}_${["kind", "gruff", "busy"][way]}",
          15,
          way * 2,
          after: [gate],
          line: line(way + 1),
        ),
    ];
    if (gate != null) _weigh(gate, [3, 1, 2]);
    add(_message, "${person}_farewell", 20, 2, after: ways, line: line(4));
    if (before != null && start != null && number % 4 == 3) {
      final outlet = edit.toDocument().linkOutletsOf(before).firstOrNull;
      if (outlet != null && greeting != null) {
        edit.linkThrough(before, outlet, greeting);
      }
    }
    return greeting ?? start ?? _event;
  }

  void _weigh(skir.ResourceId gate, List<int> weights) {
    final path = editorRootPath.field("links");
    final ways = switch (edit.resource(gate)!.readAt(path)) {
      PortablePathValue(:final value) => value.authoredItems,
      _ => null,
    };
    for (final (index, way) in (ways ?? const <skir.ListItem>[]).indexed) {
      edit.set(
        skir.ValueLocation(
          resource: gate,
          path: skir.ValuePath(
            segments: [
              ...path.segments,
              skir.PathSegment.createItem(id: way.id),
              skir.PathSegment.createField(name: "weight"),
            ],
          ),
        ),
        skir.DataValue.wrapInteger("${weights[index]}"),
      );
    }
  }
}

/// The record of [template] without its page and where it leads.
skir.AuthoringRecord blankOf(skir.ResourceId template) {
  final document = ExampleRealm.document;
  final record = document.resource(template)!;
  final types = {
    for (final field in document.catalog.fields(record.configuration))
      field.template.key: field.type,
  };
  final links = {
    "page",
    for (final outlet in document.linkOutletsOf(template)) outlet.name,
  };
  return skir.AuthoringRecord(
    types: record.types,
    configuration: record.configuration,
    fields: [
      for (final field in record.fields)
        if (links.contains(field.name))
          skir.FieldValue(
            name: field.name,
            value: document.defaultValue(types[field.name]),
          )
        else
          field,
    ],
  );
}
