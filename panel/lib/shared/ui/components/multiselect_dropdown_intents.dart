part of "multiselect_dropdown.dart";

/// Receives the labels parsed from the editable multiselect input.
typedef ChangeTags = void Function(List<String> tags);

/// Builds the inline widget used to display one selected label.
typedef LabelWidgetBuilder = Widget Function(
  BuildContext context,
  String label,
);
