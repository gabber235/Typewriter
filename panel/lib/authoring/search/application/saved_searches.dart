import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Leaves what a saved search finds, such as `saved:"Winter quests"`.
const savedSearchSelector = KeyValueSelectorDefinition(
  id: "saved",
  key: "saved:",
  value: QuerySelectorValue.sourceBacked(),
  name: "Saved search",
  icon: IconValue.iconify("material-symbols:manage-search"),
  description: "Only show what a saved search finds",
);

/// The resource that holds a filter under a name, as Kotlin declares it.
final savedSearchTypeId = _declared("c24e8b6fd1a7493e95b30c7fa6e81d49");
final _filterTypeId = _declared("0b9d5e27c8f144a3b6e2719ad04cf358");

// The relations a filter links with.
const _places = "96f2ab3d7e054c18b0c7d45fe8a16e73";
const _targets = "d57b08e4a1cf4396975ea20c6f3d81bb";
const _searches = "3190ce7ab46f4d2fa5d8e61c07fb9b82";

const _filterField = "filter";
const _narrowsField = "narrows";
const _nameField = "name";

skir.TypeDefinitionId _declared(String id) => skir.TypeDefinitionId(
  typeId: skir.TypeId.createDeclared(value: id),
  revision: 1,
);

/// The parts of a stored filter.
enum _FilterPart {
  type("OfType"),
  within("Within"),
  linked("Linked"),
  saved("Saved"),
  all("All"),
  any("AnyOf"),
  not("Not");

  const _FilterPart(this.caseName);

  final String caseName;

  skir.TypeDefinitionId get id => skir.TypeDefinitionId(
    typeId: skir.TypeId.createMember(
      owner: _filterTypeId.typeId,
      name: caseName,
    ),
    revision: _filterTypeId.revision,
  );

  static _FilterPart? of(skir.TypeDefinitionId? id) =>
      values.firstWhereOrNull((part) => part.id == id);
}

final _nothing = skir.ResourceFilter.wrapAny(const []);

extension SavedSearches on AuthoringDocument {
  bool isSavedSearch(skir.ResourceId id) => switch (resource(id)) {
    final record? =>
      catalog
          .nominalDefinitions(record.configuration)
          .contains(savedSearchTypeId),
    null => false,
  };

  /// What the saved search [id] asks for by itself, and the search it looks
  /// inside of. Null when that is no saved search.
  ({skir.ResourceFilter filter, skir.ResourceId? narrows})? savedSearch(
    skir.ResourceId id,
  ) {
    if (!isSavedSearch(id)) return null;
    final fields = resource(id)!.fields;
    return (
      filter: _readFilter(fields.findByKey(_filterField)?.value),
      narrows: fields
          .findByKey(_narrowsField)
          ?.value
          .authoredLink
          ?.target
          .resource,
    );
  }
}

/// A stored filter as one to read with. A part that is not filled in, or whose
/// link lost its target, matches nothing.
skir.ResourceFilter _readFilter(skir.DataValue? stored) {
  final payload = stored?.authoredPayload;
  if (payload is! skir.DataValue_recordWrapper) return _nothing;
  skir.DataValue? field(String name) =>
      payload.value.fields.findByKey(name)?.value;
  List<skir.ResourceFilter> parts() => [
    for (final item in field("parts")?.authoredItems ?? const <skir.ListItem>[])
      _readFilter(item.value),
  ];
  Iterable<skir.EndpointId> ends(String name) => [
    for (final item in field(name)?.authoredItems ?? const <skir.ListItem>[])
      if (item.value.authoredString case final end?)
        skir.EndpointId(value: end),
  ];
  skir.ResourceFilter linked(
    String name,
    skir.ResourceFilter Function(skir.ResourceId target) filter,
  ) => switch (field(name)?.authoredLink) {
    final link? => filter(link.target.resource),
    null => _nothing,
  };
  return switch (_FilterPart.of(stored?.authoredActualType?.definition)) {
    _FilterPart.type => switch (_readType(field("type")?.authoredString)) {
      final type? => skir.ResourceFilter.wrapType(type),
      null => _nothing,
    },
    _FilterPart.within => linked("place", skir.ResourceFilter.wrapWithin),
    _FilterPart.linked => linked(
      "target",
      (target) => skir.ResourceFilter.createLinks(
        target: target,
        ends: ends("ends"),
        through: ends("through"),
      ),
    ),
    _FilterPart.saved => linked("search", skir.ResourceFilter.wrapSaved),
    _FilterPart.all => skir.ResourceFilter.wrapAll(parts()),
    _FilterPart.any => skir.ResourceFilter.wrapAny(parts()),
    _FilterPart.not => skir.ResourceFilter.createNot(
      filter: _readFilter(field("part")),
    ),
    null => _nothing,
  };
}

skir.TypeDefinitionId? _readType(String? stored) {
  if (stored == null) return null;
  try {
    return skir.TypeDefinitionId.serializer.fromJsonCode(stored);
  } on FormatException {
    return null;
  }
}

extension StoredFilters on CheckedEditorCatalog {
  /// [filter] as a saved search stores it, or null when the catalog has no
  /// saved searches.
  skir.DataValue? storedFilter(skir.ResourceFilter filter) =>
      published(savedSearchTypeId) == null ? null : _store(filter);

  skir.DataValue _store(skir.ResourceFilter filter) => switch (filter) {
    skir.ResourceFilter_typeWrapper(:final value) => _part(_FilterPart.type, {
      "type": skir.DataValue.wrapStringValue(
        skir.TypeDefinitionId.serializer.toJsonCode(value),
      ),
    }),
    skir.ResourceFilter_withinWrapper(:final value) => _part(
      _FilterPart.within,
      {"place": _link(_places, value)},
    ),
    skir.ResourceFilter_linksWrapper(:final value) => _part(
      _FilterPart.linked,
      {
        "target": _link(_targets, value.target),
        "ends": _ends(value.ends),
        "through": _ends(value.through),
      },
    ),
    skir.ResourceFilter_savedWrapper(:final value) => _part(_FilterPart.saved, {
      "search": _link(_searches, value),
    }),
    skir.ResourceFilter_allWrapper(:final value) => _part(_FilterPart.all, {
      "parts": _items(value.map(_store)),
    }),
    skir.ResourceFilter_anyWrapper(:final value) => _part(_FilterPart.any, {
      "parts": _items(value.map(_store)),
    }),
    skir.ResourceFilter_notWrapper(:final value) => _part(_FilterPart.not, {
      "part": _store(value.filter),
    }),
    skir.ResourceFilter_unknown() => _part(_FilterPart.any, {
      "parts": _items(const []),
    }),
  };

  /// A stored [part] with [values]. A field whose type wraps its value, such as
  /// a list or a link, gets that type here.
  skir.DataValue _part(_FilterPart part, Map<String, skir.DataValue> values) {
    final types = {
      for (final field in fields(beginSelection(part.id)))
        field.template.key: namedUse(field.type),
    };
    return skir.DataValue.createNamed(
      actualType: skir.NamedTypeUse(definition: part.id, arguments: const []),
      payload: skir.DataValue.createRecord(
        fields: [
          for (final MapEntry(:key, :value) in values.entries)
            skir.FieldValue(
              name: key,
              value: switch (types[key]) {
                final type? when value is! skir.DataValue_namedWrapper =>
                  skir.DataValue.createNamed(actualType: type, payload: value),
                _ => value,
              },
            ),
        ],
      ),
    );
  }

  /// A link of the filter to [target], from its end of [relation].
  skir.DataValue _link(String relation, skir.ResourceId target) =>
      skir.DataValue.createLink(
        endpoint: skir.EndpointId(value: "$relation:first"),
        target: skir.LinkTarget(resource: target, opposite: null, inlet: null),
      );

  skir.DataValue _ends(Iterable<skir.EndpointId> ends) =>
      _items(ends.map((end) => skir.DataValue.wrapStringValue(end.value)));

  skir.DataValue _items(Iterable<skir.DataValue> values) =>
      skir.DataValue.createListValue(
        items: [
          for (final value in values)
            skir.ListItem(
              id: skir.ItemId(value: "panel:filter:${const Uuid().v4()}"),
              value: value,
            ),
        ],
      );
}

/// Keeps the filters of the search bar as a saved search.
const saveAction = SearchAction(
  "Save",
  icon: "material-symbols:bookmark-add-outline-rounded",
  description: "The filters of this search, to use again",
);

const saveSearchResultType = SearchResultType(
  id: "authoring.search.save",
  rowRendererId: "authoring.search.save",
  label: "Save this search",
);

const saveSearchCommandId = SearchCommandId("authoring.search.save");

/// The filters in the search bar, ready to save. The words beside them become
/// the [name], since a saved search holds no words.
@immutable
final class SavableSearch {
  const SavableSearch({required this.name, required this.filters});

  static SavableSearch? of(SearchQueryContext query) {
    final filters = query.selectorExpression?.withoutActions;
    if (filters == null) return null;
    final words = query.normalizedQuery.trim();
    return SavableSearch(
      name: words.isNotEmpty
          ? words
          : filters.selectors
                .map((selector) => selector.value)
                .nonNulls
                .toSet()
                .join(", "),
      filters: filters,
    );
  }

  final String name;
  final SearchSelectorExpression filters;
}

/// Offers to save the filters of the search bar, whenever it holds one.
final class SaveSearchSource implements SearchSource {
  /// Takes every filter of the Realm, since a search reaches only the sources
  /// that know all of its filters.
  SaveSearchSource(this.ref)
    : selectors = List.unmodifiable([
        ...?ref
            .read(selectedWorkingAuthoringDocumentProvider)
            .value
            ?.catalog
            .resourceFilterSelectors,
      ]);

  final Ref ref;
  final _snapshots = StreamController<SearchSourceSnapshot>.broadcast(
    sync: true,
  );
  SearchQueryContext _query = SearchQueryContext.empty;
  ProviderSubscription<AsyncValue<AuthoringDocument>>? _working;

  @override
  Stream<SearchSourceSnapshot> get snapshots => _snapshots.stream;

  @override
  final List<QuerySelectorDefinition> selectors;

  @override
  void initialize(SearchQueryContext context) {
    _working = ref.listen(
      selectedWorkingAuthoringDocumentProvider,
      (_, _) => _publish(),
    );
    search(context);
  }

  @override
  void search(SearchQueryContext context) {
    _query = context;
    _publish();
  }

  void _publish() {
    final catalog = ref
        .read(selectedWorkingAuthoringDocumentProvider)
        .value
        ?.catalog;
    final search = catalog?.creatableTypes.contains(savedSearchTypeId) ?? false
        ? SavableSearch.of(_query)
        : null;
    _snapshots.add(
      SearchSourceSnapshot.ready(
        nodes: [
          if (search != null)
            SearchNode.result(
              result: SearchResult(
                id: saveSearchResultType.id,
                type: saveSearchResultType,
                title: saveSearchResultType.label,
                payload: search,
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _working?.close();
    unawaited(_snapshots.close());
  }
}

SearchCommand saveSearchCommand({
  required Ref ref,
  required AuthoringScope scope,
}) => SearchCommand.single<SavableSearch>(
  id: saveSearchCommandId,
  presentation: saveAction.presentation,
  matcher: const SearchResultMatcher(saveSearchResultType),
  execute: (execution, search, target) async {
    final document = ref.read(realmEditingProvider(scope)).document;
    final configuration = document.catalog.beginSelection(savedSearchTypeId);
    final filter = document.catalog.storedFilter(
      document.resourceFilter(search.filters),
    );
    final place = document.creationContext(configuration, const {});
    if (filter == null || place is! CreationScoped) {
      return const SearchCommandResult.failed(
        message: "This Realm has no place for saved searches.",
      );
    }
    final creation = ref.read(resourceCreationProvider(scope));
    final intent = creation.beginNavigation();
    final created = await execution.prompts.show(
      (context) => creation.create(
        context: context,
        request: ResourceCreationRequest(
          type: savedSearchTypeId,
          configuration: configuration,
          supplied: [
            skir.FieldValue(
              name: _nameField,
              value: skir.DataValue.wrapStringValue(search.name),
            ),
            skir.FieldValue(name: _filterField, value: filter),
          ],
        ),
        creationContext: place.context,
      ),
    );
    if (created == null) return const SearchCommandResult.cancelled();
    return SearchCommandResult.completed(
      hostEffects: [
        RevealCreatedAuthoringResourceEffect(resource: created, intent: intent),
      ],
    );
  },
);
