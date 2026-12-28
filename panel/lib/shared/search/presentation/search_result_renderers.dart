import "package:typewriter_panel/typewriter_panel.dart";

part "search_result_renderers.freezed.dart";

/// Context passed to a result row renderer.
///
/// [selected] reflects controller selection. [focused] includes both keyboard
/// focus and the active preview result. [loading] is true when a command
/// currently affects this result. [onTap] applies the presentation's selection
/// or single selection activation behavior.
@freezed
abstract class SearchResultRowContext with _$SearchResultRowContext {
  const factory SearchResultRowContext({
    required SearchResult result,
    required bool selected,
    required bool focused,
    required bool loading,
    required VoidCallback? onTap,
    ShortcutActivator? shortcutActivator,
  }) = _SearchResultRowContext;
}

/// Builds one visible result row from its controller supplied context.
typedef SearchResultRowBuilder = Widget Function(
  SearchResultRowContext context,
);

/// Returns the key of [SearchCommands.openResult] for visible result positions one
/// through nine. Other positions have no shortcut.
ShortcutActivator? searchResultShortcutActivator(int? shortcutNumber) {
  if (shortcutNumber == null || shortcutNumber < 1 || shortcutNumber > 9) {
    return null;
  }
  return const KeyBindings()
      .chordsOf(SearchCommands.openResult)[shortcutNumber - 1]
      .shown;
}

/// Fallback row shown when a source type has no registered row renderer.
///
/// Keeping the source identifier visible makes an incomplete renderer map
/// diagnosable without dropping the result from the tree.
class MissingSearchResultRendererRow extends StatelessWidget {
  const MissingSearchResultRendererRow({required this.result, super.key});

  final SearchResult result;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      title: Text(result.title ?? result.id),
      subtitle: Text("Missing renderer ${result.type.rowRendererId}"),
    );
  }
}
