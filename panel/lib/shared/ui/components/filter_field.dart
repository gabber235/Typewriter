import "package:typewriter_panel/typewriter_panel.dart";

/// The search at the top of a list. It has no box of its own: the list below is
/// what it is about, so both read as one.
class FilterField extends HookWidget {
  const FilterField({
    required this.controller,
    required this.hint,
    this.focusNode,
    this.autofocus = false,
    super.key,
  });

  final TextEditingController controller;
  final String hint;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final field = useMemoized(
      () => switch (focusNode) {
        final node? => InputFieldController.fromInputFocusNode(node),
        null => InputFieldController(inputDebugLabel: "Filter"),
      },
      [focusNode],
    );
    useEffect(() => field.dispose, [field]);
    return EditorTextField(
      controller: controller,
      inputFieldController: field,
      autofocus: autofocus,
      semanticLabel: hint,
      look: FieldLook(
        hint: hint,
        leading: const Icon(Icons.search),
        shape: FieldShape(
          bare: true,
          padding: EdgeInsets.fromLTRB(
            10,
            context.spacing.space3,
            0,
            context.spacing.space3,
          ),
        ),
      ),
    );
  }
}
