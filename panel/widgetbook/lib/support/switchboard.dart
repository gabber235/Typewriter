import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

/// Goes to any state of what a story shows, so every change between two of them
/// can be seen. "Next" walks through all of them in order.
class Switchboard extends StatelessWidget {
  const Switchboard({
    required this.states,
    required this.state,
    required this.onChanged,
    this.more = const [],
    super.key,
  });

  /// The name of each state.
  final List<String> states;
  final int state;
  final ValueChanged<int> onChanged;

  /// Buttons for anything else that can happen.
  final List<Widget> more;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: context.spacing.space3,
    runSpacing: context.spacing.space3,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (index, name) in states.indexed)
        ToggleChip(
          label: name,
          selected: index == state,
          onChanged: (_) => onChanged(index),
        ),
      Button(
        label: "Next",
        size: ButtonSize.small,
        onPressed: () => onChanged((state + 1) % states.length),
      ),
      ...more,
    ],
  );
}

/// Shows one thing in each of its [states], with a [Switchboard] below it.
class Switched extends HookWidget {
  const Switched({
    required this.states,
    required this.builder,
    this.initial = 0,
    super.key,
  });

  final List<String> states;
  final int initial;
  final Widget Function(BuildContext context, int state) builder;

  @override
  Widget build(BuildContext context) {
    final state = useState(initial);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space6,
      children: [
        Flexible(child: builder(context, state.value)),
        Switchboard(
          states: states,
          state: state.value,
          onChanged: (next) => state.value = next,
        ),
      ],
    );
  }
}

/// What the running world of a story can go between.
///
/// [current] reads where the panel is now, since it also gets somewhere by
/// itself, such as after Retry.
final class WorldStates {
  const WorldStates({
    required this.names,
    required this.current,
    required this.go,
  });

  final List<String> names;
  final int Function(Ref ref) current;
  final void Function(World world, int state) go;
}

/// The [Switchboard] of [world], below its panel and out of its reach, so it
/// can be pressed whatever covers the panel.
///
/// It listens to the world without a provider scope. A world has one, around
/// its panel, and a second would update the widgets of the panel during a build.
class WorldSwitchboard extends HookWidget {
  const WorldSwitchboard({
    required this.world,
    required this.states,
    super.key,
  });

  final World world;
  final WorldStates states;

  @override
  Widget build(BuildContext context) {
    final current = useMemoized(() => Provider(states.current), [world]);
    final state = useState(0);
    useEffect(() {
      void show(int now) {
        // The world also changes while the panel builds.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) state.value = now;
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      }

      return world.container
          .listen(current, (_, now) => show(now), fireImmediately: true)
          .close;
    }, [current]);
    return OutsidePanel(
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space3),
        child: Center(
          heightFactor: 1,
          child: Switchboard(
            states: states.names,
            state: state.value,
            onChanged: (next) => states.go(world, next),
          ),
        ),
      ),
    );
  }
}

/// Draws [child] the way the panel does, next to a panel and not in it.
class OutsidePanel extends StatelessWidget {
  const OutsidePanel({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: PanelRoot(
      child: Surface(
        color: context.colors.ground,
        foreground: context.colors.contentPrimary,
        secondaryForeground: context.colors.contentSecondary,
        child: ColoredBox(color: context.colors.ground, child: child),
      ),
    ),
  );
}
