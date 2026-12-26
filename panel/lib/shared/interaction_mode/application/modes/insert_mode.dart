import "package:typewriter_panel/typewriter_panel.dart";

const _insertColor = Color(0xFF9166EC);
const _lightInsertColor = Color(0xFF6334AC);
const _darkInsertColor = Color(0xFFC3A6FF);

/// Interaction mode for editing the input field identified by [id].
///
/// Input field registration owns the lifecycle of this ID. Leaving the field,
/// dismissing its input, or disposing its registration returns the shared mode
/// to [NormalMode] when this instance is still current.
class InsertMode extends InteractionMode with ModeDisplay, ModeShortcut {
  const InsertMode([this.id = ""]);

  /// Identifier of the registered input field receiving text input.
  final String id;

  @override
  String get name => "Insert";

  @override
  CommandMode get commandMode => CommandMode.typing;

  @override
  Widget buildDisplay(BuildContext context) {
    return ModeDisplayChip(
      label: "Insert",
      color: context.isDarkMode ? _darkInsertColor : _lightInsertColor,
      backgroundColor: context.modeTint(_insertColor),
    );
  }

  @override
  List<ActionShortcut> getShortcuts() => [escapeToNormalAction()];
}
