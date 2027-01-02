import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/support/film/film.dart";
import "package:widgetbook_workspace/support/film/film_stage.dart";
import "package:widgetbook_workspace/support/film/film_time.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story_keyboard.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// The real panel over a world built from [traits], opened [at] a location,
/// as a Widgetbook story.
///
/// A story is a [PanelStage]: the same app, router, theme and doubles a
/// widget test pumps. The world lives as long as the story's knobs keep their
/// values, so clicks through a story (saves, creations, failures) stay in its
/// doubles; changing a knob, or the Widgetbook theme, starts a fresh world.
/// To go from one state to another in the same world, use [states].
///
/// The Widgetbook theme chooses the appearance unless [traits] set one. A
/// window trait renders the panel at that window's size, scaled down when
/// the preview is smaller, until someone picks a viewport. The stage never reports its routes to the browser,
/// so Widgetbook keeps its own address.
class Story extends HookWidget {
  const Story(
    this.traits, {
    this.at,
    this.presses = const [],
    this.states,
    this.film,
    this.around,
    super.key,
  });

  /// The sources of the world, such as `signedIn(ada, organization: acme)`.
  final List<Trait> traits;

  /// Where the panel opens; null opens the world's home.
  final PanelLocation? at;

  /// What the story presses once the panel shows, so a menu, popup or dialog
  /// starts open. See [StoryKnobs.startsOpen].
  final List<Press> presses;

  /// What the running world can go between, with a button for each below the
  /// panel. A knob cannot do this: Widgetbook builds the whole story again for
  /// every knob that changes, so the change itself never shows.
  final WorldStates? states;

  /// How long the story moves by itself, for a bar below the panel that goes to
  /// any moment of it.
  final Film? film;

  /// Puts something next to the running panel, such as a list that chooses what
  /// it shows. It has to keep the panel in the tree.
  final Widget Function(StoryRun run)? around;

  /// A part by itself keeps off the edge of a phone, as it does in the panel.
  static PanelLocation? _offTheEdge(PanelLocation? at) => switch (at) {
    ComponentLocation(:final child) => PanelLocation.component(
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: child,
      ),
    ),
    _ => at,
  };

  /// How often the running services of a story report in, well within the time
  /// the panel lets one be silent. A story may stay open for hours.
  static const _reportsEvery = Duration(seconds: 30);

  @override
  Widget build(BuildContext context) {
    final widgetbook = WidgetbookState.maybeOf(context);
    final setsAppearance = traits.any((trait) => trait.slot == Slot.appearance);
    final darkTheme =
        !setsAppearance && Theme.of(context).brightness == Brightness.dark;
    // A new story, knob value or theme starts a new world.
    final knobs = FieldCodec.decodeQueryGroup(widgetbook?.queryParams["knobs"]);
    final identity = "${widgetbook?.path}?$knobs&dark=$darkTheme";
    // It starts after a frame without a panel. While the one before it still
    // stands, no provider may change during a build, and both would use what
    // the story shares between them, such as a scroll controller.
    // Widgetbook also builds a story again without a new world. Then the
    // buttons still have to be those of the world that runs.
    final shown =
        useState<({String identity, World world, WorldStates? states})?>(null);
    World build() {
      final world = World.build([...traits, if (darkTheme) dark]);
      // The panel's router would read and rewrite the browser address, where
      // Widgetbook keeps the open story and its knobs.
      world.container
          .read(appRouterProvider)
          .routeInfoProvider(
            initialRouteInformation: RouteInformation(uri: Uri.parse("/")),
            neglectWhen: (_) => true,
          );
      return world..start();
    }

    // Who wants no motion sees one picture, and a test has its own clock.
    final time = MediaQuery.disableAnimationsOf(context)
        ? null
        : FilmTime.maybe;
    final filmed = film != null && time != null;
    void start(WorldStates? states) {
      final world = build();
      shown.value = (identity: identity, world: world, states: states);
    }

    void startNext() => WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) start(this.states);
    });

    useEffect(() {
      if (!filmed) startNext();
      return null;
    }, [identity, filmed]);
    final (world, states) = switch (shown.value) {
      final it? when it.identity == identity => (it.world, it.states),
      _ => (null, null),
    };
    useEffect(() {
      if (world == null) return null;
      final reports = Timer.periodic(_reportsEvery, (_) {
        world.reportServices();
      });
      return reports.cancel;
    }, [world]);
    final pressing = useMemoized(GlobalKey<PressedAtStartState>.new, [
      identity,
    ]);
    Widget panelOver(World world) => PressedAtStart(
      key: around == null ? ValueKey(identity) : pressing,
      presses: presses,
      child: StoryKeyboard(child: PanelStage.world(world, at: _offTheEdge(at))),
    );
    if (film case final film? when filmed) {
      return FilmStage(
        key: ValueKey(identity),
        film: film,
        time: time,
        buildWorld: build,
        builder: panelOver,
      );
    }
    if (world == null) return const SizedBox.expand();
    final panel = panelOver(world);
    final stage = switch (states) {
      _ when around != null => around!(
        StoryRun._(world, panel, pressing, () {
          shown.value = null;
          startNext();
        }),
      ),
      final states? => Column(
        children: [
          Expanded(child: panel),
          WorldSwitchboard(world: world, states: states),
        ],
      ),
      null => panel,
    };
    // A viewport chosen in Widgetbook is the window. Drawing one of its own
    // inside of that would show the panel at neither size.
    final viewport = widgetbook?.queryParams["viewport"];
    final chosen = viewport != null && !viewport.contains("None");
    if (chosen || !traits.any((trait) => trait.slot == Slot.window)) {
      return stage;
    }
    return FittedBox(
      child: SizedBox.fromSize(
        size: world.window,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(size: world.window),
          child: stage,
        ),
      ),
    );
  }
}

/// The panel of a [Story] while it runs, for what stands around it.
final class StoryRun {
  const StoryRun._(this.world, this.panel, this._pressing, this.restart);

  final World world;
  final Widget panel;
  final GlobalKey<PressedAtStartState> _pressing;

  /// Starts a fresh world, the way the story began.
  final VoidCallback restart;

  /// The panel as it stands, or null before its first frame.
  Element? get shown => _pressing.currentContext as Element?;

  /// Makes [presses] in the panel, after those it still has to make.
  void press(List<Press> presses) => _pressing.currentState?.press(presses);

  /// Whether it still has presses to make.
  bool get isPressing => _pressing.currentState?.waiting.isNotEmpty ?? false;

  /// Leaves out the presses it still has to make.
  void stopPressing() => _pressing.currentState?.stop();
}

/// Knobs that choose the traits of a [Story].
extension StoryKnobs on KnobsBuilder {
  /// A dropdown named [label] over [options], each a named set of traits;
  /// returns the traits of the chosen option, [initial] or the first.
  List<Trait> traits(
    String label,
    Map<String, List<Trait>> options, {
    String? initial,
  }) {
    final chosen = object.dropdown<String>(
      label: label,
      options: options.keys.toList(),
      initialOption: initial ?? options.keys.first,
    );
    return options[chosen]!;
  }

  /// The Open knob, on at first: what [presses] opens then shows at once.
  /// Turned off, the story starts the way the panel does.
  List<Press> startsOpen(List<Press> presses) =>
      boolean(label: "Open", initialValue: true) ? presses : const [];

  /// The seed story data is generated from; another seed reshuffles it, the
  /// same seed shows the same data on every reload.
  int seed({int initialValue = 1}) => this.int.slider(
    label: "Seed",
    initialValue: initialValue,
    min: 1,
    max: 50,
  );
}

/// How a form field story shows its field: whether it is enabled or read only.
final class FieldKnobs {
  const FieldKnobs({required this.enabled, required this.readOnly});

  final bool enabled;
  final bool readOnly;
}

/// The knobs every form field story offers.
extension FieldStoryKnobs on KnobsBuilder {
  /// The Enabled and Read only knobs.
  FieldKnobs field() => FieldKnobs(
    enabled: boolean(label: "Enabled", initialValue: true),
    readOnly: boolean(label: "Read only", initialValue: false),
  );
}
