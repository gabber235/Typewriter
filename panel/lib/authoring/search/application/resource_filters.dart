import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A word of the search bar for what links to a resource, such as `tag:` for
/// what is tagged. The catalog's own links make it.
@immutable
final class LinkWord {
  const LinkWord({
    required this.key,
    required this.name,
    required this.icon,
    required this.ends,
  });

  final String key;
  final String name;
  final IconValue? icon;

  /// The ends that hold such a link, with the type each one links to.
  final Map<skir.EndpointId, skir.TypeDefinitionId> ends;

  KeyValueSelectorDefinition get selector => KeyValueSelectorDefinition(
    id: key,
    key: "$key:",
    value: const QuerySelectorValue.sourceBacked(),
    name: name,
    icon: icon,
    description: "Only show what links to one ${name.toLowerCase()}",
  );
}

final _linkWords = Expando<Map<String, LinkWord>>();

extension LinkWords on CheckedEditorCatalog {
  /// One word for every kind of resource that marks others, by its search key.
  ///
  /// A kind marks what links to it when the Realm keeps it in a section, where
  /// it belongs to nothing else, such as the tags and the states of a quest
  /// board. A link to something inside a page or another place says what a
  /// resource refers to, not how to find it. A saved search asks about others
  /// and is not about them, so its links get no word. Derived once per catalog.
  Map<String, LinkWord> get linkWords =>
      _linkWords[this] ??= Map.unmodifiable(_findLinkWords());

  /// The filters of a search over the resources of a Realm.
  List<KeyValueSelectorDefinition> get resourceFilterSelectors => [
    for (final selector in filterSelectors)
      if (selector.id != authoringTypeSelectorId) selector,
    for (final word in linkWords.values) word.selector,
    if (published(savedSearchTypeId) != null) savedSearchSelector,
    authoringTypeSelector,
  ];

  Map<String, LinkWord> _findLinkWords() {
    final unlinked = {
      for (final relation in snapshot.relations)
        if (!relation.linksResources) ...{
          relation.first.id,
          relation.second.id,
        },
    };
    final places = {...ownerFilters.keys, ...reservedFilterKeys};
    final words = <String, LinkWord>{};
    for (final type in creatableTypes) {
      if (type == savedSearchTypeId) continue;
      for (final binding in endpointBindings(beginSelection(type))) {
        final end = binding.template.endpoint;
        final target = binding.template.target.definition;
        if (target == null || unlinked.contains(end) || !_marks(target)) {
          continue;
        }
        final key = published(target)?.searchKey;
        if (key == null || places.contains(key)) continue;
        words[key] = LinkWord(
          key: key,
          name: words[key]?.name ?? typeDefinitionName(target),
          icon: words[key]?.icon ?? typeDisplay(target)?.icon.iconValue,
          ends: {...?words[key]?.ends, end: target},
        );
      }
    }
    return words;
  }

  /// Whether nothing but a section of the Realm can own a resource of [type].
  bool _marks(skir.TypeDefinitionId type) {
    final owners = ownerRoutes(beginSelection(type));
    return owners.isNotEmpty &&
        owners.every((route) {
          final owner = beginSelection(route.ownerRoot);
          return isRealmSection(owner) || isRealmRoot(owner);
        });
  }

  /// The ends through which a resource of [type] links to its parents: those of
  /// a relation between resources of its own kind that never loops. A relation
  /// that such a resource holds at both ends does not say which end is above.
  Set<skir.EndpointId> _parentEnds(skir.TypeSelection type) {
    final held = {
      for (final binding in endpointBindings(type)) binding.template.endpoint,
    };
    return {
      for (final relation in snapshot.relations)
        if (relation.families.contains(skir.acyclicRelationFamily) &&
            relation.linksResources &&
            endpointAdmits(relation.first, type.definition) &&
            endpointAdmits(relation.second, type.definition) &&
            held.contains(relation.first.id) !=
                held.contains(relation.second.id))
          if (held.contains(relation.first.id))
            relation.first.id
          else
            relation.second.id,
    };
  }
}

final _nothing = skir.ResourceFilter.wrapAny(const []);

/// The filter that keeps what one of [filters] keeps.
skir.ResourceFilter _anyOf(List<skir.ResourceFilter> filters) =>
    filters.length == 1 ? filters.single : skir.ResourceFilter.wrapAny(filters);

extension ResourceFilters on AuthoringDocument {
  /// What [expression] of the search bar asks for. A name that nothing here has
  /// matches nothing, and a name that several resources have means any of them.
  skir.ResourceFilter resourceFilter(SearchSelectorExpression expression) =>
      switch (expression) {
        SearchSelectorLeafExpression(:final selector) => _named(selector),
        SearchSelectorNotExpression(
          expression: SearchSelectorNotExpression(:final expression),
        ) =>
          resourceFilter(expression),
        SearchSelectorNotExpression(:final expression) =>
          skir.ResourceFilter.createNot(filter: resourceFilter(expression)),
        SearchSelectorBinaryExpression(operator: SearchSelectorOperator.and) =>
          skir.ResourceFilter.wrapAll(
            expression.operands.map(resourceFilter).toList(),
          ),
        SearchSelectorBinaryExpression(operator: SearchSelectorOperator.or) =>
          skir.ResourceFilter.wrapAny(
            expression.operands.map(resourceFilter).toList(),
          ),
      };

  skir.ResourceFilter _named(SearchParsedSelector selector) {
    final value = selector.value;
    if (value == null) return _nothing;
    final id = selector.selectorId;
    // Everything here can be opened, and nothing here is still to be created.
    if (id == searchActionSelector.id) {
      return value.toLowerCase() == openAction.label.toLowerCase()
          ? skir.ResourceFilter.wrapAll(const [])
          : _nothing;
    }
    if (id == savedSearchSelector.id) {
      return _anyOf([
        for (final search in resourcesNamed(savedSearchTypeId, value))
          skir.ResourceFilter.wrapSaved(search),
      ]);
    }
    if (id == authoringTypeSelectorId) {
      return _anyOf([
        for (final MapEntry(key: type, value: name) in _typeNames.entries)
          if (name.toLowerCase() == value.toLowerCase())
            skir.ResourceFilter.wrapType(type),
      ]);
    }
    if (catalog.ownerFilters[id] case final owner?) {
      return _anyOf([
        for (final place in resourcesNamed(owner, value))
          skir.ResourceFilter.wrapWithin(place),
      ]);
    }
    final word = catalog.linkWords[id];
    if (word == null) return _nothing;
    return _anyOf([
      for (final target in {
        for (final type in word.ends.values.toSet())
          ...resourcesNamed(type, value),
      })
        skir.ResourceFilter.createLinks(
          ends: _endsTo(word, target).toList(),
          target: target,
          through: catalog
              ._parentEnds(resource(target)!.configuration)
              .toList(),
        ),
    ]);
  }

  /// Whether the filters of [query] name [place] itself, and no other place it
  /// is not in.
  bool isNamedPlace(skir.ResourceId place, SearchQueryContext query) {
    final named = [
      for (final selector in query.selectors)
        if (catalog.ownerFilters.containsKey(selector.selectorId))
          _named(selector),
    ];
    return named.any(
          (filter) => switch (filter) {
            skir.ResourceFilter_withinWrapper(:final value) => value == place,
            skir.ResourceFilter_anyWrapper(:final value) => value.contains(
              skir.ResourceFilter.wrapWithin(place),
            ),
            _ => false,
          },
        ) &&
        resourcesMatching(skir.ResourceFilter.wrapAll(named)).contains(place);
  }

  /// The ends of [word] that can link to [target].
  Iterable<skir.EndpointId> _endsTo(LinkWord word, skir.ResourceId target) {
    final kinds = catalog.nominalDefinitions(resource(target)!.configuration);
    return word.ends.entries
        .where((end) => kinds.contains(end.value))
        .map((end) => end.key);
  }

  Map<skir.TypeDefinitionId, String> get _typeNames => {
    for (final configuration in {
      for (final entry in entries.values) entry.content.configuration,
    })
      ...catalog.typeNames(configuration),
  };

  /// The values of the filter [selectorId] that find some of what [others]
  /// keeps, or of everything without it.
  Iterable<SearchFilterValue> resourceFilterValues(
    String selectorId,
    skir.ResourceFilter? others,
  ) {
    final found = others == null
        ? entries.keys.toSet()
        : resourcesMatching(others);
    if (selectorId == authoringTypeSelectorId) {
      return catalog.typeFilterValues({
        for (final id in found)
          if (resource(id)!.configuration case final configuration
              when !catalog.isRealmRoot(configuration) &&
                  !catalog.isRealmSection(configuration))
            configuration,
      });
    }
    if (selectorId == savedSearchSelector.id) {
      return resourcesNamed(savedSearchTypeId, null)
          .where(
            (search) =>
                resourcesMatching(skir.ResourceFilter.wrapSaved(search))
                    .any(found.contains),
          )
          .map(ownerFilterValue);
    }
    if (catalog.ownerFilters[selectorId] case final owner?) {
      final places = {
        for (final id in found) ...[id, ...relations.ownerPath(id).owners],
      };
      return resourcesNamed(
        owner,
        null,
      ).where(places.contains).map(ownerFilterValue);
    }
    final word = catalog.linkWords[selectorId];
    if (word == null) return const [];
    final targets = _reached(
      _linkedFrom(found, word.ends.keys.toSet()),
      (targets) => {
        for (final target in targets)
          ..._linkedFrom({
            target,
          }, catalog._parentEnds(resource(target)!.configuration)),
      },
    );
    return targets.map(ownerFilterValue);
  }

  /// The resources of this document that [filter] keeps, for what the panel
  /// suggests. Whatever a list shows is asked from the Realm.
  Set<skir.ResourceId> resourcesMatching(skir.ResourceFilter filter) =>
      _matching(filter, const {});

  /// What [filter] keeps, where [inside] are the saved searches it is part of.
  Set<skir.ResourceId> _matching(
    skir.ResourceFilter filter,
    Set<skir.ResourceId> inside,
  ) => switch (filter) {
    skir.ResourceFilter_typeWrapper(:final value) => {
      for (final entry in entries.values)
        if (catalog
            .nominalDefinitions(entry.content.configuration)
            .contains(value))
          entry.id,
    },
    skir.ResourceFilter_withinWrapper(:final value) => {
      for (final id in entries.keys)
        if (id == value || relations.ownerPath(id).owners.contains(value)) id,
    },
    skir.ResourceFilter_linksWrapper(:final value) =>
      resource(value.target) == null
          ? const {}
          : _linkingTo(
              _reached({
                value.target,
              }, (targets) => _linkingTo(targets, value.through.toSet())),
              value.ends.toSet(),
            ),
    skir.ResourceFilter_savedWrapper(:final value) => _saved(value, inside),
    skir.ResourceFilter_allWrapper(:final value) => value.fold(
      entries.keys.toSet(),
      (kept, part) => kept.intersection(_matching(part, inside)),
    ),
    skir.ResourceFilter_anyWrapper(:final value) => {
      for (final part in value) ..._matching(part, inside),
    },
    skir.ResourceFilter_notWrapper(:final value) =>
      entries.keys.toSet().difference(_matching(value.filter, inside)),
    skir.ResourceFilter_unknown() => const {},
  };

  /// What the saved search [id] finds, which is nothing when it needs its own
  /// answer.
  Set<skir.ResourceId> _saved(skir.ResourceId id, Set<skir.ResourceId> inside) {
    final search = inside.contains(id) ? null : savedSearch(id);
    if (search == null) return const {};
    final around = {...inside, id};
    final found = _matching(search.filter, around);
    return switch (search.narrows) {
      final outer? => found.intersection(_saved(outer, around)),
      null => found,
    };
  }

  /// What holds one of [ends] of a link to one of [targets].
  Set<skir.ResourceId> _linkingTo(
    Set<skir.ResourceId> targets,
    Set<skir.EndpointId> ends,
  ) => {
    for (final (:end, :holder, :target) in _heldLinks)
      if (ends.contains(end) && targets.contains(target)) holder,
  };

  /// What [holders] link to from one of [ends].
  Set<skir.ResourceId> _linkedFrom(
    Set<skir.ResourceId> holders,
    Set<skir.EndpointId> ends,
  ) => {
    for (final (:end, :holder, :target) in _heldLinks)
      if (ends.contains(end) && holders.contains(holder)) target,
  };

  /// Every link between two resources of this document, once from either end.
  Iterable<
    ({skir.EndpointId end, skir.ResourceId holder, skir.ResourceId target})
  >
  get _heldLinks sync* {
    final contracts = {
      for (final relation in catalog.snapshot.relations) relation.id: relation,
    };
    for (final link in links) {
      final contract = contracts[link.contract];
      if (contract == null ||
          resource(link.first) == null ||
          resource(link.second) == null) {
        continue;
      }
      yield (end: contract.first.id, holder: link.first, target: link.second);
      yield (end: contract.second.id, holder: link.second, target: link.first);
    }
  }
}

/// [start] and all that any number of [step]s reach from it.
Set<skir.ResourceId> _reached(
  Set<skir.ResourceId> start,
  Set<skir.ResourceId> Function(Set<skir.ResourceId> from) step,
) {
  final reached = {...start};
  var added = start;
  while (added.isNotEmpty) {
    added = step(added).difference(reached);
    reached.addAll(added);
  }
  return reached;
}
