import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Converts a Flutter color into the signed ARGB value required by Skir.
extension FlutterColorToSkir on Color {
  skir.Color toSkirColor() => skir.Color(argb: toARGB32().toSigned(32));
}
