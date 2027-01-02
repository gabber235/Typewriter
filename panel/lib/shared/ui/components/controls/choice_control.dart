import "package:typewriter_panel/typewriter_panel.dart";

/// Lets a person pick one of [choices], in the shape that suits how many there
/// are.
///
/// * One choice that is already picked shows nothing, because there is nothing
///   to decide.
/// * Up to three that fit next to each other are a [ChoiceBar], so every
///   choice is in view and one press takes it.
/// * Anything else is a [Dropdown].
///
/// The caller owns the value. [SelectionInitialization] picks the first one.
class ChoiceControl<T extends Object> extends StatelessWidget {
  const ChoiceControl({
    required this.choices,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
    this.defaultValue,
    this.initialization = SelectionInitializationPolicy.automatic,
    this.semanticLabel,
    this.look = const FieldLook(),
    this.hidesDecided = true,
    super.key,
  });

  final List<Choice<T>> choices;
  final T? selected;
  final ValueChanged<T> onSelected;
  final bool enabled;
  final T? defaultValue;
  final SelectionInitializationPolicy initialization;

  /// What the choice is about, for a screen reader.
  final String? semanticLabel;

  /// The look of the dropdown.
  final FieldLook look;

  /// Whether the only choice shows nothing once it is picked.
  final bool hidesDecided;

  static const _mostInBar = 3;

  @override
  Widget build(BuildContext context) {
    final decided =
        hidesDecided &&
        choices.length == 1 &&
        (choices.single.value == selected ||
            selected == null &&
                enabled &&
                choices.single.enabled &&
                initialization == SelectionInitializationPolicy.automatic);
    return SelectionInitialization<T>(
      selected: selected,
      defaultValue: defaultValue,
      choices: [
        for (final choice in choices)
          if (choice.enabled) choice.value,
      ],
      enabled: enabled,
      policy: initialization,
      onSelected: (value) {
        if (value != null) onSelected(value);
      },
      child: decided
          ? const SizedBox.shrink()
          : choices.isEmpty || choices.length > _mostInBar
          ? _dropdown()
          : LayoutBuilder(
              builder: (context, constraints) =>
                  ChoiceBar.widthFor(context, choices) > constraints.maxWidth
                  ? _dropdown()
                  : ChoiceBar<T>(
                      choices: choices,
                      selected: selected,
                      onSelected: onSelected,
                      enabled: enabled,
                      semanticLabel: semanticLabel,
                      fill: look.shape.fill,
                      radius: look.shape.radius,
                    ),
            ),
    );
  }

  Widget _dropdown() => Dropdown<T>(
    choices: choices,
    selected: selected,
    onSelected: onSelected,
    enabled: enabled,
    initialization: SelectionInitializationPolicy.explicit,
    semanticLabel: semanticLabel,
    look: look,
  );
}
