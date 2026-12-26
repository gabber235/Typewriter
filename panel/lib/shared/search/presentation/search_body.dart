import "package:typewriter_panel/typewriter_panel.dart";

/// What assistive technology reads while the first results load.
const searchLoadingSemanticLabel = "Loading results";

typedef SearchFrameBuilder = Widget Function({
  required Widget queryBar,
  required Widget searchResults,
});

/// Lays out one search interaction inside a [SearchRoot].
///
/// [frameBuilder] places the shared query and results.
///
/// This widget wires the controller to the query bar, tree results, action
/// shortcuts and action feedback. It does not create the controller;
/// an ancestor must provide [searchProvider].
class SearchBody extends HookConsumerWidget {
  const SearchBody({
    required this.searchHint,
    required this.frameBuilder,
    required this.loading,
    this.rowRenderers = const {},
    this.surfaceStyle,
    this.queryDecoration,
    this.queryStyle,
    this.queryAlignment = TextAlign.start,
    this.queryTrailing,
    this.inputFieldController,
    this.empty,
    this.shrinkWrap = false,
    this.onQueryDismiss,
    this.textFieldActions,
    this.selectAllOnFocus = false,
    this.openableSections = false,
    super.key,
  });

  final SearchFrameBuilder frameBuilder;
  final bool shrinkWrap;
  final VoidCallback? onQueryDismiss;
  final List<ActionShortcut>? textFieldActions;
  final bool selectAllOnFocus;

  /// Whether each group of results can be shown on its own as a full list.
  final bool openableSections;
  final SearchSurfaceStyle? surfaceStyle;
  final InputDecoration? queryDecoration;
  final TextStyle? queryStyle;
  final TextAlign queryAlignment;

  /// Builds the end of the query field; see [QueryBar.trailing].
  final QueryBarTrailingBuilder? queryTrailing;

  /// The focus of the query field, for an owner that opens the search again
  /// while it is still on screen. Null leaves it to this search.
  final InputFieldController? inputFieldController;
  final Widget? empty;
  final Widget loading;
  final String searchHint;
  final Map<String, SearchResultRowBuilder> rowRenderers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ownInputFieldController = useInputFieldController(
      inputDebugLabel: "Search QueryBar",
      surroundingDebugLabel: "Surrounding Search QueryBar",
    );
    final inputFieldController =
        this.inputFieldController ?? ownInputFieldController;
    useEffect(() {
      // Opening search is an explicit focus transfer. Autofocus alone yields
      // to the previously focused sibling when an inline field is reopened.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) inputFieldController.requestInputFocus();
      });
      return null;
    }, [inputFieldController]);
    final controller = ref.watch(searchProvider)!;
    void submit() {
      final result = controller.submitTarget;
      if (result != null) unawaited(controller.activate(result));
    }

    final surface = Actions(
      actions: {
        if (controller.canClose)
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) => controller.close(),
          ),
      },
      child: SearchShortcuts(
        child: frameBuilder(
          queryBar: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadiusGeometry.only(
                  topLeft: Radius.circular(12),
                  topRight: Radius.circular(12),
                ),
                child: Stack(
                  clipBehavior: .none,
                  children: [
                    QueryBar(
                      inputFieldController: inputFieldController,
                      query: controller.query,
                      trailing: queryTrailing,
                      onDismiss: onQueryDismiss,
                      onCancel: onQueryDismiss,
                      textFieldActions: [
                        ...?textFieldActions,
                        ActionShortcut(
                          command: FieldCommands.useResult,
                          priority: 1500,
                          show: false,
                          onInvoke: (_) => submit(),
                        ),
                      ],
                      selectAllOnFocus: selectAllOnFocus,
                      onQueryChanged: controller.updateQuery,
                      selectors: controller.selectors,
                      completeSelector: controller.completeSelector,
                      validationIssues: controller.validationIssues,
                      autofocus: EditorTextFieldAutoFocus.textField,
                      style: queryStyle,
                      textAlign: queryAlignment,
                      inputDecoration:
                          (queryDecoration ?? const InputDecoration()).copyWith(
                            hintText: searchHint,
                          ),
                      onSubmitted: (_) => submit(),
                    ),
                    if (controller.snapshot.status == .loading &&
                        controller.snapshot.nodes.isEmpty)
                      Semantics(
                        container: true,
                        child: LinearProgressIndicator(
                          semanticsLabel: searchLoadingSemanticLabel,
                          backgroundColor: Colors.transparent,
                        ),
                      ),
                  ],
                ),
              ),
              // A field has no room for the outcome of commands, nor any commands.
              if (surfaceStyle?.results != SearchResultLayout.inline)
                const SearchCommandInfo(),
            ],
          ),
          searchResults: Actions(
            actions: {
              DismissIntent: CallbackAction<DismissIntent>(
                onInvoke: (_) => inputFieldController.requestSurroundingFocus(),
              ),
            },
            child: SearchTreeResults(
              rowRenderers: rowRenderers,
              shrinkWrap: shrinkWrap,
              empty: empty,
              loading: loading,
              openableSections: openableSections,
              onFocusLost: inputFieldController.requestSurroundingFocus,
            ),
          ),
        ),
      ),
    );
    return surfaceStyle == null
        ? surface
        : SearchSurfaceAppearance(style: surfaceStyle!, child: surface);
  }
}
