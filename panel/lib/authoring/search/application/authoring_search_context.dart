import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "authoring_search_context.freezed.dart";

const authoringTypeSelectorId = "type";

/// The filters that name no owner, whose keys no type can take.
final _ownKeys = {authoringTypeSelectorId, searchActionSelector.id};

/// Narrows a search to the types with this name and their subtypes, such as
/// `type:Dialogue`.
const authoringTypeSelector = KeyValueSelectorDefinition(
  id: authoringTypeSelectorId,
  key: "type:",
  multiplicity: QueryMultiplicity.single,
  value: QuerySelectorValue.sourceBacked(),
  name: "Type",
  icon: IconValue.iconify("material-symbols:category-outline"),
  description: "Only show one type",
);

/// The [values] of a filter that contain [partial], in alphabetical order.
/// Values with one name are one choice.
SearchSelectorCompletionResult authoringFilterCompletion(
  Iterable<SearchFilterValue> values,
  String partial,
) {
  final text = partial.toLowerCase();
  final named = <String, SearchFilterValue>{};
  for (final value in values) {
    final name = value.text.toLowerCase();
    if (!name.contains(text)) continue;
    named.update(
      name,
      (first) => first.detail == value.detail
          ? first
          : SearchFilterValue(
              first.text,
              kind: first.kind,
              detail: "In several places",
              icon: first.icon,
              color: first.color,
            ),
      ifAbsent: () => value,
    );
  }
  return SearchSelectorCompletionResult(
    values: [for (final name in named.keys.sorted()) named[name]!],
    exhaustive: true,
  );
}

extension NamedTypes on CheckedEditorCatalog {
  /// Every type a resource of [configuration] counts as, by its name.
  Map<skir.TypeDefinitionId, String> typeNames(
    skir.TypeSelection configuration,
  ) => {
    for (final definition in nominalDefinitions(configuration))
      definition: typeDefinitionName(definition),
  };

  /// The values of the `type:` filter for resources of [configurations]: their
  /// types and the kinds these belong to, such as Page for a sequence page.
  ///
  /// The most general kinds are the ones a place holds, such as the pages of a
  /// Book. What lies above them only matters to the code of an extension.
  Iterable<SearchFilterValue> typeFilterValues(
    Iterable<skir.TypeSelection> configurations,
  ) {
    final kinds = _heldKinds;
    final above = {for (final kind in kinds) ..._above(kind)};
    return {
      for (final configuration in configurations)
        ...nominalDefinitions(configuration),
    }.whereNot(above.contains).map((type) {
      final display = typeDisplay(type);
      final kind = _above(type).firstWhereOrNull(kinds.contains);
      return SearchFilterValue(
        typeDefinitionName(type),
        kind: kind == null ? "Type" : "${typeDefinitionName(kind)} type",
        detail: switch (display?.description.trim()) {
          null || "" => null,
          final description => description,
        },
        icon: display?.icon.iconValue,
        color: display?.color.toFlutterColor(),
      );
    });
  }

  /// The most general kinds of things a place holds.
  Set<skir.TypeDefinitionId> get _heldKinds => {
    for (final ownership in ownershipRelations)
      ?ownership.member.resource.definition,
  };

  /// What a [type] is one of in the place that holds it, such as a Page.
  String kindName(skir.TypeDefinitionId type) => typeDefinitionName(
    _above(type).firstWhereOrNull(_heldKinds.contains) ?? type,
  );

  Iterable<skir.TypeDefinitionId> _above(skir.TypeDefinitionId type) =>
      published(type)?.ancestorTemplates
          .map((ancestor) => ancestor.definition) ??
      const [];
}

/// One scope keyword for creating a type, such as `book:` for a page element:
/// the owner type's search key and the route from the created type up to it.
@freezed
abstract class ScopeSelector with _$ScopeSelector {
  const factory ScopeSelector({
    required String key,
    required OwnerRoute route,
  }) = _ScopeSelector;
}

extension CreationScopes on CheckedEditorCatalog {
  /// One selector per owner type above [configuration], nearest first. The
  /// realm root and its sections get none, since every resource is inside
  /// them. When two routes reach owners with one key, the nearer one wins.
  Iterable<ScopeSelector> scopeSelectors(
    skir.TypeSelection configuration,
  ) sync* {
    final keys = <String>{};
    for (final route in ownerRoutes(configuration)) {
      final owner = beginSelection(route.ownerRoot);
      if (isRealmRoot(owner) || isRealmSection(owner)) continue;
      final key = published(route.ownerRoot)?.searchKey;
      if (key == null || _ownKeys.contains(key) || !keys.add(key)) {
        continue;
      }
      yield ScopeSelector(key: key, route: route);
    }
  }

  /// The owner types a filter can name, by their search key, from the outside
  /// in: a Book comes before the pages in it.
  Map<String, skir.TypeDefinitionId> get ownerFilters {
    final owners = {
      for (final type in creatableTypes)
        for (final selector in scopeSelectors(beginSelection(type)))
          selector.key: selector.route.ownerRoot,
    };
    return Map.fromEntries(
      owners.entries.sortedBy<num>(
        (owner) => ownerRoutes(beginSelection(owner.value)).length,
      ),
    );
  }

  /// The filters of a search in a Realm: every kind of owner a resource can
  /// have, then `type:`.
  List<KeyValueSelectorDefinition> get filterSelectors => [
    for (final MapEntry(:key, value: owner) in ownerFilters.entries)
      KeyValueSelectorDefinition(
        id: key,
        key: "$key:",
        multiplicity: QueryMultiplicity.single,
        value: const QuerySelectorValue.sourceBacked(),
        name: typeDefinitionName(owner),
        icon: typeDisplay(owner)?.icon.iconValue,
        description:
            "Only show what is in one ${typeDefinitionName(owner).toLowerCase()}",
      ),
    authoringTypeSelector,
  ];
}

/// How one scope selector value of a creation query resolved, matching
/// resources of the owner type by their appearance label.
@freezed
sealed class ScopeResolution with _$ScopeResolution {
  const ScopeResolution._();

  /// Exactly one resource has the name, such as the one Book "Main story".
  const factory ScopeResolution.matched({
    required ScopeSelector selector,
    required String text,
    required skir.ResourceId target,
  }) = ScopeMatched;

  /// Several resources have the name, such as two Books named "Intro".
  /// Creation asks which one, offering only these.
  const factory ScopeResolution.ambiguous({
    required ScopeSelector selector,
    required String text,
    required Set<skir.ResourceId> candidates,
  }) = ScopeAmbiguous;

  /// No resource of the owner type has the name.
  const factory ScopeResolution.unmatched({
    required ScopeSelector selector,
    required String text,
  }) = ScopeUnmatched;

  /// Resources have the name, and none of them can own the created one, such
  /// as a page for people when an objective is created.
  const factory ScopeResolution.unfit({
    required ScopeSelector selector,
    required String text,
  }) = ScopeUnfit;

  /// The constraint this resolution puts on the created resource, or null
  /// when nothing matched or fits.
  CreationReferenceConstraint? get constraint => switch (this) {
    ScopeMatched(:final selector, :final target) => CreationReferenceConstraint(
      route: selector.route.endpoints,
      targets: {target},
    ),
    ScopeAmbiguous(:final selector, :final candidates) =>
      CreationReferenceConstraint(
        route: selector.route.endpoints,
        targets: candidates,
      ),
    ScopeUnmatched() || ScopeUnfit() => null,
  };
}

/// The creation context a query asks for, or the scope values it cannot meet.
@freezed
sealed class CreationQueryOutcome with _$CreationQueryOutcome {
  /// Every scope value names at least one resource. Ambiguous values leave a
  /// choice among their candidates to the creation.
  const factory CreationQueryOutcome.scoped(CreationContext context) =
      CreationScoped;

  /// Scope values that name no resource, such as `book:Missing`.
  const factory CreationQueryOutcome.unmatched(List<ScopeUnmatched> scopes) =
      CreationScopeUnmatched;

  /// A place the query names cannot own what would be created.
  const factory CreationQueryOutcome.unfit() = CreationUnfit;
}

/// Resources by type and name, asked once for every type a search offers. A
/// document never changes.
final _namedResources =
    Expando<Map<(skir.TypeDefinitionId, String?), Set<skir.ResourceId>>>();

extension CreationContexts on AuthoringDocument {
  /// Resolves the scope selectors of [configuration] that [query] sets, keyed
  /// by search key. A value narrows to resources inside the resources that
  /// the other values name, so `book:"Main story" page:Intro` picks the Intro
  /// of that Book.
  List<ScopeResolution> resolveScopes(
    skir.TypeSelection configuration,
    Map<String, String> query,
  ) {
    final selectors = [
      for (final selector in catalog.scopeSelectors(configuration))
        if (query.containsKey(selector.key)) selector,
    ];
    final candidates = _narrowed({
      for (final selector in selectors)
        selector: _named(selector.route.ownerRoot, query[selector.key]),
    });
    return [
      for (final selector in selectors)
        switch (_owning(selector, candidates[selector]!, [configuration])) {
          _ when candidates[selector]!.isEmpty => ScopeResolution.unmatched(
            selector: selector,
            text: query[selector.key]!,
          ),
          final matches when matches.isEmpty => ScopeResolution.unfit(
            selector: selector,
            text: query[selector.key]!,
          ),
          final matches when matches.length == 1 => ScopeResolution.matched(
            selector: selector,
            text: query[selector.key]!,
            target: matches.single,
          ),
          final matches => ScopeResolution.ambiguous(
            selector: selector,
            text: query[selector.key]!,
            candidates: matches,
          ),
        },
    ];
  }

  /// The [candidates] of [selector] that can own one of [members]. Only the
  /// nearest owner decides that. One further out holds it through another.
  Set<skir.ResourceId> _owning(
    ScopeSelector selector,
    Set<skir.ResourceId> candidates,
    Iterable<skir.TypeSelection> members,
  ) {
    final endpoint = selector.route.endpoints.singleOrNull;
    final ownership = catalog.ownershipRelations.firstWhereOrNull(
      (ownership) => ownership.member.id == endpoint,
    );
    if (ownership == null) return candidates;
    final owning = <skir.TypeSelection, bool>{};
    return {
      for (final candidate in candidates)
        if (resource(candidate)?.configuration case final owner?
            when owning[owner] ??= members.any(
              (member) => catalog.canOwn(owner, ownership, member),
            ))
          candidate,
    };
  }

  /// Keeps the [candidates] of each selector that are inside the candidates of
  /// the selectors above it. A selector without candidates narrows nothing.
  Map<ScopeSelector, Set<skir.ResourceId>> _narrowed(
    Map<ScopeSelector, Set<skir.ResourceId>> candidates,
  ) {
    final narrowed = {...candidates};
    // Outer owners narrow first, so each value narrows by already narrowed
    // owners above it.
    final outermostFirst = candidates.keys.sortedBy<num>(
      (selector) => -selector.route.endpoints.length,
    );
    for (final inner in outermostFirst) {
      for (final outer in candidates.keys) {
        final remainder = _routeBeyond(
          inner.route.endpoints,
          outer.route.endpoints,
        );
        final targets = narrowed[outer]!;
        if (remainder == null || targets.isEmpty) continue;
        narrowed[inner] = {
          for (final candidate in narrowed[inner]!)
            if (_reaches(this, catalog, candidate, remainder, targets))
              candidate,
        };
      }
    }
    return narrowed;
  }

  /// The values of the creation filter [selectorId] that go with the [others]
  /// in the query: names of types for `type:`, and of owners for a scope
  /// keyword.
  Iterable<SearchFilterValue> creationFilterValues(
    String selectorId,
    SearchQueryContext others,
  ) {
    final query = others.selectorValues;
    final configurations = [
      for (final type in catalog.creatableTypes)
        if (catalog.beginSelection(type) case final configuration
            when others.matchesCreationType(catalog, configuration) &&
                others.matchesCreationScopes(catalog, configuration) &&
                creationContext(configuration, query) is! CreationUnfit)
          configuration,
    ];
    if (selectorId == authoringTypeSelectorId) {
      return catalog.typeFilterValues(configurations);
    }

    // Most types live in the same owners, which are looked through once.
    final scopes = EqualityMap<List<ScopeSelector>, List<skir.TypeSelection>>(
      const ListEquality(),
    );
    for (final configuration in configurations) {
      scopes
          .putIfAbsent([
            for (final selector in catalog.scopeSelectors(configuration))
              if (selector.key == selectorId || query.containsKey(selector.key))
                selector,
          ], () => [])
          .add(configuration);
    }
    return {
      for (final MapEntry(key: selectors, value: members) in scopes.entries)
        for (final MapEntry(key: selector, value: owners) in _narrowed({
          for (final selector in selectors)
            selector: _named(
              selector.route.ownerRoot,
              selector.key == selectorId ? null : query[selector.key],
            ),
        }).entries)
          if (selector.key == selectorId) ..._owning(selector, owners, members),
    }.map(ownerFilterValue);
  }

  /// The resource [id] as a value of the filter for its kind of owner.
  SearchFilterValue ownerFilterValue(skir.ResourceId id) {
    final record = resource(id)!;
    final appearance = catalog.appearanceOf(record);
    final around = relations
        .ownerPath(id)
        .owners
        .map(resource)
        .nonNulls
        .where(
          (owner) =>
              !catalog.isRealmRoot(owner.configuration) &&
              !catalog.isRealmSection(owner.configuration),
        )
        .firstOrNull;
    return SearchFilterValue(
      appearance.label,
      kind: catalog.typeSelectionName(record.configuration),
      detail: around == null
          ? null
          : "In ${catalog.appearanceOf(around).label}",
      icon: appearance.icon.iconValue,
      color: appearance.accentColor,
    );
  }

  /// The filter for the place [id] is in: its outermost owner that a filter can
  /// name, such as the Book of a page. A Book is in itself.
  SearchFilter? placeFilter(skir.ResourceId id) {
    for (final place in [id, ...relations.ownerPath(id).owners].reversed) {
      if (_ownerKey(place) != null) return ownerFilter(place);
    }
    return null;
  }

  /// The filter that names [id] itself, null when its kind of owner has none.
  SearchFilter? ownerFilter(skir.ResourceId id) {
    final key = _ownerKey(id);
    if (key == null) return null;
    final value = ownerFilterValue(id);
    // The query language has no way to write a name with both quotes.
    if (quotes.every(value.text.contains)) return null;
    return SearchFilter(
      catalog.filterSelectors.firstWhere((filter) => filter.id == key),
      value,
    );
  }

  /// The key of the filter for owners like [id].
  String? _ownerKey(skir.ResourceId id) {
    final record = resource(id);
    if (record == null) return null;
    final kinds = catalog.nominalDefinitions(record.configuration);
    return catalog.ownerFilters.entries
        .firstWhereOrNull((owner) => kinds.contains(owner.value))
        ?.key;
  }

  /// The owners the filters of [query] leave, whose contents a search is about.
  /// Null when it names no owner, and empty when nothing meets all of them.
  Set<skir.ResourceId>? filteredOwners(SearchQueryContext query) {
    final named = _namedOwners(query);
    if (named.isEmpty) return null;
    return {
      for (final owners in named.values)
        for (final owner in owners)
          if (named.values.every((others) => _isIn(owner, others))) owner,
    };
  }

  /// The resources that each owner filter of [query] names.
  Map<String, Set<skir.ResourceId>> _namedOwners(SearchQueryContext query) => {
    for (final MapEntry(:key, value: type) in catalog.ownerFilters.entries)
      if (query.hasSelector(key))
        key: switch (query.selectorValues[key]) {
          null => const {},
          final name => _named(type, name),
        },
  };

  /// Whether [id] is one of [places] or inside one.
  bool _isIn(skir.ResourceId id, Set<skir.ResourceId> places) =>
      places.contains(id) ||
      relations.ownerPath(id).owners.any(places.contains);

  /// The values of the filter [selectorId] that find some resource together
  /// with the [others] in the query.
  Iterable<SearchFilterValue> resourceFilterValues(
    String selectorId,
    SearchQueryContext others,
  ) {
    if (selectorId == authoringTypeSelectorId) {
      final owners = filteredOwners(others);
      return catalog.typeFilterValues({
        for (final entry in entries.values)
          if (owners == null || _isIn(entry.id, owners))
            if (entry.content.configuration case final configuration
                when !catalog.isRealmRoot(configuration) &&
                    !catalog.isRealmSection(configuration))
              configuration,
      });
    }
    final type = catalog.ownerFilters[selectorId];
    if (type == null) return const [];
    final named = _namedOwners(others).values;
    final around = [
      for (final owners in named)
        {for (final owner in owners) ...relations.ownerPath(owner).owners},
    ];
    return _named(type, null)
        .where(
          (id) => named.indexed.every(
            (other) => _isIn(id, other.$2) || around[other.$1].contains(id),
          ),
        )
        .map(ownerFilterValue);
  }

  /// The context for creating [configuration] scoped by [query], preferring
  /// [preferredResources] wherever the query leaves a destination open.
  CreationQueryOutcome creationContext(
    skir.TypeSelection configuration,
    Map<String, String> query, {
    List<skir.ResourceId> preferredResources = const [],
  }) {
    final resolutions = resolveScopes(configuration, query);
    final unmatched = resolutions.whereType<ScopeUnmatched>().toList();
    if (unmatched.isNotEmpty) return CreationQueryOutcome.unmatched(unmatched);
    if (resolutions.any((resolution) => resolution is ScopeUnfit)) {
      return const CreationQueryOutcome.unfit();
    }
    return CreationQueryOutcome.scoped(
      CreationContext(
        preferredResources: preferredResources,
        constraints: resolutions
            .map((resolution) => resolution.constraint!)
            .toList(),
      ),
    );
  }

  /// Resources of [type] whose appearance label is [text], ignoring case, or
  /// all of them without a [text].
  Set<skir.ResourceId> _named(skir.TypeDefinitionId type, String? text) {
    final name = text?.toLowerCase();
    return (_namedResources[this] ??= {})[(type, name)] ??= Set.unmodifiable({
      for (final entry in entries.values)
        if (catalog
                .nominalDefinitions(entry.content.configuration)
                .contains(type) &&
            (name == null ||
                catalog.appearanceOf(entry.content).label.toLowerCase() ==
                    name))
          entry.id,
    });
  }
}

/// The endpoints [outer] follows after [inner], when [outer] continues past
/// [inner]'s owner, such as the page to Book step after an element's page.
List<skir.EndpointId>? _routeBeyond(
  List<skir.EndpointId> inner,
  List<skir.EndpointId> outer,
) {
  if (outer.length <= inner.length) return null;
  for (var index = 0; index < inner.length; index++) {
    if (inner[index] != outer[index]) return null;
  }
  return outer.sublist(inner.length);
}

/// A path from the requested resource through [route] to one of [targets].
/// Several targets leave the choice among them to the creation.
@freezed
abstract class CreationReferenceConstraint with _$CreationReferenceConstraint {
  const factory CreationReferenceConstraint({
    required List<skir.EndpointId> route,
    required Set<skir.ResourceId> targets,
  }) = _CreationReferenceConstraint;
}

/// Explicit requirements take precedence over compatible ambient resources.
@freezed
abstract class CreationContext with _$CreationContext {
  const factory CreationContext({
    @Default([]) List<CreationReferenceConstraint> constraints,
    @Default([]) List<skir.ResourceId> preferredResources,
  }) = _CreationContext;

  const CreationContext._();

  CreationContext through(skir.EndpointId endpoint) => copyWith(
    constraints: [
      for (final constraint in constraints)
        if (constraint.route.firstOrNull == endpoint &&
            constraint.route.length > 1)
          constraint.copyWith(route: constraint.route.skip(1).toList()),
    ],
  );

  /// The destinations every constraint ending at [endpoint] allows, or null
  /// when no constraint ends there.
  Set<skir.ResourceId>? allowedTargets(skir.EndpointId endpoint) {
    Set<skir.ResourceId>? allowed;
    for (final constraint in constraints) {
      if (constraint.route.length != 1 || constraint.route.single != endpoint) {
        continue;
      }
      allowed = allowed == null
          ? constraint.targets
          : allowed.intersection(constraint.targets);
    }
    return allowed;
  }

  bool accepts(
    skir.ResourceId resource,
    PortableAuthoringView view,
    CheckedEditorCatalog catalog,
  ) => constraints.every(
    (constraint) =>
        _reaches(view, catalog, resource, constraint.route, constraint.targets),
  );
}

/// Whether following [route] from [source] through the links in [view] ends
/// at one of [targets]. Each endpoint is the side [source] links through.
bool _reaches(
  PortableAuthoringView view,
  CheckedEditorCatalog catalog,
  skir.ResourceId source,
  List<skir.EndpointId> route,
  Set<skir.ResourceId> targets,
) {
  if (route.isEmpty) return targets.contains(source);
  final relation = catalog.snapshot.relations
      .where(
        (relation) =>
            relation.first.id == route.first ||
            relation.second.id == route.first,
      )
      .singleOrNull;
  if (relation == null) return false;
  final first = relation.first.id == route.first;
  return view.links
      .where(
        (link) =>
            link.contract == relation.id &&
            (first ? link.first : link.second) == source,
      )
      .any(
        (link) => _reaches(
          view,
          catalog,
          first ? link.second : link.first,
          route.skip(1).toList(),
          targets,
        ),
      );
}

extension AuthoringQueryOperations on SearchQueryContext {
  bool hasSelector(String selectorId) =>
      selectors.any((selector) => selector.selectorId == selectorId);

  /// The one value of each selector set in this query, by selector id.
  /// Selectors given conflicting values are left out.
  Map<String, String> get selectorValues => {
    for (final id in selectors.map((selector) => selector.selectorId).toSet())
      id: ?_singleSelectorValue(id),
  };

  bool matchesCreationType(
    CheckedEditorCatalog catalog,
    skir.TypeSelection configuration,
  ) {
    final requested = _singleSelectorValue(authoringTypeSelectorId)
        ?.toLowerCase();
    if (requested == null) return !hasSelector(authoringTypeSelectorId);
    return catalog
        .typeNames(configuration)
        .values
        .any((name) => name.toLowerCase() == requested);
  }

  /// Whether [configuration] offers a scope selector for every scope keyword
  /// in this query, so `book:` hides types that never live in a Book.
  bool matchesCreationScopes(
    CheckedEditorCatalog catalog,
    skir.TypeSelection configuration,
  ) {
    final offered = {
      for (final selector in catalog.scopeSelectors(configuration))
        selector.key,
    };
    return selectors.every(
      (selector) =>
          _ownKeys.contains(selector.selectorId) ||
          offered.contains(selector.selectorId),
    );
  }

  String? _singleSelectorValue(String selectorId) => selectors
      .where((selector) => selector.selectorId == selectorId)
      .map((selector) => selector.value)
      .nonNulls
      .toSet()
      .singleOrNull;
}
