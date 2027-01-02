import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/support/explorer/panel_sight.dart";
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

/// A part after the panel went to its place.
@immutable
final class OpenedPart {
  const OpenedPart(this.part, {this.at, this.within, this.outline, this.where});

  final PublishedPart part;

  /// What the panel draws of it, or null when it does not show after all.
  final RenderBox? at;

  /// The list or form it scrolls in, which hides what is past its edges.
  final RenderBox? within;

  /// Its own shape, for something that is no plain block.
  final ShapeBorder? outline;

  /// The content it shows with, such as "Section of Who is where".
  final String? where;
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

  /// The part that was opened last, or null while it still opens.
  ValueListenable<OpenedPart?> get opened => _opened;
  final _opened = ValueNotifier<OpenedPart?>(null);

  /// What was made for a type, so going back to it does not make another one.
  final _made = <(PartContent, skir.TypeSelection), skir.ResourceId>{};

  /// Counts what was asked for. Only the latest goes on.
  var _asked = 0;

  /// Waits for what the person makes.
  Completer<skir.ResourceId?>? _asking;

  /// Whether the last part left something open over the page.
  var _leftOpen = false;

  /// How high the sheet of the inspector was before it was pulled up for a part.
  double? _pulledUp;

  PanelSight? get _sight => switch (run.shown) {
    final shown? => PanelSight(shown),
    null => null,
  };

  ProviderContainer get _container => run.world.container;

  AuthoringDocument? get _document =>
      _container.read(workingAuthoringDocumentProvider(scope)).value;

  /// What [part] can be shown with.
  Set<PartContent> contentsOf(PublishedPart part) => {
    if (part.example is ShownPart) PartContent.example,
    if (part.start != null || _creatable(part) != null) PartContent.started,
    if (_creatable(part) != null) PartContent.own,
  };

  /// What [content] means for [part], or why it does not have it.
  String noteOf(PublishedPart part, PartContent content) =>
      contentsOf(part).contains(content)
      ? switch (content) {
          PartContent.example => "From the example content",
          PartContent.started => "Made just now, as the Realm starts it",
          PartContent.own => "Made by you, through the search of the panel",
        }
      : switch (part.example) {
          UnseenPart() => "It cannot be shown",
          MadePart() => "No example content has it yet",
          ShownPart(:final location) when location.path.segments.isNotEmpty =>
            "Part of something else, never made alone",
          ShownPart() => "Nobody makes another one in the panel",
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
  /// something else was asked for. Returns false when the person was asked to
  /// make something and left.
  Future<bool> show(PublishedPart part, PartContent content) async {
    stop();
    final asked = _asked;
    bool current() => asked == _asked;
    run.stopPressing();
    _opened.value = null;
    if (_leftOpen) {
      _leftOpen = false;
      _sight?.closeSearches();
    }
    if (_pulledUp case final down?) {
      _pulledUp = null;
      final sheet = _sight?.sheet;
      if (sheet != null && sheet.size > down) sheet.jumpTo(down);
    }
    if (!contentsOf(part).contains(content)) return true;
    // The panel first has to be in its Realm.
    while (_document == null ||
        _container.read(routedResourceProvider(scope)) == null) {
      await WidgetsBinding.instance.endOfFrame;
      if (!current()) return true;
    }
    final location = await _locate(part, content, current);
    if (!current()) return true;
    if (location == null) return content != PartContent.own;
    await _open(part, location, current);
    if (!current()) return true;
    if (_isCard(part, location)) {
      await _sight?.bringOut(
        AuthoringResourceIdentifier.inScope(scope, location.resource),
        isCurrent: current,
      );
      if (!current()) return true;
    }
    final seen = await _seen(part, location, current);
    if (!current()) return true;
    final card = _cardIn(seen);
    _opened.value = OpenedPart(
      part,
      at: _boxOf(card ?? seen),
      within: _listAround(seen),
      outline: switch (card?.widget) {
        ResourceCardFrame(:final outline) => outline,
        _ => null,
      },
      where: _whereIs(location),
    );
    // Who made something goes on with it.
    if (content != PartContent.own) onKeyboard(toPanel: false);
    return true;
  }

  /// Whether [part] is seen as something that lies on the page of what holds it.
  bool _isCard(PublishedPart part, skir.ValueLocation location) =>
      switch (part) {
        PublishedLook(
          role: skir.PresentationRole.item || skir.PresentationRole.itemEditor,
        ) =>
          true,
        PublishedLook(role: skir.PresentationRole.inspector) ||
        PublishedTypePart() =>
          location.path.segments.isEmpty &&
              !(_document?.hasSurface(location.resource) ?? true),
        PublishedLook() => false,
      };

  /// How many frames a page or a search gets to show what it opened for.
  static const _patience = 150;

  /// Waits until [find] finds something in the panel. Gives null when it never
  /// does, or when something else was asked for.
  Future<T?> _when<T extends Object>(
    T? Function(PanelSight sight) find,
    bool Function() current,
  ) async {
    for (var frame = 0; frame < _patience; frame++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!current()) return null;
      if (_sight case final sight?) {
        if (find(sight) case final found?) return found;
      }
    }
    return null;
  }

  /// Waits until the panel shows [part] at [location] and gives what it draws
  /// there, or null when it never does.
  Future<Element?> _seen(
    PublishedPart part,
    skir.ValueLocation location,
    bool Function() current,
  ) async {
    final inForm =
        location.path.segments.isNotEmpty ||
        part is PublishedLook && part.role == skir.PresentationRole.inspector;
    final sheet = _RisingSheet(onPulled: (from) => _pulledUp = from);
    final at = await _when((sight) {
      if (run.isPressing) return null;
      if (inForm && !sheet.isUp(sight)) return null;
      return _find(part, location, sight);
    }, current);
    if (at != null && location.path.segments.isNotEmpty) {
      await _sight?.bringIntoView(at, isCurrent: current);
    }
    return at;
  }

  /// The box of [element], unless the panel took it away again.
  static RenderBox? _boxOf(Element? element) {
    if (element == null || !element.mounted) return null;
    return switch (element.findRenderObject()) {
      final RenderBox box => box,
      _ => null,
    };
  }

  /// The card that [element] is, when it is one.
  static Element? _cardIn(Element? element) {
    if (element == null || !element.mounted) return null;
    final size = element.size;
    Element? found;
    void look(Element at) {
      if (found != null) return;
      if (at.widget is ResourceCardFrame) {
        if (at.size == size) found = at;
        return;
      }
      at.visitChildren(look);
    }

    look(element);
    return found;
  }

  static RenderBox? _listAround(Element? element) {
    if (element == null || !element.mounted) return null;
    return switch (element
        .findAncestorStateOfType<ScrollableState>()
        ?.context
        .findRenderObject()) {
      final RenderBox box => box,
      _ => null,
    };
  }

  /// What the panel draws of [part] at [location].
  Element? _find(
    PublishedPart part,
    skir.ValueLocation location,
    PanelSight sight,
  ) {
    final resource = location.resource;
    return switch (part) {
      PublishedLook(
        role: skir.PresentationRole.referencePickerResult,
        :final material,
      ) =>
        sight.drawnBy(material),
      PublishedLook(role: skir.PresentationRole.navigator) => sight.sidebarOf(
        resource,
      ),
      PublishedLook(role: skir.PresentationRole.inspector, :final material)
          when location.path.segments.isNotEmpty =>
        // What it draws may be in pieces, so the whole value is the better one
        // to look at.
        sight.drawnBy(material, resource: resource) == null
            ? null
            : sight.placeOf(location),
      PublishedLook(:final material) => sight.drawnBy(
        material,
        resource: resource,
      ),
      PublishedTypePart() when location.path.segments.isNotEmpty =>
        sight.placeOf(location),
      PublishedTypePart() =>
        sight.placeOf(location) ??
            sight.cardOf(
              AuthoringResourceIdentifier.inScope(scope, resource),
            ) ??
            (_container.read(routedResourceProvider(scope)) == resource
                ? run.shown
                : null),
    };
  }

  /// What a person calls the content at [location].
  String? _whereIs(skir.ValueLocation location) {
    final document = _document;
    final resource = document?.resource(location.resource);
    if (document == null || resource == null) return null;
    final label = document.catalog.appearanceOf(resource).label;
    final fields = [
      for (final segment in location.path.segments)
        if (segment case skir.PathSegment_fieldWrapper(:final value))
          value.name.sentenceCase(),
    ];
    return fields.isEmpty ? label : "${fields.last} of $label";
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
    final left = _container
        .read(creationAskedProvider.notifier)
        .ask(CreationAim(type: type.definition, owner: owner))
        // What was made is in the content by the next frame.
        .then((_) => WidgetsBinding.instance.endOfFrame);
    unawaited(
      left.then((_) {
        if (!made.isCompleted) made.complete();
      }),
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
    if (example == null) return document.placeForNew(type);
    final owner = document.relations.ownerOf(example);
    return owner == null ? null : document.fieldForNew(type, owner);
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
        if (!current()) return;
        // Something new starts out being written on, which looks different.
        _container
            .read(writingInPlaceProvider(scope).notifier)
            .finish(resource);
      case PublishedLook(role: skir.PresentationRole.itemEditor):
        await openOn(owner);
        if (!current()) return;
        _container.read(writingInPlaceProvider(scope).notifier).start(resource);
      case PublishedLook(role: skir.PresentationRole.resourceSearchResult):
        await surfaces.open(scope, resource, isCurrent: current);
        if (!current()) return;
        _leftOpen = true;
        run.press([Press.on("Search")]);
        final search = await _when(
          (sight) => sight.searches.firstOrNull,
          current,
        );
        // Typing would take the keyboard from the list.
        search?.field.text = document.catalog
            .appearanceOf(document.resource(resource)!)
            .label;
      case PublishedLook(role: skir.PresentationRole.referencePickerResult):
        final link = published.linkTo(resource);
        if (link == null) return;
        await surfaces.reveal(scope, link, isCurrent: current);
        if (!current()) return;
        _leftOpen = true;
        final control = await _when((sight) => sight.controlAt(link), current);
        // It may last until the picker closes, which nobody waits for here.
        control?.onPressed?.call();
      default:
        await (location.path.segments.isEmpty
            ? surfaces.open(scope, resource, isCurrent: current)
            : surfaces.reveal(scope, location, isCurrent: current));
    }
  }
}

/// The inspector of a narrow window on its way up. It is a sheet of which only
/// the top shows at first, and a part of a form is further down in it.
final class _RisingSheet {
  _RisingSheet({required this.onPulled});

  /// Hears at once how high it was before this pulled it up, since the part may
  /// change before it is there.
  final ValueChanged<double> onPulled;

  double? _last;
  var _still = 0;

  static const _up = 0.9;

  /// For how many frames it has to rest before something else may move it. The
  /// panel still brings it to its own place when a page opens or the window
  /// gets another size.
  static const _rests = 3;
  static const _takes = Duration(milliseconds: 260);

  /// Whether nothing of the inspector is below the window of [sight]. Pulls it
  /// up otherwise, so this is for every frame until it is.
  bool isUp(PanelSight sight) {
    final sheet = sight.sheet;
    final size = sheet?.size ?? 0;
    _still = size == _last ? _still + 1 : 0;
    _last = size;
    if (_still < _rests) return false;
    if (sheet == null || size > _up - 0.01) return true;
    onPulled(size);
    _still = 0;
    if (sight.isStill) {
      sheet.jumpTo(_up);
    } else {
      unawaited(
        sheet.animateTo(_up, duration: _takes, curve: Curves.easeOutCubic),
      );
    }
    return false;
  }
}
