import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Shows something else in the place of some fields of the presentations below,
/// such as that several resources differ there. The rest keeps its layout.
class FieldStandIns extends InheritedWidget {
  const FieldStandIns({required this.fields, required super.child, super.key});

  /// What stands at each location, given the label of the field.
  final Map<skir.ValueLocation, Widget Function(String label)> fields;

  static Widget? at(
    BuildContext context,
    skir.ValueLocation? location,
    String Function() label,
  ) => context
      .dependOnInheritedWidgetOfExactType<FieldStandIns>()
      ?.fields[location]
      ?.call(label());

  @override
  bool updateShouldNotify(FieldStandIns oldWidget) =>
      fields != oldWidget.fields;
}
