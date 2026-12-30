import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_workspace/data/authoring/showcase.dart";

/// A realm after weeks of work: four books with hundreds of dialogues, tasks
/// and characters on their pages, of which most are not what the players have.
final largeRealm = _LargeRealm();

final class _LargeRealm {
  _LargeRealm() {
    for (final (index, page) in _pages.indexed) {
      for (var item = 0; item < 14; item++) {
        _addTo(page, index * 14 + item);
      }
    }
    _add(
      skir.ResourceId(value: "dialogue:harbour_master"),
      _pages.first.pageId,
      _Kind.dialogue,
      before: _longTalk(before: true),
      now: _longTalk(before: false),
    );
  }

  final _entries = <skir.ResourceId, skir.AuthoringResource>{};
  final _links = <skir.LinkProjection>[];
  final changes = <skir.PublicationChange>[];

  /// The realm as it is now.
  late final AuthoringDocument document = () {
    final base = realmDocument(books: _books, pages: _pages);
    final snapshot = base.catalog.snapshot;
    final page = snapshot.resourceDisplays.firstWhere(
      (it) => switch (it.target) {
        skir.ResourceMatch_definitionWrapper(:final value) =>
          value == libraryType("page"),
        _ => false,
      },
    );
    final catalog = snapshot.toMutable()
      ..types = [
        ...snapshot.types,
        _recordType(_position, {
          for (final axis in ["x", "y", "z"]) axis: _integer,
        }),
        _recordType(_spokenLine, {
          "text": _string,
          "pause": _integer,
          "sound": _string,
        }),
        publishedType(
          _spokenLines,
          representation: skir.RepresentationTemplate.createSequence(
            item: _template(_spokenLine),
            kind: skir.CollectionKind.list,
          ),
        ),
        for (final kind in _Kind.values) ...[
          publishedType(
            kind.pageLink,
            representation: skir.RepresentationTemplate.createLink(
              endpoint: kind.onPage,
              target: skir.ResourceMatchTemplate.wrapType(
                _template(libraryType("page")),
              ),
            ),
          ),
          _recordType(
            kind.type,
            {...kind.fields, "page": _template(kind.pageLink)},
            display: skir.TypeDisplay(
              name: kind.name,
              description: "",
              icon: skir.Icon.wrapIconify(kind.icon),
              color: skir.Color(argb: 0xFF3F51B5),
            ),
          ),
        ],
      ]
      ..resourceDisplays = [
        // They are named by their name, as a page is.
        for (final kind in _Kind.values)
          skir.ResourceDisplayFormulas(
            target: skir.ResourceMatch.wrapDefinition(kind.type),
            label: page.label,
            accent: page.accent,
            icon: page.icon,
          ),
        ...snapshot.resourceDisplays,
      ]
      ..relations = [
        ...snapshot.relations,
        for (final kind in _Kind.values)
          testOwnershipRelation(
            kind.relation.value,
            owner: libraryType("page"),
            member: kind.type,
          ),
      ]
      ..endpointBindings = [
        ...snapshot.endpointBindings,
        for (final kind in _Kind.values)
          skir.EndpointBindingTemplate(
            endpoint: kind.onPage,
            containingResource: _namedTemplate(kind.type),
            valueOwner: kind.type,
            relativePath: skir.RelativeFieldPattern(
              segments: [skir.FieldPatternSegment.createField(name: "page")],
            ),
            target: skir.ResourceMatchTemplate.wrapType(
              _template(libraryType("page")),
            ),
            containsCollection: false,
          ),
      ];
    return base.copyWith(
      catalog: CheckedEditorCatalog(catalog.toFrozen()),
      entries: {...base.entries, ..._entries},
      links: [...base.links, ..._links],
    );
  }();

  void _addTo(Page page, int number) {
    final kind = _Kind.values[number % _Kind.values.length];
    final id = skir.ResourceId(value: "${kind.name}:$number");
    final now = _fieldsOf(kind, number, before: false);
    final before = _fieldsOf(kind, number, before: true);
    // Some of it is new, and some of what was there is gone.
    if (number % 9 == 4) return _add(id, page.pageId, kind, now: now);
    if (number % 23 == 7) return _add(id, page.pageId, kind, before: before);
    // Of a few only something they use changed.
    _add(
      id,
      page.pageId,
      kind,
      before: number % 90 == 3 ? now : before,
      now: now,
    );
  }

  void _add(
    skir.ResourceId id,
    skir.ResourceId page,
    _Kind kind, {
    Map<String, skir.DataValue>? before,
    Map<String, skir.DataValue>? now,
  }) {
    final link = _named(
      kind.pageLink,
      skir.DataValue.createLink(
        endpoint: kind.onPage,
        target: skir.LinkTarget(resource: page, opposite: null, inlet: null),
      ),
    );
    skir.AuthoringRecord record(Map<String, skir.DataValue> fields) =>
        skir.AuthoringRecord(
          types: const [],
          configuration: selectionOfUse(
            skir.NamedTypeUse(definition: kind.type, arguments: const []),
          ),
          fields: _fields({...fields, "page": link}),
        );
    final root = skir.CompilationRoot(
      projection: skir.CompilationProjectionId(
        value: "typewriter.resource-graph",
      ),
      resource: id,
    );
    if (now != null) {
      _entries[id] = skir.AuthoringResource(id: id, content: record(now));
      _links.add(
        skir.LinkProjection(
          contract: kind.relation,
          first: page,
          second: id,
          firstLocation: null,
          secondLocation: editorRootPath.field("page"),
          inlet: null,
        ),
      );
    }
    final published = before == null
        ? null
        : skir.PublishedRoot(root: root, record: record(before));
    changes.add(
      published == null
          ? skir.PublicationChange.wrapRootAdded(root)
          : now == null
          ? skir.PublicationChange.wrapRootRemoved(published)
          : skir.PublicationChange.wrapRootUpdated(published),
    );
  }
}

enum _Kind {
  dialogue("material-symbols:chat-outline"),
  task("material-symbols:flag-outline"),
  character("material-symbols:person-outline");

  const _Kind(this.icon);

  final String icon;

  skir.TypeDefinitionId get type => testTypeId(name, namespace: "story");
  skir.RelationId get relation => skir.RelationId(value: "story.page.$name");

  /// The end of [relation] at which it links to its page.
  skir.EndpointId get onPage =>
      skir.EndpointId(value: "${relation.value}:second");
  skir.TypeDefinitionId get pageLink =>
      testTypeId("${name}Page", namespace: "story");

  Map<String, skir.TypeTemplate> get fields => switch (this) {
    dialogue => {
      "name": _string,
      "speaker": _string,
      "text": _string,
      "typingSpeed": _integer,
      "lines": _template(_spokenLines),
    },
    task => {
      "name": _string,
      "description": _string,
      "amount": _integer,
      "reward": _integer,
      "canRepeat": skir.TypeTemplate.wrapScalar(skir.ScalarKind.boolean),
    },
    character => {
      "name": _string,
      "greeting": _string,
      "position": _template(_position),
    },
  };
}

final _position = testTypeId("position", namespace: "story");
final _spokenLine = testTypeId("line", namespace: "story");
final _spokenLines = testTypeId("lines", namespace: "story");
final _string = skir.TypeTemplate.wrapScalar(skir.ScalarKind.text);
final _integer = skir.TypeTemplate.wrapScalar(
  skir.ScalarKind.createInteger(width: skir.IntegerWidth.signedSixtyFour),
);

skir.NamedTypeTemplate _namedTemplate(skir.TypeDefinitionId type) =>
    skir.NamedTypeTemplate(definition: type, arguments: const []);
skir.TypeTemplate _template(skir.TypeDefinitionId type) =>
    skir.TypeTemplate.wrapNamed(_namedTemplate(type));

skir.PublishedType _recordType(
  skir.TypeDefinitionId type,
  Map<String, skir.TypeTemplate> fields, {
  skir.TypeDisplay? display,
}) => publishedType(
  type,
  display: display,
  representation: skir.RepresentationTemplate.createRecord(
    form: skir.RecordForm.concrete,
    fields: [
      for (final MapEntry(:key, :value) in fields.entries)
        skir.FieldDeclaration(
          owner: skir.FieldOwner(definition: type, name: key),
          type: value,
          overrides: const [],
          fallback: null,
        ),
    ],
  ),
  fields: [
    for (final MapEntry(:key, :value) in fields.entries)
      skir.EffectiveFieldTemplate(
        key: key,
        owner: skir.FieldOwner(definition: type, name: key),
        type: value,
        rules: const [],
      ),
  ],
);

final _books = [
  showcaseBook,
  for (final (id, title, icon) in const [
    ("salt_and_iron", "Salt and Iron", "material-symbols:anchor"),
    ("the_winter_court", "The Winter Court", "material-symbols:castle"),
    ("side_stories", "Side Stories", "material-symbols:map"),
  ])
    Book(
      bookId: skir.ResourceId(value: "book:$id"),
      title: title,
      icon: icon,
      color: const Color(0xff795548),
    ),
];

final _pages = [
  for (final (index, name) in const [
    "Harbour at dawn",
    "The locked chapel",
    "Letters from home",
    "Smugglers",
    "A stranger arrives",
    "The mayor lies",
    "Lantern night",
    "Below the mill",
    "What Grace saw",
    "The long way round",
    "An old map",
    "Storm warning",
    "The iron gate",
    "Three days at sea",
    "The quartermaster",
    "Mutiny",
    "First snow",
    "The empty throne",
    "A cold welcome",
    "The queen's test",
    "Night patrol",
    "The baker's cat",
    "Lost and found",
    "Fishing for trouble",
    "The last ferry",
  ].indexed)
    Page(
      pageId: showcasePageId(name),
      bookId: _books[min(index ~/ 6, 3)].bookId,
      name: name,
      chapter: "act${index % 3 + 1}",
    ),
];

const _names = [
  "Greeting",
  "Find the captain",
  "Captain Mara",
  "Ask about the storm",
  "Bring the ledger back",
  "Old Tobin",
  "The bargain",
  "Follow the lights",
  "Sister Agnes",
  "Farewell at the pier",
  "Collect ten lanterns",
  "The lighthouse keeper",
  "A quiet warning",
  "Repair the bell",
];

const _people = ["Mara", "Tobin", "Agnes", "Grace", "Edwin", "The mayor"];

/// What somebody said, and what they say now.
const _lines = [
  (
    "The tide turns at midnight. Be at the pier before then, or we leave "
        "without you.",
    "The tide turns at dawn. Be at the pier before then, or we sail "
        "without you.",
  ),
  (
    "I never saw a ship like that. Black sails, and not a soul on deck.",
    "I never saw a ship like that. Grey sails, no flag, and not a soul on "
        "deck.",
  ),
  (
    "You are looking for the captain? Good luck. Nobody has seen her since "
        "the storm.",
    "You are looking for Captain Mara? Good luck. Nobody has seen her since "
        "the storm took the northern pier.",
  ),
  ("Keep your voice down.", "Keep your voice down. The walls listen here."),
  (
    "The chapel has been locked since spring. Ask the mayor why, and watch "
        "his hands when he answers.",
    "The chapel has been locked since autumn. Ask the mayor why, and watch "
        "his hands when he answers.",
  ),
  (
    "The bell rings at six. After that nobody may leave the square until the "
        "guard says so.",
    "The bell rings at six. Run home when you hear it, and do not look back "
        "at the well.",
  ),
  ("Welcome, stranger.", "You again?"),
  (
    "Take this lantern. The road below the mill is dark, even at noon.",
    "Take this lantern and some oil. The road below the mill is dark, even "
        "at noon.",
  ),
  (
    "My brother wrote every week. Then the letters stopped, and the mayor "
        "told me not to ask.",
    "My brother wrote every week. Then the letters stopped, and the "
        "postmaster told me not to ask.",
  ),
];

String _line(int number, {required bool before}) {
  final (was, now) = _lines[number % _lines.length];
  return before ? was : now;
}

skir.DataValue _text(String value) => skir.DataValue.wrapStringValue(value);
skir.DataValue _number(int value) => skir.DataValue.wrapInteger("$value");
skir.DataValue _named(skir.TypeDefinitionId type, skir.DataValue payload) =>
    skir.DataValue.createNamed(
      actualType: skir.NamedTypeUse(definition: type, arguments: const []),
      payload: payload,
    );
skir.DataValue _record(
  skir.TypeDefinitionId type,
  Map<String, skir.DataValue> fields,
) => _named(type, skir.DataValue.createRecord(fields: _fields(fields)));
List<skir.FieldValue> _fields(Map<String, skir.DataValue> fields) => [
  for (final MapEntry(:key, :value) in fields.entries)
    skir.FieldValue(name: key, value: value),
];

Map<String, skir.DataValue> _fieldsOf(
  _Kind kind,
  int number, {
  required bool before,
}) {
  final name = _text(_names[number % _names.length]);
  return switch (kind) {
    _Kind.dialogue => {
      "name": name,
      "speaker": _text(_people[number % _people.length]),
      "text": _text(_line(number ~/ 3, before: before)),
      "typingSpeed": _number(before && number.isEven ? 40 : 30),
      "lines": _named(
        _spokenLines,
        skir.DataValue.createListValue(items: const []),
      ),
    },
    _Kind.task => {
      "name": name,
      "description": _text(_line(number ~/ 3 + 3, before: before)),
      "amount": _number(before ? 5 : 5 + number % 4),
      "reward": _number(before ? 100 : 120),
      "canRepeat": skir.DataValue.wrapBoolean(!before && number.isEven),
    },
    _Kind.character => {
      "name": name,
      "greeting": _text(_line(number ~/ 3 + 5, before: before)),
      "position": _record(_position, {
        "x": _number(before ? 118 : 118 + number % 7),
        "y": _number(64),
        "z": _number(before ? -240 : -240 - number % 5),
      }),
    },
  };
}

/// One conversation of which nearly every line was written again.
Map<String, skir.DataValue> _longTalk({required bool before}) => {
  "name": _text("The harbour master tells everything"),
  "speaker": _text(before ? "Tobin" : "The harbour master"),
  "text": _text(""),
  "typingSpeed": _number(30),
  "lines": _named(
    _spokenLines,
    skir.DataValue.createListValue(
      items: [
        for (var line = 0; line < 180; line++)
          skir.ListItem(
            id: skir.ItemId(value: "line:$line"),
            value: _record(_spokenLine, {
              "text": _text(_line(line, before: before)),
              "pause": _number(before ? 20 : 20 + line % 5 * 5),
              "sound": _text(before || line % 3 > 0 ? "None" : "Gulls"),
            }),
          ),
      ],
    ),
  ),
};
