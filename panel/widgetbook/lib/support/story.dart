import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/support/press.dart";
import "package:widgetbook_workspace/support/story_keyboard.dart";

/// The real panel over a world built from [traits], opened [at] a location,
/// as a Widgetbook story.
///
/// A story is a [PanelStage]: the same app, router, theme and doubles a
/// widget test pumps. The world lives as long as the story's knobs keep their
/// values, so clicks through a story (saves, creations, failures) stay in its
/// doubles; changing a knob, or the Widgetbook theme, starts a fresh world.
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
    this.live,
    super.key,
  });

  /// The sources of the world, such as `signedIn(ada, organization: acme)`.
  final List<Trait> traits;

  /// Where the panel opens; null opens the world's home.
  final PanelLocation? at;

  /// What the story presses once the panel shows, so a menu, popup or dialog
  /// starts open. See [StoryKnobs.startsOpen].
  final List<Press> presses;

  /// A knob that changes the world instead of starting a fresh one.
  final LiveKnob? live;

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
    final knobs = FieldCodec.decodeQueryGroup(widgetbook?.queryParams["knobs"])
      ..remove(live?.label);
    final identity = "${widgetbook?.path}?$knobs&dark=$darkTheme";
    // It starts after a frame without a panel. While the one before it still
    // stands, no provider may change during a build, and both would use what
    // the story shares between them, such as a scroll controller.
    final shown = useState<({String identity, World world})?>(null);
    void start() {
      final world = World.build([...traits, if (darkTheme) dark]);
      // The panel's router would read and rewrite the browser address, where
      // Widgetbook keeps the open story and its knobs.
      world.container
          .read(appRouterProvider)
          .routeInfoProvider(
            initialRouteInformation: RouteInformation(uri: Uri.parse("/")),
            neglectWhen: (_) => true,
          );
      world.start();
      live?.apply(world);
      shown.value = (identity: identity, world: world);
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) start();
      });
      return null;
    }, [identity]);
    final world = switch (shown.value) {
      final it? when it.identity == identity => it.world,
      _ => null,
    };
    useEffect(() {
      if (world == null) return null;
      final reports = Timer.periodic(_reportsEvery, (_) {
        world.reportServices();
      });
      return reports.cancel;
    }, [world]);
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (world != null && context.mounted) live?.apply(world);
      });
      return null;
    }, [live?.value]);
    if (world == null) return const SizedBox.expand();
    final stage = PressedAtStart(
      key: ValueKey(identity),
      presses: presses,
      child: StoryKeyboard(child: PanelStage.world(world, at: at)),
    );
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

/// The knob named [label], whose [value] the running world of a [Story] takes
/// over with [apply]. What the panel shows then goes from one to the other the
/// way it really does.
final class LiveKnob {
  const LiveKnob({
    required this.label,
    required this.value,
    required this.apply,
  });

  final String label;
  final Object value;
  final void Function(World world) apply;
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

/// How a form field story shows its field: whether it is enabled or read
/// only, and how wide it is.
final class FieldKnobs {
  const FieldKnobs({
    this.enabled = true,
    this.readOnly = false,
    this.width = 420,
  });

  final bool enabled;
  final bool readOnly;
  final double width;
}

/// The knobs every form field story offers.
extension FieldStoryKnobs on KnobsBuilder {
  /// The Enabled, Read only and Field width knobs.
  FieldKnobs field() => FieldKnobs(
    enabled: boolean(label: "Enabled", initialValue: true),
    readOnly: boolean(label: "Read only", initialValue: false),
    width: this.double.slider(
      label: "Field width",
      initialValue: 420,
      min: 260,
      max: 640,
    ),
  );
}
