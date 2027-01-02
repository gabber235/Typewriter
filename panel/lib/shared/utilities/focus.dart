import "package:typewriter_panel/typewriter_panel.dart";

extension FocusInto on FocusNode {
  /// Whether typing goes into this.
  bool get isText =>
      context?.findAncestorWidgetOfExactType<EditableText>() != null;

  /// The first text below this that a person can type in.
  FocusNode? get firstText => descendants.firstWhereOrNull((it) => it.isText);

  /// Goes to the first control below this, ready to type when that is a field.
  void goInside() {
    final first = traversalDescendants.firstOrNull;
    (first?.firstText ?? first)?.requestFocus();
  }
}
