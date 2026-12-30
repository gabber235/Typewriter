import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story.dart";

/// Whose content a part is shown with.
enum PartContent {
  /// What the example content holds.
  example("Example"),

  /// Something new, the way the Realm starts it.
  started("New"),

  /// What the person looking makes through the search of the panel.
  own("Your own");

  const PartContent(this.label);

  final String label;
}

/// Shows the parts of a [PublishedCatalog] in the running panel of a story, the
/// way a person would get there: through its router, its search and its creation.
final class CatalogStage {
  CatalogStage(
    this.run,
    this.published,
    this.scope, {
    required this.onKeyboard,
  });

  final StoryRun run;
  final PublishedCatalog published;
  final AuthoringScope scope;

  /// Lets the panel take the keyboard, or gives it back to the list.
  final void Function({required bool toPanel}) onKeyboard;

  /// What was made for a type, so going back to it does not make another one.
  final _made = <(PartContent, skir.TypeSelection), skir.ResourceId>{};

  /// Counts what was asked for. Only the latest goes on.
  var _asked = 0;

  /// Waits for what the person makes.
  Completer<skir.ResourceId?>? _asking;

  /// Whether the last part left something open over the page.
  var _leftOpen = false;

  ProviderContainer get _container => run.world.container;

  AuthoringDocument? get _document =>
      _container.read(workingAuthoringDocumentProvider(scope)).value;

  /// What [part] can be shown with.
  Set<PartContent> contentsOf(PublishedPart part) => {
    if (part.example is ShownPart) PartContent.example,
    if (part.start != null || _creatable(part) != null) PartContent.started,
    if (_creatable(part) != null) PartContent.own,
  };

  /// What [part] shows with when a person asked for [wanted], which it may not
  /// have.
  PartContent contentFor(PublishedPart part, PartContent wanted) {
    final contents = contentsOf(part);
    return contents.contains(wanted)
        ? wanted
        : contents.firstOrNull ?? PartContent.example;
  }

  /// The type that is made to see [part], or null when a person cannot make it.
  skir.TypeSelection? _creatable(PublishedPart part) {
    final catalog = published.document.catalog;
    final type = switch (part.example) {
      MadePart(:final type) => type,
      ShownPart(:final location) when location.path.segments.isEmpty =>
        published.document.resource(location.resource)?.configuration,
      _ => null,
    };
    return type != null && catalog.creatableTypes.contains(type.definition)
        ? type
        : null;
  }

  /// Ends what it is still doing.
  void stop() {
    _asked++;
    if (_asking case final asking? when !asking.isCompleted) {
      asking.complete();
    }
    _asking = null;
  }

  /// Shows [part] with [content]. Ends once the panel is there, or when
  /// something else was asked for.
  Future<void> show(PublishedPart part, PartContent content) async {
    stop();
    final asked = _asked;
    bool current() => asked == _asked;
    run.stopPressing();
    if (_leftOpen) {
      _leftOpen = false;
      run.press([Press.key(LogicalKeyboardKey.escape)]);
    }
    if (!contentsOf(part).contains(content)) return;
    // The panel first has to be in its Realm.
    while (_document == null ||
        _container.read(routedResourceProvider(scope)) == null) {
      await WidgetsBinding.instance.endOfFrame;
      if (!current()) return;
    }
    final location = await _locate(part, content, current);
    if (location == null || !current()) return;
    await _open(part, location, current);
  }

  Future<skir.ValueLocation?> _locate(
    PublishedPart part,
    PartContent content,
    bool Function() current,
  ) async {
    final example = switch (part.example) {
      ShownPart(:final location) => location,
      MadePart() || UnseenPart() => null,
    };
    if (content == PartContent.example) return example;
    final type = _creatable(part);
    if (type == null) return part.start;
    final known = _made[(content, type)];
    if (known != null && _document?.entry(known) != null) return _rootOf(known);
    final made = content == PartContent.started
        ? await _start(type, _placeOf(type, example?.resource))
        : await _ask(type, _placeOf(type, example?.resource));
    if (made == null) return null;
    _made[(content, type)] = made;
    return _rootOf(made);
  }

  static skir.ValueLocation _rootOf(skir.ResourceId resource) =>
      skir.ValueLocation(resource: resource, path: editorRootPath);

  /// Makes a [type] that joins [owner].
  Future<skir.ResourceId?> _start(
    skir.TypeSelection type,
    skir.ValueLocation? owner,
  ) async {
    final navigator = _container
        .read(appRouterProvider)
        .navigatorKey
        .currentContext;
    if (navigator == null) return null;
    final created = await _container
        .read(resourceCreationProvider(scope))
        .createOwnedResource(
          context: navigator,
          type: type.definition,
          configuration: type,
          owner: owner,
        );
    return created?.resourceId;
  }

  /// Opens the search of the panel for a [type] that joins [owner], and waits
  /// for what the person makes.
  Future<skir.ResourceId?> _ask(
    skir.TypeSelection type,
    skir.ValueLocation? owner,
  ) async {
    final before = _document!.entries.keys.toSet();
    final made = _asking = Completer<skir.ResourceId?>();
    final listening = _container.listen(
      workingAuthoringDocumentProvider(scope),
      (_, next) {
        final document = next.value;
        if (document == null || made.isCompleted) return;
        for (final entry in document.entries.values) {
          if (!before.contains(entry.id) &&
              document.catalog.isNominalSubtype(
                entry.content.configuration.definition,
                type.definition,
              )) {
            made.complete(entry.id);
            return;
          }
        }
      },
    );
    _leftOpen = true;
    onKeyboard(toPanel: true);
    unawaited(
      _container
          .read(creationAskedProvider.notifier)
          .ask(CreationAim(type: type.definition, owner: owner)),
    );
    try {
      final id = await made.future;
      if (id != null) _leftOpen = false;
      return id;
    } finally {
      listening.close();
    }
  }

  /// The field a new [type] joins: the one that holds [example], or else the
  /// first of the content that can hold one.
  skir.ValueLocation? _placeOf(
    skir.TypeSelection type,
    skir.ResourceId? example,
  ) {
    final document = _document!;
    if (example != null) {
      final owner = document.relations.ownerOf(example);
      return owner == null ? null : _fieldFor(type, owner);
    }
    for (final id in document.entries.keys) {
      final filter = document.ownerFilter(id);
      if (filter == null) continue;
      final place = document.creationContext(type, {
        filter.definition.id: filter.value.text,
      });
      if (place is! CreationScoped) continue;
      if (_fieldFor(type, id) case final field?) return field;
    }
    return null;
  }

  /// The field of [owner] that holds a [type].
  skir.ValueLocation? _fieldFor(
    skir.TypeSelection type,
    skir.ResourceId owner,
  ) {
    final document = _document!;
    final catalog = document.catalog;
    final kinds = catalog.nominalDefinitions(type);
    for (final field in catalog.owningFields(
      document.resource(owner)!.configuration,
    )) {
      final member = field.memberType;
      if (member == null || kinds.contains(member)) {
        return skir.ValueLocation(resource: owner, path: field.path);
      }
    }
    return null;
  }

  /// Goes to the place of the panel that draws [part].
  Future<void> _open(
    PublishedPart part,
    skir.ValueLocation location,
    bool Function() current,
  ) async {
    final document = _document;
    if (document == null) return;
    final surfaces = _container.read(realmSurfaceNavigationProvider);
    final resource = location.resource;
    final owner = document.relations.ownerOf(resource);
    Future<void> openOn(skir.ResourceId? page) async {
      if (!await surfaces.open(scope, page ?? resource, isCurrent: current)) {
        return;
      }
      if (!current()) return;
      _container.read(selectionProvider.notifier).selectAll([
        AuthoringResourceIdentifier.inScope(scope, resource),
      ]);
    }

    switch (part) {
      case PublishedLook(role: skir.PresentationRole.navigator):
        // It stands beside what it leads to.
        final inside = document.relations
            .ownedBy(resource)
            .firstWhereOrNull(document.hasSurface);
        await surfaces.open(scope, inside ?? resource, isCurrent: current);
      case PublishedLook(role: skir.PresentationRole.item):
        await openOn(owner);
      case PublishedLook(role: skir.PresentationRole.itemEditor):
        await openOn(owner);
        if (!current()) return;
        _container.read(writingInPlaceProvider(scope).notifier).start(resource);
      case PublishedLook(role: skir.PresentationRole.resourceSearchResult):
        await surfaces.open(scope, resource, isCurrent: current);
        if (!current()) return;
        _leftOpen = true;
        run.press([
          Press.on("Search"),
          Press.typing(
            document.catalog.appearanceOf(document.resource(resource)!).label,
          ),
        ]);
      case PublishedLook(role: skir.PresentationRole.referencePickerResult):
        final link = published.linkTo(resource);
        if (link == null) return;
        onKeyboard(toPanel: true);
        await surfaces.reveal(scope, link, isCurrent: current);
        if (!current()) return;
        _leftOpen = true;
        run.press([Press.key(LogicalKeyboardKey.enter)]);
      default:
        await (location.path.segments.isEmpty
            ? surfaces.open(scope, resource, isCurrent: current)
            : surfaces.reveal(scope, location, isCurrent: current));
    }
  }
}
