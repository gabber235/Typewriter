import "package:typewriter_panel/typewriter_panel.dart";

/// The search at the top of a list. It has no box of its own: the list below is
/// what it is about, so both read as one.
class FilterField extends StatelessWidget {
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
    final style = Theme.of(context).textTheme.bodyMedium;
    return DefaultTextEditingShortcuts(
      child: Row(
        children: [
          Padding(
            // Lines up with the icons and labels of the entries below.
            padding: EdgeInsets.only(
              left: menuPadding + context.spacing.space2,
              right: 10,
            ),
            child: Icon(
              Icons.search,
              size: 18,
              color: context.colors.contentSecondary,
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              style: style,
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                hintText: hint,
                hintStyle: style?.copyWith(
                  color: context.colors.contentSecondary,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(
                  vertical: context.spacing.space3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
