import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

extension ChosenTypeArguments on skir.TypeSelection {
  /// This selection with [type] chosen for the parameter at [parameter].
  skir.TypeSelection withChosen(int parameter, skir.TypeUse type) =>
      skir.TypeSelection(
        definition: definition,
        arguments: [
          for (final argument in arguments)
            if (argument.parameter != parameter) argument,
          skir.ChosenArgument(parameter: parameter, type: type),
        ]..sort((a, b) => a.parameter.compareTo(b.parameter)),
      );
}
