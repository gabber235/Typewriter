import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

typedef AuthoredTypePreview =
    Future<skir.PreviewTypeArgumentChangeResponse> Function(
      skir.TypeSelection requested,
    );
typedef AuthoredTypeCommit = Future<EditStageResult> Function(
  skir.TypeArgumentChangePreview preview,
);

/// Keeps tentative type arguments outside the authored document until the user
/// reviews Realm repair effects. The caller owns preparation and staging of the
/// accepted preview; this widget reports that local admission result, not saved
/// or published state. Catalog checking owns type argument admissibility.
final class AuthoredTypeArgumentEditor extends StatefulWidget {
  const AuthoredTypeArgumentEditor({
    required this.selection,
    required this.catalog,
    required this.preview,
    required this.commit,
    this.enabled = true,
    this.disabledMessage,
    this.onStatus,
    super.key,
  });

  final skir.TypeSelection selection;
  final CheckedEditorCatalog catalog;
  final AuthoredTypePreview preview;
  final AuthoredTypeCommit commit;
  final bool enabled;
  final String? disabledMessage;
  final ValueChanged<String>? onStatus;

  @override
  State<AuthoredTypeArgumentEditor> createState() =>
      _AuthoredTypeArgumentEditorState();
}

final class _AuthoredTypeArgumentEditorState
    extends State<AuthoredTypeArgumentEditor> {
  late skir.TypeSelection _selection = widget.selection;
  String? _error;
  bool _working = false;

  @override
  void didUpdateWidget(covariant AuthoredTypeArgumentEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selection != oldWidget.selection) {
      _selection = widget.selection;
      _error = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final published = widget.catalog.selected(_selection);
    final parameters = published?.definition.parameters.toList() ?? const [];
    // A derived parameter's argument is never chosen, so it gets no row.
    if (parameters.every((parameter) => parameter.derived)) {
      return const SizedBox.shrink();
    }
    final changed = _selection != widget.selection;
    final pending = !widget.catalog.isFullyChosen(_selection);
    return Padding(
      padding: EdgeInsets.only(bottom: context.spacing.space1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space3,
        children: [
          for (final (index, parameter) in parameters.indexed)
            if (!parameter.derived)
              _argument(
                context,
                index: index,
                label: parameter.inWords(
                  alone: parameters.where((it) => !it.derived).length == 1,
                  of: widget.catalog
                      .selectionDisplay(widget.selection)
                      ?.name
                      .nullIfEmpty,
                ),
                argument: _selection.chosenAt(index),
              ),
          if (!widget.enabled && widget.disabledMessage != null)
            Text(widget.disabledMessage!, style: _quiet(context))
          else if (pending)
            Text(
              "The fields that depend on this appear once it is chosen.",
              style: _quiet(context),
            ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: context.theme.textTheme.bodySmall?.copyWith(
                  color: context.colors.contentDanger,
                ),
              ),
            ),
          ChangingSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topLeft,
            child: changed
                ? SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: context.spacing.space2,
                      runSpacing: context.spacing.space1,
                      children: [
                        Button(
                          label: "Keep it as it was",
                          strength: ButtonStrength.plain,
                          size: ButtonSize.small,
                          onPressed: _working
                              ? null
                              : () => setState(() {
                                  _selection = widget.selection;
                                  _error = null;
                                }),
                        ),
                        Button(
                          label: "See what changes",
                          size: ButtonSize.small,
                          strength: ButtonStrength.solid,
                          onPressed: _working || !widget.enabled
                              ? null
                              : () => _preview(_selection),
                        ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  TextStyle? _quiet(BuildContext context) => context.theme.textTheme.bodySmall
      ?.copyWith(color: Surface.secondaryForegroundOf(context));

  Widget _argument(
    BuildContext context, {
    required int index,
    required String label,
    required skir.TypeUse? argument,
  }) {
    final available = !_working && widget.enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space1,
      children: [
        Text(label, style: context.theme.textTheme.labelMedium),
        Well(
          enabled: available,
          child: Row(
            children: [
              Expanded(
                child: Pressable(
                  radius: Well.radius,
                  label: argument == null
                      ? "$label: choose"
                      : "$label: ${widget.catalog.typeUseName(argument)}",
                  onPressed: available ? () => _choose(index, label) : null,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: controlHeight),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.spacing.space3,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              argument == null
                                  ? "Choose"
                                  : widget.catalog.typeUseName(argument),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.theme.textTheme.bodyMedium
                                  ?.copyWith(
                                    color: argument == null
                                        ? Surface.secondaryForegroundOf(context)
                                        : null,
                                  ),
                            ),
                          ),
                          const Icon(Icons.unfold_more_rounded, size: 18),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (argument != null)
                Button.icon(
                  label: "Empty $label",
                  size: ButtonSize.small,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: available
                      ? () => setState(() {
                          _selection = widget.catalog.clearArgument(
                            _selection,
                            index,
                          );
                          _error = null;
                        })
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _choose(int index, String name) async {
    final chosen = await showAuthoredTypeUsePicker(
      context,
      title: "Search ${name.toLowerCase()}",
      catalog: widget.catalog,
    );
    if (chosen == null || !mounted) return;
    switch (widget.catalog.chooseArgument(_selection, index, chosen)) {
      case TypeArgumentAccepted(:final selection):
        setState(() {
          _selection = selection;
          _error = null;
        });
      case TypeArgumentRejected(:final message):
        setState(() => _error = message);
    }
  }

  Future<void> _preview(skir.TypeSelection requested) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final result = await widget.preview(requested);
      if (!mounted) return;
      switch (result) {
        case skir.PreviewTypeArgumentChangeResponse_readyWrapper(:final value):
          final accepted = await showAdvancedDialog<bool>(
            context: context,
            builder: (context) =>
                _TypeRepairReview(preview: value, catalog: widget.catalog),
          );
          if (accepted == true && mounted) await _commit(value);
        case skir.PreviewTypeArgumentChangeResponse_incompleteWrapper(
          :final value,
        ):
          setState(
            () => _error = value.length == 1
                ? "Choose the last kind first"
                : "Choose the other ${value.length} kinds first",
          );
        case skir.PreviewTypeArgumentChangeResponse_invalidArgumentsErrorWrapper(
          :final value,
        ):
          setState(() => _error = value.map((item) => item.code).join("\n"));
        case skir.PreviewTypeArgumentChangeResponse_rejectedErrorWrapper(
          :final value,
        ):
          setState(() => _error = value.map((item) => item.code).join("\n"));
        default:
          setState(() => _error = "This could not be checked. Try again.");
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _commit(skir.TypeArgumentChangePreview preview) async {
    final response = await widget.commit(preview);
    if (!mounted) return;
    final message = switch (response) {
      EditStaged() => "Kind changed",
      EditUnchanged() => "Nothing changed",
      EditStageRejected(:final message) => message,
    };
    setState(() => _error = response is EditStageRejected ? message : null);
    widget.onStatus?.call(message);
  }
}

final class _TypeRepairReview extends StatelessWidget {
  const _TypeRepairReview({required this.preview, required this.catalog});

  final skir.TypeArgumentChangePreview preview;
  final CheckedEditorCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final clears = preview.clearedLocations.toList(growable: false);
    final links = preview.linkRepairs.length;
    final values = preview.edit.intents.length;
    return AlertDialog(
      title: const Text("Change the kind?"),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: context.spacing.space3,
          children: [
            Text("It becomes ${catalog.typeSelectionName(preview.next)}."),
            if (clears.isEmpty && links == 0 && values == 0)
              const Text("Everything filled in here stays.")
            else ...[
              if (clears.isNotEmpty)
                Text(
                  "These no longer fit and become empty: "
                  "${clears.map((at) => at.path.inWords.nullIfEmpty ?? "everything").toSet().toList().spoken}.",
                ),
              if (values > 0)
                Text(
                  values == 1
                      ? "1 value is adjusted to fit."
                      : "$values values are adjusted to fit.",
                ),
              if (links > 0)
                Text(
                  links == 1
                      ? "1 link is adjusted to fit."
                      : "$links links are adjusted to fit.",
                ),
            ],
          ],
        ),
      ),
      actions: [
        Button(
          label: "Cancel",
          strength: ButtonStrength.plain,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        Button(
          label: "Change it",
          strength: ButtonStrength.solid,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

extension TypeParameterInWords on skir.TypeParameter {
  /// What a creator chooses here. Definitions often name a parameter by one
  /// letter, which tells nobody anything.
  ///
  /// The only choice of a type tells which kind of it this is, so it is called
  /// after what the type is [of], such as an event.
  String inWords({required bool alone, String? of}) => switch (name) {
    _ when alone && of != null && name.length == 1 =>
      "Kind of ${of.toLowerCase()}",
    "K" => "Kind of key",
    "V" => "Kind of value",
    "E" => "Kind of item",
    _ when name.length == 1 =>
      alone ? "Kind of value" : "Kind of value ($name)",
    _ => name.sentenceCase(),
  };
}
