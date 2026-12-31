import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/story.dart";

/// Settings of a join code. The whole row belongs to its switch.
@widgetbook.UseCase(
  name: "Switch",
  type: Switch,
  path: "Building blocks/Choices",
)
Widget switchUseCase(BuildContext context) => _Column(
  builder: (context) {
    final active = useState(true);
    final automatic = useState(false);
    return [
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
    ];
  },
);

/// The top box stands for the three below it, so it can also be half on.
@widgetbook.UseCase(
  name: "Checkbox",
  type: Checkbox,
  path: "Building blocks/Choices",
)
Widget checkboxUseCase(BuildContext context) => _Column(
  builder: (context) {
    const names = ["Quests", "Dialogue", "Cinematics"];
    final chosen = useState({names.first});
    return [
      Checkbox(
        label: const Text("Everything"),
        value: chosen.value.length == names.length,
        mixed: chosen.value.isNotEmpty && chosen.value.length < names.length,
        onChanged: (on) => chosen.value = on ? names.toSet() : {},
      ),
      for (final name in names)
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
    ];
  },
);

/// One answer where every answer needs an explanation.
@widgetbook.UseCase(
  name: "Radio buttons",
  type: RadioList,
  path: "Building blocks/Choices",
)
Widget radioUseCase(BuildContext context) => _Column(
  builder: (context) {
    final scope = useState("realm");
    return [
      RadioList<String>(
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
      ),
    ];
  },
);

/// A number where the place in its range says more than the digits.
@widgetbook.UseCase(
  name: "Slider",
  type: Slider,
  path: "Building blocks/Choices",
)
Widget sliderUseCase(BuildContext context) => _Column(
  builder: (context) {
    final volume = useState(0.6);
    final temperature = useState(12.0);
    final players = useState(4.0);
    return [
      const Text("Volume, typed up to 200%"),
      Slider(
        semanticLabel: "Volume",
        value: volume.value,
        range: const SliderRange(0, 1, highest: 2),
        display: (value) => "${(value * 100).round()}%",
        typedUnit: 0.01,
        onChanged: (value) => volume.value = value,
      ),
      const SizedBox(height: 12),
      const Text("Temperature, typed as cold or hot as you like"),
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
      const SizedBox(height: 12),
      const Text("Players in a party, never more than 8"),
      Slider(
        semanticLabel: "Players in a party",
        value: players.value,
        range: const SliderRange(1, 8, divisions: 7),
        display: (value) => "${value.round()}",
        onChanged: (value) => players.value = value,
      ),
      const SizedBox(height: 12),
      const Text("Unavailable"),
      const Slider(semanticLabel: "Unavailable", value: 0.3, onChanged: null),
    ];
  },
);

/// Roles that turn on and off while all of them stay in view.
@widgetbook.UseCase(
  name: "Toggle chips",
  type: ToggleChip,
  path: "Building blocks/Choices",
)
Widget toggleChipUseCase(BuildContext context) => _Column(
  builder: (context) {
    const roles = {
      "Admin": Colors.orange,
      "Writer": Colors.blue,
      "Builder": Colors.green,
      "Reviewer": Colors.purple,
    };
    final chosen = useState({"Writer"});
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final MapEntry(key: role, value: color) in roles.entries)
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
      ),
    ];
  },
);

class _Column extends HookWidget {
  const _Column({required this.builder});

  final List<Widget> Function(BuildContext context) builder;

  @override
  Widget build(BuildContext context) => Story(
    const [],
    at: PanelLocation.component(
      SizedBox(
        width: 360,
        child: HookBuilder(
          builder: (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: builder(context),
          ),
        ),
      ),
    ),
  );
}
