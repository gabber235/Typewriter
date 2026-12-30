import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/application/authoring_seeds.dart";
import "package:typewriter_testkit/src/authoring/example_realm.dart";

/// The Library of [ExampleRealm.document], which every realm on the real
/// definitions has.
final skir.ResourceId exampleLibraryId = _ownerOf(_patterns.book);

/// The Tags section of [ExampleRealm.document].
final skir.ResourceId exampleTagsId = _ownerOf(_patterns.tag);

/// A saved realm on the real definitions of the engine that holds exactly
/// [books], [tags] and [pages], for a library or a book of any size.
///
/// Each record copies one the Kotlin side wrote, so it always has the fields
/// its definition asks for. Pages take the kinds of page in turn.
AuthoringDocument exampleLibrary({
  List<Book> books = const [],
  List<Tag> tags = const [],
  List<Page> pages = const [],
}) {
  final example = ExampleRealm.document;
  final kinds = _patterns.pages;
  final pagesOf = pages.groupListsBy((page) => page.bookId);
  final filled = [
    _Filling(example.entries[exampleLibraryId]!)
      ..links("books", [for (final book in books) book.bookId]),
    _Filling(example.entries[exampleTagsId]!)
      ..links("tags", [for (final tag in tags) tag.tagId]),
    for (final book in books)
      _Filling(_patterns.book, id: book.bookId)
        ..text("title", book.title)
        ..integer("color", book.color.toARGB32())
        ..record("icon", {"value": skir.DataValue.wrapStringValue(book.icon)})
        ..links("tags", book.tagIds)
        ..links("pages", [
          for (final page in pagesOf[book.bookId] ?? const <Page>[])
            page.pageId,
        ])
        ..owner("library", exampleLibraryId, "books"),
    for (final tag in tags)
      _Filling(_patterns.tag, id: tag.tagId)
        ..text("name", tag.name)
        ..integer("color", tag.color.toARGB32())
        ..record("placement", {
          "x": _integer(tag.placement.x),
          "y": _integer(tag.placement.y),
          "width": _integer(tag.placement.width),
          "height": _integer(tag.placement.height),
        })
        ..links("parents", tag.parentIds)
        ..owner("taxonomy", exampleTagsId, "tags"),
    for (final (index, page) in pages.indexed)
      _Filling(kinds[index % kinds.length], id: page.pageId)
        ..text("name", page.name)
        ..text("chapter", page.chapter)
        ..links("elements", const [])
        ..owner("book", page.bookId!, "pages"),
  ];
  final root = example.realmRoot!;
  return AuthoringDocument(
    confirmedObservation: example.confirmedObservation,
    catalog: ExampleRealm.catalog,
    entries: {
      for (final entry in example.entries.values)
        if (entry.id == root ||
            example.relations.ownerPath(entry.id).owners.length == 1)
          entry.id: entry,
      for (final filling in filled) filling.id: filling.resource,
    },
    links: [
      for (final link in example.links)
        if (link.first == root) link,
      for (final filling in filled) ...filling.projections,
    ],
  );
}

/// The records of [ExampleRealm.document] that others are copied from.
final _patterns = () {
  final entries = ExampleRealm.document.entries.values;
  Iterable<skir.AuthoringResource> having(String field) => entries.where(
    (entry) => entry.content.fields.any((candidate) => candidate.name == field),
  );
  return (
    // One with a page and a tag, whose links show how those are written.
    book: having("pages").firstWhere(
      (entry) =>
          _itemsOf(entry, "pages").isNotEmpty &&
          _itemsOf(entry, "tags").isNotEmpty,
    ),
    tag: having("taxonomy")
        .firstWhere((entry) => _itemsOf(entry, "parents").isNotEmpty),
    pages: having("chapter")
        .groupListsBy((entry) => entry.content.configuration.definition)
        .values
        .map((same) => same.first)
        .toList(),
  );
}();

skir.ResourceId _ownerOf(skir.AuthoringResource resource) =>
    ExampleRealm.document.relations.ownerPath(resource.id).owners.first;

skir.DataValue _integer(int value) => skir.DataValue.wrapInteger("$value");

List<skir.ListItem> _itemsOf(skir.AuthoringResource resource, String field) =>
    switch (_bare(
      resource.content.fields.firstWhere((it) => it.name == field).value,
    )) {
      skir.DataValue_listValueWrapper(:final value) => value.items.toList(),
      skir.DataValue_setValueWrapper(:final value) => value.items.toList(),
      _ => const [],
    };

skir.DataValue _bare(skir.DataValue value) => switch (value) {
  skir.DataValue_namedWrapper(:final value) => _bare(value.payload),
  _ => value,
};

/// [payload] held by the same named types as [pattern].
skir.DataValue _like(skir.DataValue pattern, skir.DataValue payload) =>
    switch (pattern) {
      skir.DataValue_namedWrapper(:final value) => skir.DataValue.createNamed(
        actualType: value.actualType,
        payload: _like(value.payload, payload),
      ),
      _ => payload,
    };

/// A copy of a record with other values in it.
final class _Filling {
  _Filling(this._pattern, {skir.ResourceId? id})
    : id = id ?? _pattern.id,
      _fields = {
        for (final field in _pattern.content.fields) field.name: field.value,
      };

  final skir.AuthoringResource _pattern;
  final skir.ResourceId id;
  final Map<String, skir.DataValue> _fields;
  final List<skir.LinkProjection> projections = [];

  void _put(String field, skir.DataValue payload) =>
      _fields[field] = _like(_fields[field]!, payload);

  void text(String field, String value) =>
      _put(field, skir.DataValue.wrapStringValue(value));

  void integer(String field, int value) => _put(field, _integer(value));

  void record(String field, Map<String, skir.DataValue> values) => _put(
    field,
    skir.DataValue.createRecord(
      fields: [
        for (final MapEntry(:key, :value) in values.entries)
          skir.FieldValue(name: key, value: value),
      ],
    ),
  );

  static skir.ItemId _item(skir.ResourceId target) =>
      skir.ItemId(value: "item:${target.value}");

  static skir.ValuePath _path(String field, [skir.ResourceId? target]) =>
      skir.ValuePath(
        segments: [
          skir.PathSegment.createField(name: field),
          if (target != null) skir.PathSegment.createItem(id: _item(target)),
        ],
      );

  /// Fills [field] with links to [targets], written as the pattern writes its
  /// own.
  void links(String field, List<skir.ResourceId> targets) {
    final pattern = _itemsOf(_pattern, field).firstOrNull?.value;
    final items = [
      for (final target in targets)
        if (_link(pattern!) case final link)
          skir.ListItem(
            id: _item(target),
            value: _like(
              pattern,
              skir.DataValue.createLink(
                endpoint: link.endpoint,
                target: skir.LinkTarget(
                  resource: target,
                  opposite: link.target.opposite,
                  inlet: link.target.inlet,
                ),
              ),
            ),
          ),
    ];
    _put(field, switch (_bare(_fields[field]!)) {
      skir.DataValue_setValueWrapper() => skir.DataValue.createSetValue(
        items: items,
      ),
      _ => skir.DataValue.createListValue(items: items),
    });
    if (targets.isEmpty) return;
    final projection = ExampleRealm.document.links.firstWhere(
      (link) =>
          link.first == _pattern.id &&
          link.second == _link(pattern!).target.resource &&
          link.firstLocation?.segments.first == _path(field).segments.first,
    );
    projections.addAll([
      for (final target in targets)
        skir.LinkProjection(
          contract: projection.contract,
          first: id,
          second: target,
          firstLocation: _path(field, target),
          secondLocation: projection.secondLocation,
          inlet: null,
        ),
    ]);
  }

  /// Points [field] back at [owner], which holds this in its [list].
  void owner(String field, skir.ResourceId owner, String list) => _put(
    field,
    skir.DataValue.createLink(
      endpoint: _link(_fields[field]!).endpoint,
      target: skir.LinkTarget(
        resource: owner,
        opposite: _path(list, id),
        inlet: null,
      ),
    ),
  );

  static skir.LinkValue _link(skir.DataValue value) =>
      (_bare(value) as skir.DataValue_linkWrapper).value;

  skir.AuthoringResource get resource => skir.AuthoringResource(
    id: id,
    content: skir.AuthoringRecord(
      types: _pattern.content.types,
      configuration: _pattern.content.configuration,
      fields: [
        for (final MapEntry(:key, :value) in _fields.entries)
          skir.FieldValue(name: key, value: value),
      ],
    ),
  );
}
