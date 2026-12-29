import "package:typewriter_panel/typewriter_panel.dart";

/// The room the results take when there are enough, for nine rows and their
/// headings.
const _resultsHeight = 560.0;

/// The part of a low window the results leave to the query, the filters and
/// what is behind the palette.
const _reserved = 230.0;

/// Gives the palette its keys, wherever the focus is in it.
///
/// Each key does what a button in the palette does, so both read the same
/// state of [session].
class PaletteKeys extends StatelessWidget {
  const PaletteKeys({required this.session, required this.child, super.key});

  final PaletteSession session;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    child: child,
    builder: (context, child) {
      final controller = session.step.controller;
      return ManagedActionSet(
        shortcuts: [
          if (session.isOpen) ...[
            ActionShortcut(
              // Escape leaves the palette before it leaves the editing mode of
              // the field, so this takes the place of that shortcut.
              command: NavigationCommands.leaveMode,
              label: session.canGoBack
                  ? "Back"
                  : session.onToResults == null
                  ? "Close"
                  : session.clear == null
                  ? "Leave"
                  : "Clear",
              description: "Return to the previous step or leave the search",
              priority: 2001,
              onInvoke: (_) => session.back(),
            ),
            if (session.choices == null) ...searchListShortcuts(controller),
          ],
        ],
        child: child ?? const SizedBox.shrink(),
      );
    },
  );
}

/// Orders the Tab stops of the palette around its query.
///
/// The buttons and the filters to pick come before the query and the results
/// after it. The arrow keys reach the filters in the query.
/// Shift and Tab reaches them from the query, also while Tab there shows the
/// actions of the marked result.
class PaletteTraversal extends StatelessWidget {
  const PaletteTraversal({required this.child, super.key});

  final Widget child;

  static Widget _button(Widget child) => _at(0, child);
  static Widget _filters(Widget child) => _at(1, child);
  static Widget _query(Widget child) => _at(2, child);

  static Widget _at(double place, Widget child) =>
      FocusTraversalOrder(order: NumericFocusOrder(place), child: child);

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    policy: OrderedTraversalPolicy(
      requestFocusCallback: FollowsFocus.onlyFocus,
    ),
    child: child,
  );
}

/// The query field of the palette, between its icon and its close button.
class PaletteQueryBar extends StatelessWidget {
  const PaletteQueryBar({required this.session, super.key});

  final PaletteSession session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final request = session.step.request;
      final style = request.fieldStyle;
      return Row(
        children: [
          const SizedBox(width: 6),
          if (request.onBack case final onBack?)
            PaletteTraversal._button(
              Button.icon(
                label: "Back",
                command: NavigationCommands.leaveMode,
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () {
                  session.end(session.step);
                  onBack();
                },
              ),
            )
          else if (session.canGoBack)
            _button(
              "Previous step",
              Icons.arrow_back_rounded,
              session.back,
              command: NavigationCommands.leaveMode,
            )
          else if (style.look.leading ??
                  (style.defaultIcon
                      ? Icon(
                          Icons.search_rounded,
                          size: 18,
                          color: context.colors.contentInfo,
                        )
                      : null)
              case final icon?)
            SizedBox(
              width: context.spacing.space8,
              child: Center(child: icon),
            ),
          // Keyed, so the field keeps its focus while the buttons around it
          // come and go.
          Expanded(
            key: const ValueKey("query"),
            child: PaletteQuery(
              session: session,
              look: style.look.copyWith(hint: request.hint),
            ),
          ),
          for (final suffix in style.look.trailing)
            PaletteTraversal._button(suffix),
          _button(
            "Close",
            Icons.close_rounded,
            session.close,
            // With steps to go back to, Escape goes one back instead.
            command: session.canGoBack ? null : NavigationCommands.leaveMode,
          ),
          SizedBox(width: context.spacing.space1),
        ],
      );
    },
  );

  Widget _button(
    String tooltip,
    IconData icon,
    VoidCallback onPressed, {
    Command? command,
  }) => PaletteTraversal._button(
    Button.icon(
      label: tooltip,
      command: command,
      icon: Icon(icon),
      onPressed: onPressed,
    ),
  );
}

/// What a person types a search in: its filters, the words and the letters that
/// complete the name of a filter.
///
/// It has the keys of the search while a person types, and can stand in any
/// field. [look] gives its hint and shape.
class PaletteQuery extends StatelessWidget {
  const PaletteQuery({required this.session, required this.look, super.key});

  final PaletteSession session;
  final FieldLook look;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => _query(context),
  );

  Widget _query(BuildContext context) {
    final text = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontSize: 15)
        .merge(look.shape.text);
    final padding =
        (look.shape.padding ??
                EdgeInsets.symmetric(
                  horizontal: context.spacing.space1,
                  vertical: context.spacing.space2,
                ))
            .resolve(Directionality.of(context));
    return LayoutBuilder(
      builder: (context, constraints) => PaletteFieldRoom(
        width: constraints.maxWidth,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            PaletteTraversal._query(_field(text, padding)),
            // It can only stand behind a text that starts here.
            if (_hint(text) case final hint?
                when look.shape.align == TextAlign.start)
              Positioned.fill(
                child: PaletteTypingHint(
                  field: session.field,
                  style: text,
                  inset: padding.left,
                  child: hint,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// What stands behind the text while it is unfinished.
  Widget? _hint(TextStyle? text) {
    final query = session.shownQuery;
    if (query == null || query.cursor < query.field.length) return null;
    if (session.completion case (:final definition, :final missing)?) {
      return PaletteCompletionHint(
        missing: missing,
        style: text,
        label: _filterBy(definition),
        onComplete: session.completeName,
      );
    }
    return switch (session.remark) {
      final remark? => PaletteMissing(text: remark, style: text),
      null => null,
    };
  }

  Widget _field(TextStyle? text, EdgeInsets padding) {
    final draft = session.draft;
    final hint = session.menuHint ?? look.hint;
    return EditorTextField(
      controller: session.field,
      inputFieldController: session.queryField,
      semanticLabel: draft == null
          ? hint
          : "Filter by ${draft.definition.label.toLowerCase()}",
      semanticHint: session.remark,
      entry: TextEntry(copied: session.written),
      look: FieldLook(
        hint: hint,
        shape: FieldShape(
          bare: true,
          compact: true,
          padding: padding,
          text: text,
          hint: look.shape.hint,
          align: look.shape.align,
        ),
      ),
      keys: FieldKeys(typing: _keys()),
      events: FieldEvents(onEditingComplete: () {}),
      onSubmitted: (_) => session.submit(),
    );
  }

  List<ActionShortcut> _keys() {
    final controller = session.step.controller;
    final choices = session.choices;
    final choice = choices?.items.elementAtOrNull(session.activeChoice);
    final target = session.target;
    final completion = session.completion;
    final verb = choices != null
        ? (choice?.onChoose == null ? null : choice!.verb)
        : target != null
        ? controller.activationState(target) is SearchActivationEnabled
              ? controller.verbFor(target)
              : null
        : completion != null
        ? _filterBy(completion.definition)
        : session.filteredAway
        ? "Search everywhere"
        : session.toResults != null
        ? "Go to the results"
        : null;
    return [
      ActionShortcut.direction(
        command: SearchCommands.highlightResult,
        label: "Navigate",
        description: "Select another result",
        priority: 2002,
        show: choice != null || target != null || session.toResults != null,
        onDirection: (_, direction) =>
            session.walk(direction == TraversalDirection.down ? 1 : -1),
      ),
      if (session.removeBefore case final remove?)
        ActionShortcut(
          command: SearchCommands.removeFilter,
          priority: 2005,
          onInvoke: (_) => remove(),
        ),
      if (completion != null)
        ActionShortcut(
          command: SearchCommands.completeFilter,
          label: _filterBy(completion.definition),
          priority: 2003,
          onInvoke: (_) => session.completeName(),
        )
      else if (session.draft != null)
        ActionShortcut(
          command: SearchCommands.completeFilter,
          label: "Apply",
          description: "Filter by the marked value",
          priority: 2003,
          // The key bar names Enter for this. Without a value to apply it
          // still keeps the keyboard here.
          show: false,
          onInvoke: (_) => session.submit(),
        )
      else if (target != null &&
          controller.secondaryCommandsFor(target).isNotEmpty)
        ActionShortcut(
          command: SearchCommands.showActions,
          label: "Actions",
          priority: 2003,
          onInvoke: (_) => session.showActions(target),
        ),
      if (verb != null)
        ActionShortcut(
          command: SearchCommands.useResult,
          label: verb,
          description: target == null ? null : "Open the marked result",
          priority: 2004,
          onInvoke: controller.isBusy ? null : (_) => session.submit(),
        ),
    ];
  }

  String _filterBy(KeyValueSelectorDefinition filter) =>
      "Filter by ${filter.label.toLowerCase()}";
}

/// What the palette shows below its query: the filters, and the results or the
/// short list that stands in for them.
///
/// It is as tall as its content, up to a part of [windowHeight].
class PaletteContent extends StatelessWidget {
  const PaletteContent({
    required this.session,
    required this.windowHeight,
    super.key,
  });

  final PaletteSession session;
  final double windowHeight;

  @override
  Widget build(BuildContext context) => HookBuilder(
    builder: (context) {
      useListenable(session);
      // Nobody can use it while it folds away, so it stays as it was.
      final steps = session.steps;
      final shown = useRef<(List<PaletteStep<dynamic>>, Widget)?>(null);
      if (shown.value case (final before, final last)
          when !session.isOpen && listEquals(before, steps)) {
        return last;
      }
      final asked = session.choices;
      final waiting =
          asked != null &&
          asked.items.isEmpty &&
          asked.waiting &&
          session.step.listHeight > 0;
      final overdue = useOverdue(waiting: waiting);
      // What was there stays until there is something to choose from.
      final held = waiting && !overdue;
      final choices = held ? null : asked;
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PaletteFilterBar(session: session),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: min(
                _resultsHeight,
                max<double>(96, windowHeight - _reserved),
              ),
            ),
            child: PaletteListKeys(
              session: session,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (choices != null)
                    Flexible(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: context.spacing.space2,
                        ),
                        child: PaletteShortList(
                          session: session,
                          choices: choices,
                        ),
                      ),
                    ),
                  // A covered search keeps its place, groups and rows.
                  for (final step in session.steps)
                    _Covered(
                      key: ObjectKey(step),
                      covered: choices != null || step != session.step,
                      child: UncontrolledProviderScope(
                        container: step.container,
                        child: _PaletteResults(
                          session: session,
                          step: step,
                          held: held,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
      );
      shown.value = (steps, content);
      return content;
    },
  );
}

/// The filters of the search under its query, or nothing when it has none.
class PaletteFilterBar extends StatelessWidget {
  const PaletteFilterBar({required this.session, super.key});

  final PaletteSession session;

  @override
  Widget build(BuildContext context) {
    final filters = session.filters;
    if (filters.isEmpty) return const SizedBox.shrink();
    return ManagedActionSet(
      shortcuts: [_backToQuery(session)],
      child: PaletteTraversal._filters(
        PaletteFilters(
          filters: filters,
          used: {for (final filter in session.applied) filter.definition.id},
          open:
              (session.draft?.definition ?? session.completion?.definition)?.id,
          onFilter: session.startFilter,
          onMore: session.showFilters,
        ),
      ),
    );
  }
}

/// Gives the list under the query the keys that work while the focus is in it.
class PaletteListKeys extends StatelessWidget {
  const PaletteListKeys({
    required this.session,
    required this.child,
    super.key,
  });

  final PaletteSession session;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controller = session.step.controller;
    final result = controller.currentPreview;
    return ManagedActionSet(
      shortcuts: [
        _backToQuery(session),
        if (session.choices == null && result != null)
          searchSelectShortcut(controller, result),
      ],
      child: child,
    );
  }
}

ActionShortcut _backToQuery(PaletteSession session) => ActionShortcut(
  command: NavigationCommands.leaveMode,
  label: "Back to search",
  description: "Return to the query",
  priority: 2005,
  onInvoke: (_) => session.focusQuery(),
);

/// The [choices] that take the place of the results, or why there are none.
class PaletteShortList extends StatelessWidget {
  const PaletteShortList({
    required this.session,
    required this.choices,
    super.key,
  });

  final PaletteSession session;
  final PaletteChoices choices;

  @override
  Widget build(BuildContext context) => choices.items.isEmpty
      ? PaletteMessage(
          height: choices.waiting ? session.step.listHeight : 0,
          child: Text(choices.message),
        )
      : PaletteChoiceList(
          key: ValueKey(choices.title),
          choices: choices,
          active: session.activeChoice,
        );
}

class _Covered extends StatelessWidget {
  const _Covered({required this.covered, required this.child, super.key});

  final bool covered;
  final Widget child;

  @override
  Widget build(BuildContext context) => Flexible(
    fit: FlexFit.loose,
    flex: covered ? 0 : 1,
    child: Offstage(
      offstage: covered,
      // A command that waits for the step above animates its row and notice.
      child: TickerMode(
        enabled: !covered,
        child: ExcludeFocus(excluding: covered, child: child),
      ),
    ),
  );
}

/// A line of text in the place of the results, at least [height] tall.
class PaletteMessage extends StatelessWidget {
  const PaletteMessage({required this.child, this.height = 0, super.key});

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: height),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        context.spacing.space4,
        context.spacing.space3,
        context.spacing.space4,
        context.spacing.space3,
      ),
      child: Semantics(
        liveRegion: true,
        child: DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: context.colors.contentSecondary),
          child: child,
        ),
      ),
    ),
  );
}

/// The results of one [step], with what its last command did.
class _PaletteResults extends ConsumerWidget {
  const _PaletteResults({
    required this.session,
    required this.step,
    required this.held,
  });

  final bool held;

  final PaletteSession session;
  final PaletteStep<dynamic> step;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(searchProvider)!;
    final results = Padding(
      padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
      child: PaletteHeightReport(
        onHeight: (height) {
          if (controller.shownNodes.isNotEmpty) step.listHeight = height;
        },
        child: SearchActionsScope(
          showActions: session.showActions,
          child: SearchTreeResults(
            rowRenderers: step.request.rowRenderers,
            shrinkWrap: true,
            held: held,
            openableSections: step.request.openableSections,
            onFocusLost: session.focusQuery,
            loading: PaletteMessage(
              height: step.listHeight,
              child: const Text(searchLoadingSemanticLabel),
            ),
            empty: controller.snapshot.guidance.isNotEmpty
                ? const SizedBox.shrink()
                : session.filteredAway
                ? PaletteNothingInFilters(
                    onEverywhere: session.searchEverywhere,
                  )
                : PaletteMessage(
                    child: Text(
                      session.remark ??
                          controller.validationIssues.firstOrNull ??
                          "No results. Try other words.",
                    ),
                  ),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A closing palette does not tell what the command that closed it did.
        if (session.isOpen)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.spacing.space2),
            child: const SearchCommandInfo(),
          ),
        Flexible(child: results),
      ],
    );
  }
}

/// Says that the filters leave nothing, with a way to go on without them.
class PaletteNothingInFilters extends StatelessWidget {
  const PaletteNothingInFilters({required this.onEverywhere, super.key});

  final VoidCallback onEverywhere;

  @override
  Widget build(BuildContext context) => PaletteMessage(
    child: Wrap(
      spacing: context.spacing.space3,
      runSpacing: context.spacing.space2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text("Nothing found with these filters."),
        Button(
          label: "Search everywhere",
          size: ButtonSize.small,
          command: SearchCommands.useResult,
          onPressed: onEverywhere,
        ),
      ],
    ),
  );
}

/// The filled box around the palette's query, with a ring while it has the
/// keyboard.
class PaletteQueryBox extends StatelessWidget {
  const PaletteQueryBox({
    required this.session,
    required this.child,
    this.fill,
    super.key,
  });

  final PaletteSession session;
  final Color? fill;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fill = this.fill ?? context.colors.canvas;
    final radius = context.shapes.mediumBorderRadius;
    return ListenableBuilder(
      listenable: session.queryField.inputFocusNode,
      builder: (context, child) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: fill, borderRadius: radius),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: session.queryField.inputFocusNode.hasFocus
              ? Border.all(color: context.colors.focusRing, width: 1.5)
              : null,
        ),
        child: child,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Surface(color: fill, child: child),
      ),
    );
  }
}
