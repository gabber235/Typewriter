import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_groups.dart";

/// What a person turns on and off, or picks one of. The whole row belongs to
/// its control, and the last of each kind cannot be used.
@widgetbook.UseCase(
  name: "Switches, checkboxes and chips",
  type: Checkbox,
  path: "Building blocks/Buttons and choices",
)
Widget choicesUseCase(BuildContext context) => const Story(
  [],
  at: PanelLocation.component(
    StoryGroups(
      width: 420,
      groups: [
        StoryGroup("Turns on at once", [_Switches()], stacked: true),
        StoryGroup("Any of a few. The first stands for the three below it", [
          _Checkboxes(),
        ], stacked: true),
        StoryGroup("One of a few, where each needs an explanation", [
          _Scope(),
        ], stacked: true),
        StoryGroup("Any of a few that all stay in view", [_Roles()]),
      ],
    ),
  ),
);

class _Switches extends HookWidget {
  const _Switches();

  @override
  Widget build(BuildContext context) {
    final active = useState(true);
    final automatic = useState(false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Switch(
          label: const Text("Active"),
          value: active.value,
          onChanged: (on) => active.value = on,
        ),
        Switch(
          label: const Text("Accept everyone at once"),
          value: automatic.value,
          onChanged: (on) => automatic.value = on,
        ),
        const Switch(
          label: Text("Managed by the owner"),
          value: true,
          onChanged: null,
        ),
      ],
    );
  }
}

class _Checkboxes extends HookWidget {
  const _Checkboxes();

  static const _names = ["Quests", "Dialogue", "Cinematics"];

  @override
  Widget build(BuildContext context) {
    final chosen = useState({_names.first});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Checkbox(
          label: const Text("Everything"),
          value: chosen.value.length == _names.length,
          mixed: chosen.value.isNotEmpty && chosen.value.length < _names.length,
          onChanged: (on) => chosen.value = on ? _names.toSet() : {},
        ),
        for (final name in _names)
          Padding(
            padding: const EdgeInsets.only(left: 30),
            child: Checkbox(
              label: Text(name),
              value: chosen.value.contains(name),
              onChanged: (on) => chosen.value = on
                  ? {...chosen.value, name}
                  : chosen.value.difference({name}),
            ),
          ),
        const Checkbox(
          label: Text("Archived pages"),
          value: true,
          onChanged: null,
        ),
      ],
    );
  }
}

class _Scope extends HookWidget {
  const _Scope();

  @override
  Widget build(BuildContext context) {
    final scope = useState("realm");
    return RadioList<String>(
      selected: scope.value,
      onSelected: (value) => scope.value = value,
      options: const [
        RadioOption(
          value: "realm",
          label: Text("Entire realm"),
          detail: Text("Every player notices it, wherever they are"),
        ),
        RadioOption(
          value: "places",
          label: Text("Selected places"),
          detail: Text("Applies nowhere until you add places"),
        ),
        RadioOption(
          value: "network",
          label: Text("Every realm"),
          detail: Text("Only the owner can choose this"),
          enabled: false,
        ),
      ],
    );
  }
}

class _Roles extends HookWidget {
  const _Roles();

  static const _roles = {
    "Admin": Colors.orange,
    "Writer": Colors.blue,
    "Builder": Colors.green,
    "Reviewer": Colors.purple,
  };

  @override
  Widget build(BuildContext context) {
    final chosen = useState({"Writer"});
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(key: role, value: color) in _roles.entries)
          ToggleChip(
            label: role,
            color: color,
            selected: chosen.value.contains(role),
            onChanged: (on) => chosen.value = on
                ? {...chosen.value, role}
                : chosen.value.difference({role}),
          ),
        const ToggleChip(label: "Owner", selected: false, onChanged: null),
      ],
    );
  }
}

/// A number where the place in its range says more than the digits. Stand on
/// one and type a number, also past the end of the bar where that is allowed.
@widgetbook.UseCase(
  name: "Slider",
  type: Slider,
  path: "Building blocks/Buttons and choices",
)
Widget sliderUseCase(BuildContext context) =>
    const Story([], at: PanelLocation.component(_Sliders()));

class _Sliders extends HookWidget {
  const _Sliders();

  @override
  Widget build(BuildContext context) {
    final volume = useState(0.6);
    final temperature = useState(12.0);
    final players = useState(4.0);
    return StoryGroups(
      width: 420,
      groups: [
        StoryGroup("Volume, typed up to 200%", [
          Slider(
            semanticLabel: "Volume",
            value: volume.value,
            range: const SliderRange(0, 1, highest: 2),
            display: (value) => "${(value * 100).round()}%",
            typedUnit: 0.01,
            onChanged: (value) => volume.value = value,
          ),
        ], stacked: true),
        StoryGroup("Temperature, typed as cold or hot as you like", [
          Slider(
            semanticLabel: "Temperature",
            value: temperature.value,
            range: const SliderRange(
              -20,
              40,
              lowest: -273,
              highest: double.infinity,
              divisions: 60,
            ),
            look: const SliderLook(showTicks: false),
            display: (value) => "${value.round()} °C",
            onChanged: (value) => temperature.value = value,
          ),
        ], stacked: true),
        StoryGroup("Players in a party, never more than 8", [
          Slider(
            semanticLabel: "Players in a party",
            value: players.value,
            range: const SliderRange(1, 8, divisions: 7),
            display: (value) => "${value.round()}",
            onChanged: (value) => players.value = value,
          ),
        ], stacked: true),
        const StoryGroup("Unavailable", [
          Slider(semanticLabel: "Unavailable", value: 0.3, onChanged: null),
        ], stacked: true),
      ],
    );
  }
}
