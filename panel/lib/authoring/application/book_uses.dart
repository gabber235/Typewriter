import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Follows the inlets and outlets of the books that are used many times.
extension BookUses on PortableAuthoringView {
  /// Whether [id] is one use of a book.
  bool isUse(skir.ResourceId id, CheckedEditorCatalog catalog) =>
      _isA(id, catalog.snapshot.reuse.use, catalog);

  bool isOutlet(skir.ResourceId id, CheckedEditorCatalog catalog) =>
      _isA(id, catalog.snapshot.reuse.outlet, catalog);

  /// Whether a link to [end] leads to an entry, so that it can also go through
  /// an inlet or outlet: something that stands on a page like a use does.
  bool leadsToEntries(
    skir.EndpointDefinition end,
    CheckedEditorCatalog catalog,
  ) {
    final type = end.resource.definition;
    final use = catalog.snapshot.reuse.use.definition;
    return type != null &&
        catalog.ownershipRelations.any(
          (ownership) =>
              ownership.member.resource.definition != null &&
              catalog.endpointAdmits(ownership.member, use) &&
              catalog.endpointAdmits(ownership.member, type),
        );
  }

  /// The book that [resource] is in or is itself, or null outside of any.
  skir.ResourceId? bookOf(
    skir.ResourceId resource,
    CheckedEditorCatalog catalog,
  ) {
    final setting = catalog.snapshot.reuse.setting;
    final owners = {for (final it in catalog.ownershipRelations) it.owner.id};
    final ownerFirst = {
      for (final relation in catalog.snapshot.relations)
        if (relation.ownsResources)
          relation.id: owners.contains(relation.first.id),
    };
    final passed = <skir.ResourceId>{};
    skir.ResourceId? at = resource;
    while (at != null && passed.add(at)) {
      if (_isA(at, setting, catalog)) return at;
      at = [
        for (final link in links)
          if (ownerFirst[link.contract] case final first?)
            if (first && link.second == at)
              link.first
            else if (!first && link.first == at)
              link.second,
      ].firstOrNull;
    }
    return null;
  }

  /// The book that [use] is a use of, or null when it names none yet.
  skir.ResourceId? bookOfUse(
    skir.ResourceId use,
    CheckedEditorCatalog catalog,
  ) => _linkIn(use, catalog.snapshot.reuse.use.field)?.resource;

  /// The end of the relation through which [use] says which book it is of.
  skir.EndpointId? bookLinkOf(
    skir.ResourceId use,
    CheckedEditorCatalog catalog,
  ) =>
      resource(use)
          ?.authoredField(catalog.snapshot.reuse.use.field)
          ?.authoredLink
          ?.endpoint;

  /// The entry of its book that a use fills in with the value [at], or null when
  /// [at] is no such value. An outlet is no such entry: a use gives it links.
  skir.ResourceId? filledEntryAt(
    skir.ValueLocation at,
    CheckedEditorCatalog catalog,
  ) {
    if (at.path.segments.toList(growable: false)
        case [
          skir.PathSegment_fieldWrapper(value: final first),
          skir.PathSegment_fieldWrapper(value: final second),
          ...,
        ]
        when first.name == "values" && isUse(at.resource, catalog)) {
      final entry = skir.ResourceId(value: second.name);
      return isOutlet(entry, catalog) ? null : entry;
    }
    return null;
  }

  /// Where the book of a use lets it fill in the value [at], or null when [at]
  /// is no such value or the book does not let it.
  skir.ValueLocation? letInAt(
    skir.ValueLocation at,
    CheckedEditorCatalog catalog,
  ) {
    final entry = filledEntryAt(at, catalog);
    final book = entry == null ? null : bookOfUse(at.resource, catalog);
    if (book == null) return null;
    final setting = catalog.snapshot.reuse.setting.field;
    final filled = resource(book)
        ?.authoredField(setting)
        ?.authoredField("filled")
        ?.authoredItems;
    for (final item in filled ?? const <skir.ListItem>[]) {
      final lets = item.value.authoredField("entry")?.authoredLink?.target;
      if (lets?.resource != entry) continue;
      return skir.ValueLocation(
        resource: book,
        path: skir.ValuePath(
          segments: [
            ...editorRootPath.field(setting).field("filled").segments,
            skir.PathSegment.createItem(id: item.id),
          ],
        ),
      );
    }
    return null;
  }

  /// The inlets of the book that [use] is a use of.
  List<skir.ResourceId> inletsOf(
    skir.ResourceId use,
    CheckedEditorCatalog catalog,
  ) => switch (bookOfUse(use, catalog)) {
    final book? => [
      for (final owned in _ownedWith(book, catalog))
        if (_isA(owned, catalog.snapshot.reuse.inlet, catalog)) owned,
    ],
    null => const [],
  };

  /// Whether [use] can be one of [book] where it stands: [book] has to be
  /// reusable, with an inlet or outlet on a page of the same kind.
  bool canUse(
    skir.ResourceId book,
    skir.ResourceId use,
    CheckedEditorCatalog catalog,
  ) {
    final reuse = catalog.snapshot.reuse;
    final setting = resource(book)?.authoredField(reuse.setting.field);
    if (setting?.authoredActualType?.definition != reuse.reusable) return false;
    skir.TypeDefinitionId? kindOf(skir.ResourceId? page) =>
        page == null ? null : resource(page)?.configuration.definition;
    final kinds = {
      for (final owned in _ownedWith(book, catalog))
        if (_isA(owned, reuse.point, catalog))
          ?kindOf(_linkIn(owned, reuse.point.field)?.resource),
    };
    final standsOn = kindOf(_ownedWith(use, catalog).firstOrNull);
    return standsOn == null ? kinds.isNotEmpty : kinds.contains(standsOn);
  }

  /// What [resource] owns and what owns it.
  Iterable<skir.ResourceId> _ownedWith(
    skir.ResourceId resource,
    CheckedEditorCatalog catalog,
  ) {
    final owning = {
      for (final relation in catalog.snapshot.relations)
        if (relation.ownsResources) relation.id,
    };
    return [
      for (final link in links)
        if (owning.contains(link.contract))
          if (link.first == resource)
            link.second
          else if (link.second == resource)
            link.first,
    ];
  }

  /// What a link into [inlet] leads to in the end, or null when that is
  /// nothing.
  skir.ResourceId? behindInlet(
    skir.ResourceId inlet,
    CheckedEditorCatalog catalog,
  ) {
    final passed = <skir.ResourceId>{};
    skir.ResourceId? at = inlet;
    while (at != null && passed.add(at)) {
      final next = _linkIn(at, catalog.snapshot.reuse.inlet.field);
      if (next == null || next.inlet == null) return next?.resource;
      at = next.inlet;
    }
    return null;
  }

  /// Which input an id stands for now that a link into [inlet] fills in. Each
  /// inlet on the way can say that one input took the place of another.
  String Function(String input) inputsThrough(
    skir.ResourceId? inlet,
    CheckedEditorCatalog catalog,
  ) {
    final replaced = <Map<String, String>>[];
    final passed = <skir.ResourceId>{};
    for (
      var at = inlet;
      at != null && passed.add(at);
      at = _linkIn(at, catalog.snapshot.reuse.inlet.field)?.inlet
    ) {
      replaced.add({
        for (final item
            in resource(at)?.authoredField("replaced")?.authoredItems ??
                const <skir.ListItem>[])
          if ((
                item.value.authoredField("was")?.authoredString,
                item.value.authoredField("now")?.authoredString,
              )
              case (final was?, final now?))
            was: now,
      });
    }
    return (input) => replaced.fold(input, (id, inlet) => inlet[id] ?? id);
  }

  bool _isA(
    skir.ResourceId id,
    skir.TypeField of,
    CheckedEditorCatalog catalog,
  ) => switch (resource(id)?.configuration.definition) {
    final type? => catalog.isNominalSubtype(type, of.definition),
    null => false,
  };

  skir.LinkTarget? _linkIn(skir.ResourceId id, String field) =>
      resource(id)?.authoredField(field)?.authoredLink?.target;
}

/// What a book that is used many times shows of its uses.
extension UsesOfBook on AuthoringDocument {
  /// The uses of [book], by name.
  List<skir.ResourceId> usesOf(skir.ResourceId book) => {
    for (final link in links)
      if (link.first == book || link.second == book)
        if (link.first == book ? link.second : link.first case final use
            when isUse(use, catalog) && bookOfUse(use, catalog) == book)
          use,
  }.sortedBy(nameOf);

  /// What each use of [book] fills in, in the order the book lists it.
  List<skir.ResourceId> filledPerUse(skir.ResourceId book) => [
    for (final (:entry, required: _) in _filled(book)) entry,
  ];

  /// The book whose uses can need a look when [resource] changes, because it is
  /// that book or an outlet of it. It is null while that book has no uses.
  skir.ResourceId? usedBookShapedBy(skir.ResourceId resource) {
    final book = isOutlet(resource, catalog)
        ? relations.ownerOf(resource)
        : resource;
    return book == null || usesOf(book).isEmpty ? null : book;
  }

  /// Which use [variable] is of, as one more key of it for what [from] says
  /// outside its reusable book. Null inside that book, where it is always the
  /// same use, and for a variable in no such book.
  EntryInput? useAsKey(
    skir.ResourceId variable, {
    required skir.ResourceId from,
  }) {
    final reuse = catalog.snapshot.reuse;
    final book = relations.ownerPath(variable).owners.lastWhereOrNull((owner) {
      final setting = resource(owner)?.authoredField(reuse.setting.field);
      return setting?.authoredActualType?.definition == reuse.reusable;
    });
    if (book == null || relations.ownerPath(from).owners.contains(book)) {
      return null;
    }
    final title = resource(book)?.authoredField("title")?.authoredString ?? "";
    if (title.trim().isEmpty) return null;
    return EntryInput(
      key: reuse.ofUse,
      name: title[0].toLowerCase() + title.substring(1),
      type: skir.TypeUse.createNamed(
        definition: reuse.used,
        arguments: [derivedType(book, reuse.inUse)],
      ),
    );
  }

  /// What [use] fills in for the field [entry] of its book, or null while it
  /// leaves that open.
  skir.DataValue? filledBy(skir.ResourceId use, skir.ResourceId entry) =>
      switch (resource(use)
          ?.authoredField("values")
          ?.authoredField(entry.value)) {
        final value?
            when value.authoredPayload != skir.DataValue.unfilled &&
                value.authoredPayload != skir.DataValue.null_ &&
                value.authoredItems?.isEmpty != true =>
          value,
        _ => null,
      };

  /// Whether a use of [book] may leave the field [entry] open, so that what
  /// [book] itself says counts there.
  bool mayLeaveToBook(skir.ResourceId entry, {required skir.ResourceId book}) =>
      _fieldsOfUses(book)[entry] == false;

  /// Which uses of the books [of] need a look once this has become [after],
  /// each with why. Without [of] that is asked for every book.
  List<String> usesToLookAt(
    AuthoringDocument after, {
    Iterable<skir.ResourceId>? of,
  }) => [
    for (final book in of ?? _usedBooks())
      if (usesOf(book) case final uses when uses.isNotEmpty)
        ..._looks(book, uses, after),
  ];

  Iterable<String> _looks(
    skir.ResourceId book,
    List<skir.ResourceId> uses,
    AuthoringDocument after,
  ) sync* {
    final had = _fieldsOfUses(book);
    final has = after._fieldsOfUses(book);
    final staying = uses.where((use) => after.resource(use) != null);
    if (after.resource(book) != null &&
        _isReusable(book) &&
        !after._isReusable(book)) {
      for (final use in staying) {
        yield "${_said(use)} stops working, because ${after._said(book)} runs once";
      }
      return;
    }
    for (final use in staying) {
      for (final field in had.keys) {
        if (has.containsKey(field) || filledBy(use, field) == null) continue;
        yield "${_said(use)} loses what it has for ${_said(field)}";
      }
      for (final MapEntry(key: field, value: required) in has.entries) {
        if (!required || had[field] == true) continue;
        if (after.filledBy(use, field) != null) continue;
        yield "${_said(use)} has to fill in ${after._said(field)}";
      }
    }
    final inlets = {
      if (uses.firstOrNull case final use?) ...inletsOf(use, catalog),
    }.where((inlet) => after.resource(inlet) == null).toSet();
    for (final link in links) {
      final inlet = link.inlet;
      final at = link.storedAt;
      if (inlet == null || at == null || !inlets.contains(inlet)) continue;
      if (after.resource(at.resource) == null) continue;
      yield "${_said(at.resource)} has a link to ${_said(inlet)}";
    }
  }

  /// The name of [id] as a person says it, such as "North gate" for
  /// `north_gate`.
  String _said(skir.ResourceId id) => nameOf(id).readable;

  bool _isReusable(skir.ResourceId book) {
    final reuse = catalog.snapshot.reuse;
    return resource(book)
            ?.authoredField(reuse.setting.field)
            ?.authoredActualType
            ?.definition ==
        reuse.reusable;
  }

  Set<skir.ResourceId> _usedBooks() => {
    for (final id in entries.keys)
      if (isUse(id, catalog)) ?bookOfUse(id, catalog),
  };

  /// The fields that each use of [book] has, each with whether it has to be
  /// filled in: one for what is filled per use, and one for each outlet.
  Map<skir.ResourceId, bool> _fieldsOfUses(skir.ResourceId book) => {
    for (final (:entry, :required) in _filled(book)) entry: required,
    for (final owned in relations.ownedBy(book))
      if (isOutlet(owned, catalog) &&
          resource(owned)?.authoredField("connects")?.authoredPayload
              is skir.DataValue_typeUseWrapper)
        owned:
            resource(owned)?.authoredField("required")?.authoredPayload ==
            skir.DataValue.wrapBoolean(true),
  };

  Iterable<({skir.ResourceId entry, bool required})> _filled(
    skir.ResourceId book,
  ) sync* {
    final seen = <skir.ResourceId>{};
    for (final item
        in resource(book)
                ?.authoredField(catalog.snapshot.reuse.setting.field)
                ?.authoredField("filled")
                ?.authoredItems ??
            const <skir.ListItem>[]) {
      final entry = item.value
          .authoredField("entry")
          ?.authoredLink
          ?.target
          .resource;
      if (entry == null || !seen.add(entry)) continue;
      yield (
        entry: entry,
        required:
            item.value.authoredField("required")?.authoredPayload !=
            skir.DataValue.wrapBoolean(false),
      );
    }
  }
}
