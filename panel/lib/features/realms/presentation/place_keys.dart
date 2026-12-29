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

/// What a person does with the pinned places. Keys, chips and menus share it, so
/// they cannot differ.
class PlaceActions {
  PlaceActions(this.context, this.ref, this.scope, {this.shownAt});

  final BuildContext context;
  final WidgetRef ref;
  final AuthoringScope scope;

  /// Where a pinned place is on the screen, to tell about it there.
  final BuildContext? Function(RealmPlace place)? shownAt;

  KeptPlaces get _kept => ref.read(keptPlacesProvider(scope).notifier);
  PlaceTravel get _travel => ref.read(placeTravelProvider(scope).notifier);
  AuthoringDocument? get _document =>
      ref.read(workingAuthoringDocumentProvider(scope)).value;

  void step(int by) => _stepAlong(ref, scope, by);

  /// Goes to the place at [index], or back when the person is there already.
  /// One that was deleted gives its number back.
  void hop(int index) {
    final kept = ref.read(keptPlacesProvider(scope)).elementAtOrNull(index);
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

  /// What [pin] with the same [place] and [at] does. The card in the hand, the
  /// spots and a screen reader all say it like this.
  PinChange changeOf(RealmPlace place, int at) {
    final kept = ref.read(keptPlacesProvider(scope));
    final other = kept.elementAtOrNull(at)?.place;
    if (other == place) return PinChange.stays;
    return switch ((
      moves: _kept.numberOf(place) != null,
      taken: other != null,
    )) {
      (moves: false, taken: false) => PinChange.pins,
      (moves: false, taken: true) => PinChange.replaces,
      (moves: true, taken: false) => PinChange.moves,
      (moves: true, taken: true) => PinChange.swaps,
    };
  }

  /// Pins [place] at the number [at], over what stands there.
  void pin(RealmPlace place, int at) {
    final document = _document;
    if (document == null || !place.existsIn(document)) return;
    final before = ref.read(keptPlacesProvider(scope));
    final other = before.elementAtOrNull(at);
    if (other?.place == place) return;
    final moves = _kept.numberOf(place) != null;
    final name = PlaceLook.of(document, place).name;
    _kept.keep(KeptPlace(place: place, name: name), at);
    _tell(
      switch (other?.name) {
        null =>
          moves ? "Moved $name to ${at + 1}" : "Pinned $name at ${at + 1}",
        final other =>
          moves
              ? "$name and $other changed places"
              : "Pinned $name at ${at + 1} instead of $other",
      },
      place,
      before,
    );
  }

  /// Pins where the person is at the number [at], or takes it out when that is
  /// its number already.
  void pinHere(int at) {
    final now = ref.read(placeNowProvider(scope));
    if (now == null) return;
    _kept.numberOf(now) == at ? takeOut(at) : pin(now, at);
  }

  void takeOut(int index) {
    final before = ref.read(keptPlacesProvider(scope));
    final kept = before.elementAtOrNull(index);
    if (kept == null) return;
    _kept.takeOut(index);
    _tell("Unpinned ${kept.name}", kept.place, before);
  }

  void _tell(String message, RealmPlace place, List<KeptPlace?> before) {
    // The bar this came from may be gone when a person takes it back.
    final container = ProviderScope.containerOf(context, listen: false);
    // What was pinned just now shows in the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = shownAt?.call(place) ?? context;
      if (!at.mounted) return;
      Notices.of(at).done(
        message,
        undo: () =>
            container.read(keptPlacesProvider(scope).notifier).restore(before),
      );
    });
  }

  Future<void> showBoard() => showPlaceBoard(context, scope);
}

/// What happens to a number that a place is brought to.
enum PinChange {
  pins,
  replaces,
  moves,
  swaps,
  stays;

  /// All of it, for the number at [index].
  String at(int index) => switch (this) {
    pins => "Pin here as ${index + 1}",
    replaces => "Replace pin ${index + 1}",
    moves => "Move to ${index + 1}",
    swaps => "Swap with pin ${index + 1}",
    stays => "Stays pin ${index + 1}",
  };

  /// What a pin that stands there has room for beside its own number.
  String? get short => switch (this) {
    replaces => "Replace",
    swaps => "Swap",
    pins || moves || stays => null,
  };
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

  Widget iconOf(BuildContext context, double size) => gone
      ? Icon(
          Icons.link_off_rounded,
          size: size,
          color: context.colors.contentDisabled,
        )
      : ResourceIcon(icon: icon, color: color, size: size);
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
    final actions = PlaceActions(context, ref, scope);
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
          command: PlaceCommands.board,
          priority: 0,
          onInvoke: (_) => actions.showBoard(),
        ),
        ...placePins(
          (index) => ref.read(pinAskedProvider(scope).notifier).ask(index),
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
      in ref.watch(keptPlacesProvider(actions.scope)).indexed)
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

/// The number that pins at each spot runs [onPin].
List<ActionShortcut> placePins(ValueChanged<int> onPin) => [
  for (final (index, command) in PlaceCommands.pins.indexed)
    ActionShortcut(
      command: command,
      priority: 0,
      onInvoke: (_) => onPin(index),
    ),
];
