import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

void _stepAlong(WidgetRef ref, AuthoringScope scope, int by) {
  final way = ref.read(realmJourneyProvider(scope));
  final target = by < 0 ? way.before : way.after;
  if (target == null) return;
  ref.read(realmJourneyProvider(scope).notifier).step(by);
  unawaited(
    ref.read(placeTravelProvider(scope).notifier).go(RealmPlace(open: target)),
  );
}

/// What a person does with the places on [shelf]. Keys, chips and menus share
/// it, so they cannot differ.
class PlaceActions {
  PlaceActions(this.context, this.ref, this.scope, this.shelf);

  final BuildContext context;
  final WidgetRef ref;
  final AuthoringScope scope;
  final PlaceShelf shelf;

  KeptPlaces get _kept => ref.read(keptPlacesProvider(scope, shelf).notifier);
  PlaceTravel get _travel => ref.read(placeTravelProvider(scope).notifier);
  AuthoringDocument? get _document =>
      ref.read(workingAuthoringDocumentProvider(scope)).value;

  void step(int by) => _stepAlong(ref, scope, by);

  /// Goes to the place at [index], or back when the person is there already.
  /// One that was deleted gives its number back.
  void hop(int index) {
    final kept = ref
        .read(keptPlacesProvider(scope, shelf))
        .elementAtOrNull(index);
    final document = _document;
    if (kept == null || document == null) return;
    if (kept.place.existsIn(document)) {
      unawaited(_travel.hop(kept.place));
      return;
    }
    _kept.takeOut(index);
    Notices.of(context)
        .problem("${kept.name} was deleted, so ${index + 1} is free again");
  }

  /// Keeps [place], at the number [at] or at the first that is free.
  void keep(RealmPlace place, {int? at}) {
    final document = _document;
    if (document == null || !place.existsIn(document)) return;
    final kept = KeptPlace(
      place: place,
      name: PlaceLook.of(document, place).name,
    );
    if (_kept.keep(kept, at: at) == null) {
      Notices.of(
        context,
      ).problem("All ${KeptPlaces.most} keys are taken. Unpin a place first");
    }
  }

  void takeOut(int index) => _kept.takeOut(index);

  void keepHere({int? at}) {
    final now = ref.read(placeNowProvider(scope));
    if (now != null) keep(now, at: at);
  }

  /// Pins where the person is, or takes it out when it has a pin.
  void toggleHere() {
    final now = ref.read(placeNowProvider(scope));
    if (now == null) return;
    final number = _kept.numberOf(now);
    number == null ? keep(now) : takeOut(number);
  }

  /// Closes the tab at [index]. When it is the open one, its neighbour opens.
  void close(int index) {
    final tabs = ref.read(keptPlacesProvider(scope, shelf));
    final tab = tabs.elementAtOrNull(index);
    if (tab == null) return;
    final next =
        tabs.elementAtOrNull(index + 1) ??
        (index > 0 ? tabs.elementAtOrNull(index - 1) : null);
    if (_travel.isAt(tab.place)) {
      if (next == null) return;
      unawaited(_travel.go(next.place));
    }
    takeOut(index);
  }

  void closeHere() {
    final tabs = ref.read(keptPlacesProvider(scope, shelf));
    close(tabs.indexWhere((it) => it != null && _travel.isAt(it.place)));
  }

  Future<void> showBoard() => showPlaceBoard(context, scope);
}

/// What the panel shows of a place.
@immutable
class PlaceLook {
  const PlaceLook({
    required this.name,
    this.inside,
    this.icon,
    this.color,
    this.gone = false,
  });

  factory PlaceLook.of(
    AuthoringDocument document,
    RealmPlace place, {
    String name = "",
  }) {
    final record = document.resource(place.about);
    if (record == null) return PlaceLook(name: name, gone: true);
    final look = document.catalog.appearanceOf(record);
    final trail = document.surfaceTrail(place.about);
    final owner = trail.length < 2
        ? null
        : document.resource(trail[trail.length - 2]);
    return PlaceLook(
      name: look.name,
      inside: owner == null ? null : document.catalog.appearanceOf(owner).name,
      icon: look.icon,
      color: look.accentColor,
    );
  }

  final String name;

  /// Where it belongs, such as the book of a page.
  final String? inside;
  final skir.Icon? icon;
  final Color? color;

  /// Whether somebody deleted it.
  final bool gone;

  String get full => inside == null ? name : "$name in $inside";
}

/// Lets a person go around in a Realm with the keyboard wherever they are in
/// [child]: on the page as well as beside it.
class PlaceShortcuts extends ConsumerWidget {
  const PlaceShortcuts({
    required this.scope,
    required this.enabled,
    required this.child,
    super.key,
  });

  final AuthoringScope? scope;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      RegisteredActionShortcuts(
        shortcuts: switch (scope) {
          final scope? when enabled => _shortcuts(context, ref, scope),
          _ => const [],
        },
        child: child,
      );

  List<ActionShortcut> _shortcuts(
    BuildContext context,
    WidgetRef ref,
    AuthoringScope scope,
  ) {
    final way = ref.watch(realmJourneyProvider(scope));
    final open = ref.watch(routedResourceProvider(scope));
    final above = ref.watch(
      workingAuthoringDocumentProvider(scope).select((document) {
        final trail = open == null ? null : document.value?.surfaceTrail(open);
        return trail == null || trail.length < 2
            ? null
            : trail[trail.length - 2];
      }),
    );
    final form = ref.watch(placeFormProvider);
    final actions = PlaceActions(context, ref, scope, form.shelf);
    return [
      if (way.before != null)
        ActionShortcut(
          command: PlaceCommands.back,
          priority: 0,
          onInvoke: (_) => actions.step(-1),
        ),
      if (way.after != null)
        ActionShortcut(
          command: PlaceCommands.forward,
          priority: 0,
          onInvoke: (_) => actions.step(1),
        ),
      if (above != null)
        ActionShortcut(
          command: PlaceCommands.up,
          priority: 0,
          onInvoke: (ref) => unawaited(
            ref
                .read(placeTravelProvider(scope).notifier)
                .go(RealmPlace(open: above)),
          ),
        ),
      if (open != null) ...[
        ActionShortcut(
          command: PlaceCommands.recent,
          priority: 0,
          onInvoke: (ref) =>
              ref.read(recentAskedProvider(scope).notifier).ask(),
        ),
        ActionShortcut(
          command: PlaceCommands.pin,
          priority: 0,
          onInvoke: (_) => form == PlaceForm.tabs
              ? actions.closeHere()
              : actions.toggleHere(),
        ),
        if (form == PlaceForm.board)
          ActionShortcut(
            command: PlaceCommands.board,
            priority: 0,
            onInvoke: (_) => actions.showBoard(),
          ),
      ],
      ...placeNumbers(ref, actions),
    ];
  }
}

/// The number of each kept place goes there, after [before] ran.
List<ActionShortcut> placeNumbers(
  WidgetRef ref,
  PlaceActions actions, {
  VoidCallback? before,
}) => [
  for (final (index, kept)
      in ref.watch(keptPlacesProvider(actions.scope, actions.shelf)).indexed)
    if (kept != null)
      ActionShortcut(
        command: PlaceCommands.numbers[index],
        priority: 0,
        onInvoke: (_) {
          before?.call();
          actions.hop(index);
        },
      ),
];
