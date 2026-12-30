import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

import "package:typewriter_testkit/typewriter_testkit.dart";

/// A small catalog of an Entry on a Page in a Book, beside types with ordinary
/// links. A store type owns what has no other owner through its own field only,
/// which makes it creatable; its documents hold the single store, so such a
/// creation joins it without an owner question.
final class ResourceCreationFixture {
  /// Books owned by a Library that already exists, and pages owned by Books,
  /// each linking back to its owner, as Realm declares them. Creating a page
  /// with a new Book is the creation flow Realm's panel creation test commits.
  ResourceCreationFixture.library() : generation = _libraryGeneration {
    _store = false;
    _record("Library", {"books": _named("Books")}, resource: false);
    _record("Book", {
      "title": _text,
      "library": _named("BookLibrary"),
      "pages": _named("Pages"),
    });
    _record("Page", {"name": _text, "book": _named("PageBook")});
    _sequence("Books", "LibraryBook");
    _sequence("Pages", "BookPage");
    _relation(
      "libraryBooks",
      "Library",
      "books",
      "Book",
      "library",
      "LibraryBook",
      "BookLibrary",
      collection: true,
      ownership: true,
    );
    _relation(
      "bookPages",
      "Book",
      "pages",
      "Page",
      "book",
      "BookPage",
      "PageBook",
      collection: true,
      ownership: true,
    );
  }

  /// [derivedBookParameters] gives the Book parameters it derives, which no
  /// creator chooses; links and endpoints then match every Book. [events]
  /// adds Elements about an event, as the engine declares its event entries.
  ResourceCreationFixture({
    bool abstractReport = false,
    bool events = false,
    Set<String> derivedBookParameters = const {},
  }) : generation = skir.CatalogGeneration(value: "creation:flow") {
    _record("Book", {
      "title": _text,
      "pages": _named("Pages"),
    }, derived: derivedBookParameters);
    _record("Page", {
      "name": _text,
      "book": _named("PageBook"),
      "elements": _named("Elements"),
    });
    _record("Entry", {"page": _named("EntryPage"), "message": _text});
    _record("Report", {
      if (abstractReport)
        "payload": _named("Delivery")
      else
        "reviewer": _named("ReportBook"),
    });
    if (abstractReport) {
      _record("Delivery", {}, open: true, resource: false);
      _record(
        "EmailDelivery",
        {"recipient": _named("ReportBook")},
        parent: "Delivery",
        resource: false,
      );
      _record(
        "PostalDelivery",
        {"recipient": _named("ReportBook")},
        parent: "Delivery",
        resource: false,
      );
    }
    _record("A", {"b": _named("AToB")});
    _record("B", {"a": _named("BToA")});
    _sequence("Pages", "BookPage");
    _sequence("Elements", "PageEntry");
    _relation(
      "bookPages",
      "Book",
      "pages",
      "Page",
      "book",
      "BookPage",
      "PageBook",
      collection: true,
      ownership: true,
    );
    _relation(
      "pageEntries",
      "Page",
      "elements",
      "Entry",
      "page",
      "PageEntry",
      "EntryPage",
      collection: true,
      ownership: true,
    );
    _relation("cycle", "A", "b", "B", "a", "AToB", "BToA");
    _relation(
      "review",
      "Report",
      "reviewer",
      "Book",
      null,
      "ReportBook",
      "BookReport",
      sourceBinding: !abstractReport,
    );
    if (events) _events();
  }

  /// Two events a creator can pick, of which only the block break can be
  /// cancelled, and two they cannot: one that describes itself to nobody and
  /// one that needs a type argument of its own. The Value entry takes any
  /// type.
  void _events() {
    _record("Event", {}, open: true, resource: false);
    _record(
      "Cancelable",
      {},
      open: true,
      resource: false,
      parent: "Event",
      description: "An event that can be stopped.",
    );
    _record(
      "On join",
      {},
      resource: false,
      parent: "Event",
      description: "A player joins.",
    );
    _record(
      "On block break",
      {},
      resource: false,
      parent: "Cancelable",
      ancestors: ["Event"],
      description: "A player breaks a block.",
    );
    _record("Save position", {}, resource: false, parent: "Event");
    _record(
      "Timer",
      {},
      resource: false,
      parent: "Event",
      description: "Some time passed.",
      argument: (name: "S", bound: null),
    );
    _record("Element", {"name": _text}, open: true);
    for (final (name, bound) in [
      ("Event entry", "Event"),
      ("Cancelable entry", "Cancelable"),
      ("Value entry", null),
    ]) {
      _record(
        name,
        {"name": _text},
        resource: false,
        parent: "Element",
        argument: (name: "T", bound: bound),
      );
    }
  }

  /// The request for the [entry] about [event].
  ResourceCreationRequest eventRequest(String entry, String event) =>
      ResourceCreationRequest(
        type: _id(entry),
        configuration: _selection(entry).withChosen(
          0,
          skir.TypeUse.createNamed(definition: _id(event), arguments: const []),
        ),
      );

  static final _libraryGeneration = skir.CatalogGeneration(
    value: "creation:library",
  );
  final skir.CatalogGeneration generation;
  var _store = true;

  /// The types another resource of this catalog owns.
  final _owned = <String>{};
  final library = skir.ResourceId(value: "library:existing");

  /// The single store owning every created resource of the default catalog.
  final store = skir.ResourceId(value: "store:existing");
  final book = skir.ResourceId(value: "book:existing");
  final page = skir.ResourceId(value: "page:existing");
  final _types = <skir.PublishedType>[];
  final _bound = <String>{};
  final _resources = <String>[];
  final _bindings = <skir.EndpointBindingTemplate>[];
  final _relations = <skir.RelationContract>[];
  final _text = skir.TypeTemplate.wrapScalar(skir.ScalarKind.text);

  skir.TypeDefinitionId _id(String name) => skir.TypeDefinitionId(
    typeId: skir.TypeId.createQualified(namespace: "creation", name: name),
    revision: 1,
  );
  skir.NamedTypeTemplate _template(String name) =>
      skir.NamedTypeTemplate(definition: _id(name), arguments: const []);
  skir.TypeTemplate _named(String name) =>
      skir.TypeTemplate.wrapNamed(_template(name));

  /// The resources of [name]: every resource of its definition when a bind
  /// computes one of its parameters, as a star link to it reads, and its
  /// type otherwise.
  skir.ResourceMatchTemplate _match(String name) => _bound.contains(name)
      ? skir.ResourceMatchTemplate.wrapDefinition(_id(name))
      : skir.ResourceMatchTemplate.wrapType(_named(name));
  skir.TypeSelection _selection(String name) => selectionOfUse(
    skir.NamedTypeUse(definition: _id(name), arguments: const []),
  );
  ResourceCreationRequest request(String name) =>
      ResourceCreationRequest(type: _id(name), configuration: _selection(name));

  void _publish(
    String name,
    skir.RepresentationTemplate representation, {
    List<skir.EffectiveFieldTemplate> fields = const [],
    String? parent,
    List<String> ancestors = const [],
    String description = "",
    ({String name, String? bound})? argument,
    Set<String> derived = const {},
  }) {
    if (derived.isNotEmpty) _bound.add(name);
    final id = _id(name);
    _types.add(
      publishedType(
        id,
        representation: representation,
        parameters: [
          for (final (index, parameter) in derived.indexed)
            skir.TypeParameter(
              key: skir.ParameterKey(owner: _id(name), index: index),
              name: parameter,
              bounds: const [],
              derived: true,
            ),
          if (argument case (:final name, :final bound))
            skir.TypeParameter(
              key: skir.ParameterKey(owner: id, index: derived.length),
              name: name,
              bounds: [if (bound != null) _named(bound)],
              derived: false,
            ),
        ],
        parents: [if (parent != null) _template(parent)],
        ancestors: [
          if (parent != null) _template(parent),
          ...ancestors.map(_template),
        ],
        fields: fields,
        display: skir.TypeDisplay(
          name: name,
          description: description,
          icon: skir.Icon.wrapIconify(""),
          color: skir.Color(argb: 0xff607d8b.toSigned(32)),
        ),
        placementField: fields.any((field) => field.key == "placement")
            ? editorRootPath.field("placement")
            : null,
      ),
    );
  }

  void _record(
    String name,
    Map<String, skir.TypeTemplate> fields, {
    bool open = false,
    bool resource = true,
    String? parent,
    List<String> ancestors = const [],
    String description = "",
    ({String name, String? bound})? argument,
    Set<String> derived = const {},
  }) {
    _publish(
      name,
      skir.RepresentationTemplate.createRecord(
        form: open ? skir.RecordForm.open : skir.RecordForm.concrete,
        fields: [
          for (final field in fields.entries)
            skir.FieldDeclaration(
              owner: skir.FieldOwner(definition: _id(name), name: field.key),
              type: field.value,
              overrides: const [],
              fallback: null,
            ),
        ],
      ),
      fields: [
        for (final field in fields.entries)
          skir.EffectiveFieldTemplate(
            key: field.key,
            owner: skir.FieldOwner(definition: _id(name), name: field.key),
            type: field.value,
            rules: const [],
          ),
      ],
      parent: parent,
      ancestors: ancestors,
      description: description,
      argument: argument,
      derived: derived,
    );
    if (resource) _resources.add(name);
  }

  void _sequence(String name, String item) => _publish(
    name,
    skir.RepresentationTemplate.createSequence(
      item: _named(item),
      kind: skir.CollectionKind.list,
    ),
  );

  void _relation(
    String name,
    String first,
    String firstField,
    String second,
    String? secondField,
    String firstLink,
    String secondLink, {
    bool collection = false,
    bool sourceBinding = true,
    bool ownership = false,
  }) {
    if (ownership) _owned.add(second);
    final firstEndpoint = skir.EndpointId(value: "$name:first");
    final secondEndpoint = skir.EndpointId(value: "$name:second");
    _publish(
      firstLink,
      skir.RepresentationTemplate.createLink(
        endpoint: firstEndpoint,
        target: _match(second),
      ),
    );
    _publish(
      secondLink,
      skir.RepresentationTemplate.createLink(
        endpoint: secondEndpoint,
        target: _match(first),
      ),
    );
    _relations.add(
      skir.RelationContract(
        id: skir.RelationId(value: name),
        families: [if (ownership) skir.resourceOwnershipFamily],
        first: skir.EndpointDefinition(
          id: firstEndpoint,
          slot: skir.EndpointSlot.first,
          resource: _match(first),
          cardinality: skir.EndpointCardinality.one,
          onDelete: skir.RelationDeletePolicy.clear,
        ),
        second: skir.EndpointDefinition(
          id: secondEndpoint,
          slot: skir.EndpointSlot.second,
          resource: _match(second),
          cardinality: collection
              ? skir.EndpointCardinality.many
              : skir.EndpointCardinality.one,
          onDelete: skir.RelationDeletePolicy.clear,
        ),
      ),
    );
    if (sourceBinding) {
      _binding(first, firstField, firstEndpoint, second, collection);
    }
    if (secondField != null) {
      _binding(second, secondField, secondEndpoint, first, false);
    }
  }

  void _binding(
    String owner,
    String field,
    skir.EndpointId endpoint,
    String target,
    bool collection,
  ) {
    _bindings.add(
      skir.EndpointBindingTemplate(
        endpoint: endpoint,
        containingResource: _template(owner),
        valueOwner: _id(owner),
        target: _match(target),
        containsCollection: collection,
        relativePath: skir.RelativeFieldPattern(
          segments: [
            skir.FieldPatternSegment.createField(name: field),
            if (collection) skir.FieldPatternSegment.items,
          ],
        ),
      ),
    );
  }

  /// The store type and its ownership of every resource type without another
  /// owner.
  ({
    List<skir.PublishedType> types,
    List<skir.RelationContract> relations,
    List<skir.EndpointBindingTemplate> bindings,
  })
  _realm() {
    final types = <skir.PublishedType>[];
    if (!_store) return (types: types, relations: const [], bindings: const []);
    final relations = <skir.RelationContract>[];
    final bindings = <skir.EndpointBindingTemplate>[];
    final fields = <String, skir.TypeTemplate>{"name": _text};
    for (final name in _resources) {
      if (_owned.contains(name)) continue;
      final owner = skir.EndpointId(value: "owns$name:first");
      types
        ..add(
          publishedType(
            _id("Owned$name"),
            representation: skir.RepresentationTemplate.createLink(
              endpoint: owner,
              target: _match(name),
            ),
            display: defaultTypeDisplay("Owned $name"),
          ),
        )
        ..add(
          publishedType(
            _id("Owned${name}List"),
            representation: skir.RepresentationTemplate.createSequence(
              item: _named("Owned$name"),
              kind: skir.CollectionKind.list,
            ),
            display: defaultTypeDisplay("Owned $name list"),
          ),
        );
      fields["owned$name"] = _named("Owned${name}List");
      relations.add(
        skir.RelationContract(
          id: skir.RelationId(value: "owns$name"),
          families: [skir.resourceOwnershipFamily],
          first: skir.EndpointDefinition(
            id: owner,
            slot: skir.EndpointSlot.first,
            resource: skir.ResourceMatchTemplate.wrapType(
              skir.TypeTemplate.wrapNamed(_template("Store")),
            ),
            cardinality: skir.EndpointCardinality.one,
            onDelete: skir.RelationDeletePolicy.cascade,
          ),
          second: skir.EndpointDefinition(
            id: skir.EndpointId(value: "owns$name:second"),
            slot: skir.EndpointSlot.second,
            resource: _match(name),
            cardinality: skir.EndpointCardinality.many,
            onDelete: skir.RelationDeletePolicy.clear,
          ),
        ),
      );
      bindings.add(
        skir.EndpointBindingTemplate(
          endpoint: owner,
          containingResource: _template("Store"),
          valueOwner: _id("Store"),
          target: _match(name),
          containsCollection: true,
          relativePath: skir.RelativeFieldPattern(
            segments: [
              skir.FieldPatternSegment.createField(name: "owned$name"),
              skir.FieldPatternSegment.items,
            ],
          ),
        ),
      );
    }
    types.add(
      publishedType(
        _id("Store"),
        representation: skir.RepresentationTemplate.createRecord(
          form: skir.RecordForm.concrete,
          fields: [
            for (final field in fields.entries)
              skir.FieldDeclaration(
                owner: skir.FieldOwner(
                  definition: _id("Store"),
                  name: field.key,
                ),
                type: field.value,
                overrides: const [],
                fallback: null,
              ),
          ],
        ),
        fields: [
          for (final field in fields.entries)
            skir.EffectiveFieldTemplate(
              key: field.key,
              owner: skir.FieldOwner(definition: _id("Store"), name: field.key),
              type: field.value,
              rules: const [],
            ),
        ],
        display: defaultTypeDisplay("Store"),
      ),
    );
    return (types: types, relations: relations, bindings: bindings);
  }

  /// The record [name] starts with, prepared like any creation.
  skir.AuthoringRecord _prepared(AuthoringDocument document, String name) {
    final step = document.prepareStep(
      skir.PreparationOperation.createStart(
        catalog: generation,
        target: skir.PreparationTarget.createResource(
          id: skir.ResourceId(value: name),
          configuration: _selection(name),
        ),
        suppliedValue: null,
      ),
    );
    final content = switch (step) {
      skir.PrepareValueResult_readyWrapper(:final value) => value.content,
      skir.PrepareValueResult_needsInputWrapper(:final value) => value.content,
      _ => throw StateError("Fixture cannot initialize $name"),
    };
    return (content as skir.PreparedContent_recordWrapper).value;
  }

  /// The edit that creates the Library in an empty realm, as Realm provisions
  /// it before any Book is created.
  AuthoringEdit librarySeed() =>
      AuthoringEdit.fromDocument(document())
        ..create(library, _prepared(document(), "Library"));

  /// A realm holding only the Library.
  AuthoringDocument libraryDocument() => librarySeed().toDocument();

  AuthoringDocument document({bool existing = false}) {
    final realm = _realm();
    final catalog = CheckedEditorCatalog(
      skir.EditorCatalog(
        chainInputs: skir.ChainInputs.defaultInstance,
        // Resources read their name, so a test tells them apart as their
        // user does.
        resourceDisplays: [
          for (final (type, field) in [
            if (_store) ("Store", "name"),
            ("Book", "title"),
            ("Page", "name"),
          ])
            skir.ResourceDisplayFormulas(
              target: skir.ResourceMatch.wrapDefinition(_id(type)),
              label: skir.ExpressionNode.createInput(
                binding: configuredValueBindingId,
                path: editorRootPath.field(field),
              ),
              accent: skir.ExpressionNode.wrapLiteral(skir.DataValue.null_),
              icon: skir.ExpressionNode.wrapLiteral(skir.DataValue.null_),
            ),
        ],
        resourceOperations: const [],
        generation: generation,
        types: [..._types, ...realm.types],
        relations: [..._relations, ...realm.relations],
        // The realm root stays unpublished: the store is an ordinary owner,
        // so every resource it owns is creatable.
        realmRoot: _id("Realm"),
        gameValue: skir.TypeDefinitionId.defaultInstance,
        endpointBindings: [..._bindings, ...realm.bindings],
        presentations: const [],
        presentationMaterials: const [],
        configuration: const [],
        diagnostics: const [],
        capabilities: const [],
        recommendations: const [],
        roleFallbacks: const [],
      ),
    );
    var document = AuthoringDocument(
      catalog: catalog,
      entries: const {},
      links: const [],
    );
    if (_store) {
      document = (AuthoringEdit.fromDocument(
        document,
      )..create(store, _namedStore(document, store))).toDocument();
    }
    if (existing) {
      final edit = AuthoringEdit.fromDocument(document);
      for (final (id, name) in [(book, "Book"), (page, "Page")]) {
        final step = document.prepareStep(
          skir.PreparationOperation.createStart(
            catalog: generation,
            target: skir.PreparationTarget.createResource(
              id: id,
              configuration: _selection(name),
            ),
            suppliedValue: null,
          ),
        );
        final content = switch (step) {
          skir.PrepareValueResult_readyWrapper(:final value) => value.content,
          skir.PrepareValueResult_needsInputWrapper(:final value) =>
            value.content,
          _ => throw StateError("Fixture cannot initialize $name"),
        };
        edit.create(
          id,
          (content as skir.PreparedContent_recordWrapper).value.named(
            name == "Book" ? "title" : "name",
            id,
          ),
        );
      }
      final source = skir.ValueLocation(
        resource: page,
        path: skir.ValuePath(
          segments: [skir.PathSegment.createField(name: "book")],
        ),
      );
      final plan = (edit.linkPlans(
        catalog: catalog,
        source: source,
      ) as PortableLinkPlanReady).plans.single;
      edit.applyResolvedReference(
        edit.resolveReference(
          catalog: catalog,
          plan: plan,
          target: plan.targets.single,
        ),
      );
      document = edit.toDocument();
    }
    return document;
  }

  /// [document] with another empty store for each of [stores], each named
  /// by its id.
  AuthoringDocument withStores(
    AuthoringDocument document,
    Iterable<skir.ResourceId> stores,
  ) {
    final edit = AuthoringEdit.fromDocument(document);
    for (final id in stores) {
      edit.create(id, _namedStore(document, id));
    }
    return edit.toDocument();
  }

  /// An empty store named by its [id].
  skir.AuthoringRecord _namedStore(
    AuthoringDocument document,
    skir.ResourceId id,
  ) => _prepared(document, "Store").named("name", id);

  /// [document] with an unlinked Book for each of [books].
  AuthoringDocument withBooks(
    AuthoringDocument document,
    Iterable<skir.ResourceId> books,
  ) {
    final edit = AuthoringEdit.fromDocument(document);
    for (final id in books) {
      edit.create(id, _prepared(document, "Book").named("title", id));
    }
    return edit.toDocument();
  }

  /// The links of [document] besides the store ownership every creation of
  /// this fixture adds.
  Iterable<skir.LinkProjection> authoredLinks(AuthoringDocument document) =>
      document.links.where((link) => !link.contract.value.startsWith("owns"));
}

extension on skir.AuthoringRecord {
  /// This record with its [field] reading the value of [id], the label a
  /// fixture resource shows.
  skir.AuthoringRecord named(String field, skir.ResourceId id) =>
      skir.AuthoringRecord(
        types: const [],
        configuration: configuration,
        fields: [
          for (final value in fields)
            value.name == field
                ? skir.FieldValue(
                    name: field,
                    value: skir.DataValue.wrapStringValue(id.value),
                  )
                : value,
        ],
      );
}
