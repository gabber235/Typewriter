import "package:typewriter_panel/typewriter_panel.dart";

// The panel's text buttons are Material's own, except that icon, padding and
// height grow with the text a person enlarges. They carry Material's names,
// which the dependency library hides, so every button in the panel gets this.
// Only the defaults change, so a component theme and a button's own style still
// win.

/// The height Material gives a text button at standard density.
const _minimumHeight = 40.0;

/// The space above and below the content of a button at standard density.
const _verticalPadding = 8.0;

/// The size of a button's icon at the normal text size, and at double that
/// size and above.
const _iconSize = 18.0;
const _largestIconSize = 28.0;

/// [materialDefaults] with an icon that grows with the text of [context] and
/// at least [minimumPadding] around the content.
ButtonStyle _growingWithText(
  BuildContext context,
  ButtonStyle materialDefaults, {
  required VisualDensity? density,
  required EdgeInsetsGeometry minimumPadding,
}) {
  // The size Material measures button text scaling against.
  const referenceSize = 14.0;
  final scale =
      MediaQuery.textScalerOf(context).scale(referenceSize) / referenceSize;

  // Material adds the density to the height and to the padding alike, so
  // compact density would remove all space around large text. Give that space
  // back as far as a button of normal size has room for it.
  final adjustment =
      (density ?? Theme.of(context).visualDensity).baseSizeAdjustment.dy;
  final vertical =
      min(_verticalPadding, (_minimumHeight + adjustment - _iconSize) / 2) -
      adjustment;

  final padding =
      materialDefaults.padding?.resolve(const {}) ?? EdgeInsets.zero;
  return materialDefaults.copyWith(
    iconSize: WidgetStatePropertyAll(
      lerpDouble(_iconSize, _largestIconSize, clampDouble(scale - 1, 0, 1)),
    ),
    padding: WidgetStatePropertyAll(
      padding.clamp(
        minimumPadding.add(EdgeInsets.symmetric(vertical: max(0, vertical))),
        EdgeInsetsGeometry.infinity,
      ),
    ),
  );
}

/// The least side padding of a button with a container. Material starts from 24,
/// or 16 before a leading icon, and shrinks both as text grows; here they stop
/// at three quarters.
EdgeInsetsGeometry _containerPadding({required bool hasIcon}) => hasIcon
    ? const EdgeInsetsDirectional.only(start: 12, end: 18)
    : const EdgeInsets.symmetric(horizontal: 18);

/// Material's elevated button, growing with its text.
class ElevatedButton extends MaterialElevatedButton {
  const ElevatedButton({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    super.isSelected,
    required super.child,
  }) : _hasIcon = false;

  ElevatedButton.icon({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    super.isSelected,
    super.icon,
    required super.label,
    super.iconAlignment,
  }) : _hasIcon = icon != null,
       super.icon();

  final bool _hasIcon;

  static const styleFrom = MaterialElevatedButton.styleFrom;

  @override
  ButtonStyle defaultStyleOf(BuildContext context) => _growingWithText(
    context,
    super.defaultStyleOf(context),
    density: (style ?? const ButtonStyle())
        .merge(themeStyleOf(context))
        .visualDensity,
    minimumPadding: _containerPadding(hasIcon: _hasIcon),
  );
}

/// Material's filled button, also in its tonal treatment, growing with its text.
class FilledButton extends MaterialFilledButton {
  const FilledButton({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    required super.child,
  }) : _hasIcon = false;

  FilledButton.icon({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    super.icon,
    required super.label,
    super.iconAlignment,
  }) : _hasIcon = icon != null,
       super.icon();

  const FilledButton.tonal({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    required super.child,
  }) : _hasIcon = false,
       super.tonal();

  FilledButton.tonalIcon({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    super.icon,
    required super.label,
    super.iconAlignment,
  }) : _hasIcon = icon != null,
       super.tonalIcon();

  final bool _hasIcon;

  static const styleFrom = MaterialFilledButton.styleFrom;

  @override
  ButtonStyle defaultStyleOf(BuildContext context) => _growingWithText(
    context,
    super.defaultStyleOf(context),
    density: (style ?? const ButtonStyle())
        .merge(themeStyleOf(context))
        .visualDensity,
    minimumPadding: _containerPadding(hasIcon: _hasIcon),
  );
}

/// Material's outlined button, growing with its text.
class OutlinedButton extends MaterialOutlinedButton {
  const OutlinedButton({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    required super.child,
  }) : _hasIcon = false;

  OutlinedButton.icon({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    super.icon,
    required super.label,
    super.iconAlignment,
  }) : _hasIcon = icon != null,
       super.icon();

  final bool _hasIcon;

  static const styleFrom = MaterialOutlinedButton.styleFrom;

  @override
  ButtonStyle defaultStyleOf(BuildContext context) => _growingWithText(
    context,
    super.defaultStyleOf(context),
    density: (style ?? const ButtonStyle())
        .merge(themeStyleOf(context))
        .visualDensity,
    minimumPadding: _containerPadding(hasIcon: _hasIcon),
  );
}

/// Material's text button, growing with its text.
class TextButton extends MaterialTextButton {
  const TextButton({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    super.isSemanticButton,
    required super.child,
  });

  TextButton.icon({
    super.key,
    required super.onPressed,
    super.onLongPress,
    super.onHover,
    super.onFocusChange,
    super.style,
    super.focusNode,
    super.autofocus,
    super.clipBehavior,
    super.statesController,
    super.icon,
    required super.label,
    super.iconAlignment,
  }) : super.icon();

  static const styleFrom = MaterialTextButton.styleFrom;

  @override
  ButtonStyle defaultStyleOf(BuildContext context) => _growingWithText(
    context,
    super.defaultStyleOf(context),
    density: (style ?? const ButtonStyle())
        .merge(themeStyleOf(context))
        .visualDensity,
    minimumPadding: EdgeInsets.zero,
  );
}
