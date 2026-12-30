import "package:typewriter_panel/typewriter_panel.dart";

const _lightResizeColor = Color(0xFF005C99);
const _darkResizeColor = Color(0xFF70C6FF);

/// The brand blue app bar display shared by every resize mode.
mixin ResizeModeDisplay on ModeDisplay {
  @override
  Widget buildDisplay(BuildContext context) {
    return ModeDisplayChip(
      label: "Resize",
      color: context.isDarkMode ? _darkResizeColor : _lightResizeColor,
      backgroundColor: context.modeTint(context.colors.brand),
    );
  }
}
