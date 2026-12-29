import "package:typewriter_panel/typewriter_panel.dart";

/// One search of an open palette, with what the person did in it.
///
/// It stays complete while another step covers it: its controller goes on, and
/// its query comes back with the step.
final class PaletteStep<T> {
  PaletteStep._(this.request, PaletteSession session) {
    container = ProviderContainer(
      parent: session.parent,
      overrides: [
        // The dependencies of the search may rebuild this provider, and the
        // person's session has to outlast that.
        searchProvider.overrideWith(
          (ref) => _controller ??= request.borrowed ?? _create(ref, session),
        ),
      ],
    )..listen(searchProvider, (_, _) {});
    // A search that cannot start reports its own error here.
    container.read(searchProvider);
    _changed = () => session._controllerChanged(this);
    controller.addListener(_changed);
    _read();
  }

  final PaletteRequest<T> request;
  late final ProviderContainer container;
  late final VoidCallback _changed;
  final _completer = Completer<T?>();
  SearchController<T>? _controller;
  SearchController<T> get controller => _controller!;

  /// The query as the person edits it.
  late FilteredQuery query;

  /// What the field holds of [query] with its cursor, while something else is
  /// in the field.
  late TextEditingValue value;

  /// The query the controller had last.
  late String _query;

  /// Takes over the query of the controller.
  void _read() {
    _query = controller.query;
    query = FilteredQuery.parse(_query, controller.selectors);
    value = _ending(query.field);
  }

  PaletteMenu? _menu;
  late final _suggestions = QuerySuggestionSession(
    completeSelector: controller.completeSelector,
  );
  StreamSubscription<SearchSelectorCompletionResult>? _answers;
  SearchSelectorCompletionRequest? _asked;

  /// The height of the last list, which stays while its successor loads.
  double listHeight = 0;

  SearchController<T> _create(Ref ref, PaletteSession session) {
    final SearchContribution(
      session: search,
      :baseSelectors,
      :hostEffectExecutors,
    ) = request.contributionBuilder!(
      ref,
    );
    return SearchController<T>(
      session: search,
      baseSelectors: baseSelectors,
      prompts: session.prompts,
      hostEffectExecutors: hostEffectExecutors,
      onCloseRequested: () => session.end(this),
      onCompleted: (value) => session.end(this, value),
    );
  }

  void _complete(Object? value) {
    if (!_completer.isCompleted) _completer.complete(value as T?);
  }

  /// Lets go of the search. A command that already finished still applies its
  /// effects, which read from [container].
  void _release() {
    unawaited(_answers?.cancel());
    if (_answers != null) _suggestions.dispose();
    if (request.borrowed != null) {
      controller.removeListener(_changed);
      container.dispose();
    } else if (controller.isApplyingOutcome) {
      unawaited(controller.outcomeApplied.whenComplete(_dispose));
    } else {
      _dispose();
    }
  }

  void _dispose() {
    controller.dispose();
    container.dispose();
  }
}

/// A short list that takes the place of the results of a step.
final class PaletteMenu {
  PaletteMenu({required this.title, required this.hint, required this.choices});

  final String title;
  final String hint;
  final List<PaletteChoice> choices;
}

/// Everything one open palette holds, from opening to closing.
///
/// The palette is a stack of searches. A command of one search can ask for more
/// with another search, which ends with an answer and brings the first one back
/// as it was. All of them share one query field, which keeps the keyboard.
final class PaletteSession extends ChangeNotifier {
  PaletteSession({
    required this.parent,
    required this.prompts,
    required this.onClosed,
    this.onToResults,
    InputFieldController? queryField,
  }) : queryField =
           queryField ?? InputFieldController(inputDebugLabel: "Palette query"),
       _ownsQueryField = queryField == null {
    field.addListener(_fieldChanged);
    this.queryField.surroundingFocusNode.addListener(_queryFocusChanged);
  }

  final ProviderContainer parent;
  final SearchPromptHost prompts;
  final VoidCallback onClosed;

  /// Gives the keyboard to the results, for a search whose results are what a
  /// page shows. Such a search stays as long as the page: Escape empties it, and
  /// then leaves the field.
  final VoidCallback? onToResults;

  final field = TextEditingController();

  /// The focus of the [field]. A field that outlives this passes its own.
  final InputFieldController queryField;
  final bool _ownsQueryField;

  final _steps = <PaletteStep<dynamic>>[];
  List<PaletteStep<dynamic>> get steps => List.unmodifiable(_steps);
  PaletteStep<dynamic> get step => _steps.last;
  bool get isNested => _steps.length > 1;

  /// Whether a person can use the palette. A closed one still shows what it
  /// had until it is out of sight.
  bool get isOpen => _open;
  var _open = true;
  var _disposed = false;

  var _active = 0;
  int get activeChoice => _active;

  /// Shows [request] over the searches before it.
  ///
  /// The result is what it ended with, or null when the person or [cancelled]
  /// ended it.
  Future<T?> push<T>(PaletteRequest<T> request, {Future<void>? cancelled}) {
    if (!_open) return Future.value();
    final next = PaletteStep<T>._(request, this);
    if (_steps.isNotEmpty) _keepValue();
    _steps.add(next);
    _show(next.value);
    if (cancelled != null) unawaited(cancelled.then((_) => end(next)));
    return next._completer.future;
  }

  /// Ends [step] with [value], and every step above it without one.
  void end(PaletteStep<dynamic> step, [Object? value]) {
    final at = _steps.indexOf(step);
    if (at < 0 || !_open) return;
    final ended = _steps.sublist(at);
    for (final other in ended.reversed) {
      other._complete(identical(other, step) ? value : null);
    }
    if (at == 0) {
      _open = false;
      notifyListeners();
      onClosed();
      return;
    }
    final covered = !identical(step, ended.last) || step._menu != null;
    if (!covered) _keepValue();
    _steps.removeRange(at, _steps.length);
    _show(this.step.value);
    // Their widgets leave with the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final other in ended.reversed) {
        other._release();
      }
    });
  }

  void close() {
    if (_steps.isNotEmpty) end(_steps.first);
  }

  /// What Escape in the query does: it drops an unfinished filter, or else
  /// leaves the menu, or else the step.
  void back() {
    if (step._menu != null) return closeMenu();
    if (draft != null) return _edit(step.query.withoutDraft());
    if (onToResults != null && !isNested) {
      final clear = this.clear;
      return clear == null ? onClosed() : clear();
    }
    end(step);
  }

  /// Whether [back] stays in the palette.
  bool get canGoBack => isNested || step._menu != null || draft != null;

  // The query.

  void focusQuery() => queryField.requestInputFocus();

  /// Makes the query one stop for Tab, which goes straight to typing. Other
  /// fields stop at their frame first.
  void _queryFocusChanged() {
    final frame = queryField.surroundingFocusNode;
    if (frame.hasPrimaryFocus) focusQuery();
    frame.skipTraversal = frame.hasFocus;
  }

  /// Changes the query from a control and returns the keyboard to it.
  void _edit(FilteredQuery query) {
    _change(query);
    focusQuery();
  }

  void _keepValue() {
    if (step._menu == null) step.value = field.value;
  }

  void _show(TextEditingValue value) {
    _active = 0;
    _fill(value);
    if (step._menu == null) _ask();
    notifyListeners();
  }

  /// Puts [value] in the field without reading it as typed.
  void _fill(TextEditingValue value) {
    field.removeListener(_fieldChanged);
    field.value = value;
    field.addListener(_fieldChanged);
    _cursor = _cursorPlace;
  }

  void _fieldChanged() {
    if (_steps.isEmpty || !_open) return;
    if (step._menu != null) {
      _active = 0;
      notifyListeners();
      return;
    }
    final typed = field.text != step.value.text;
    step.value = field.value;
    final cursor = _cursor;
    _cursor = _cursorPlace;
    if (typed) {
      _change(step.query.typed(field.text, step.controller.selectors));
    } else if (cursor != _cursor) {
      notifyListeners();
    }
  }

  /// Where the cursor stands, as far as the keys depend on it.
  late var _cursor = _cursorPlace;
  ({bool atStart, bool atEnd}) get _cursorPlace {
    final selection = field.selection;
    return (
      atStart: selection.isCollapsed && selection.extentOffset <= 0,
      atEnd:
          !selection.isValid ||
          selection.isCollapsed && selection.extentOffset == field.text.length,
    );
  }

  void _change(FilteredQuery next) {
    step.query = next;
    _active = 0;
    _ask();
    if (_settled case (:final value, :final rest)?) {
      step.query = next = next.complete(value, rest: rest);
      _ask();
    }
    if (field.text != next.field) _fill(_ending(next.field));
    step.value = field.value;
    if (next.text != step.controller.query) {
      step.controller
        ..preview(null)
        ..updateQuery(next.text);
      _controllerChanged(step);
    }
    notifyListeners();
  }

  /// The value that the text of the [draft] already names in full.
  ({SearchFilterValue value, String rest})? get _settled => switch (draft) {
    final draft? when !_awaitsValues => draft.settle(_valuesOf(draft)),
    _ => null,
  };

  /// Asks for the values of the [draft].
  void _ask() {
    final step_ = step;
    final request = step_.query.completionRequest;
    if (request == step_._asked) return;
    step_._asked = request;
    step_._answers ??= step_._suggestions.results.listen((_) {
      if (!identical(step_, _steps.lastOrNull)) return;
      if (step_._menu == null && _settled != null) {
        _change(step_.query);
      } else {
        notifyListeners();
      }
    });
    step_._suggestions.update(request);
  }

  bool get _awaitsValues => switch (step._asked) {
    final request? => step._suggestions.isWaitingFor(request),
    null => false,
  };

  void _controllerChanged(PaletteStep<dynamic> changed) {
    if (_disposed) return;
    final query = changed.controller.query;
    if (query != changed._query) {
      changed._query = query;
      // A command can write another query.
      if (query != changed.query.text) {
        changed._read();
        if (identical(changed, step) && changed._menu == null) {
          _show(changed.value);
        }
      }
      changed.request.onQueryChanged?.call(query);
    }
    if (identical(changed, step)) notifyListeners();
  }

  // The filters.

  /// The filter that still needs its value.
  SearchFilterDraft? get draft => step._menu == null ? step.query.draft : null;

  /// The finished filters of the query, without one that gets another value.
  List<SearchFilter> get applied =>
      step._menu == null ? step.query.kept : const [];

  /// Every filter that can narrow the results. Used ones stay in the list, so
  /// the others keep their places.
  List<KeyValueSelectorDefinition> get filters => step._menu != null
      ? const []
      : [...step.controller.selectors.whereType<KeyValueSelectorDefinition>()];

  /// The filter whose name is being typed, with the letters still missing.
  ({KeyValueSelectorDefinition definition, String missing})? get completion =>
      step._menu == null && _cursor.atEnd
      ? step.query.completion(step.controller.selectors)
      : null;

  void startFilter(KeyValueSelectorDefinition filter) =>
      _edit(step.query.toggle(filter));

  /// Starts the filter whose name is being typed.
  void completeName() {
    if (completion case (:final definition, missing: _)?) {
      _edit(step.query.startNamed(definition));
    }
  }

  void removeFilter(SearchFilter filter) => _edit(step.query.without(filter));

  /// What Backspace takes out before the text, null when it has text to erase.
  VoidCallback? get removeBefore {
    if (step._menu != null || !_cursor.atStart) return null;
    if (draft != null) {
      return field.text.isEmpty ? () => _edit(step.query.withoutDraft()) : null;
    }
    final last = applied.lastOrNull;
    return last == null ? null : () => removeFilter(last);
  }

  /// Whether the filters may be what keeps the results empty.
  bool get filteredAway {
    final controller = step.controller;
    return choices == null &&
        applied.isNotEmpty &&
        controller.shownNodes.isEmpty &&
        controller.snapshot.status == SearchSourceStatus.ready;
  }

  void searchEverywhere() => _edit(step.query.everywhere());

  /// Empties the field with everything that stands before it, null when there
  /// is nothing.
  VoidCallback? get clear =>
      step._menu == null && step.query == const FilteredQuery()
      ? null
      : () {
          step._menu = null;
          _edit(const FilteredQuery());
        };

  void showFilters() {
    final offered = filters;
    _openMenu(
      PaletteMenu(
        title: "Choose a filter",
        hint: "Search filters",
        choices: [
          for (final filter in offered)
            PaletteChoice(
              title: filter.label,
              detail: filter.description,
              icon: filter.shownIcon,
              verb: "Choose",
              onChoose: () {
                closeMenu();
                startFilter(filter);
              },
            ),
        ],
      ),
    );
  }

  /// Shows what can be done with [result] besides opening it.
  void showActions(SearchResult result) {
    final controller = step.controller;
    final name = result.title ?? result.type.label ?? "this result";
    _openMenu(
      PaletteMenu(
        title: "Actions for $name",
        hint: "Search actions",
        choices: [
          if (controller.activationState(result) is SearchActivationEnabled)
            PaletteChoice(
              title: controller.verbFor(result),
              icon: _iconOf(controller.primaryCommandFor(result)),
              verb: "Run",
              onChoose: () {
                closeMenu();
                unawaited(controller.activate(result));
              },
            ),
          for (final resolved in controller.secondaryCommandsFor(result))
            PaletteChoice(
              title: resolved.command.presentation.label,
              icon: _iconOf(resolved),
              detail: switch (resolved.state) {
                SearchCommandDisabled(:final reason) => reason,
                _ => null,
              },
              verb: "Run",
              onChoose: resolved.state is! SearchCommandEnabled
                  ? null
                  : () {
                      closeMenu();
                      controller.executeCommand(
                        resolved.command.id,
                        resultId: result.id,
                      );
                    },
            ),
        ],
      ),
    );
  }

  void _openMenu(PaletteMenu menu) {
    _keepValue();
    step._menu = menu;
    _show(TextEditingValue.empty);
    focusQuery();
  }

  void closeMenu() {
    if (step._menu == null) return;
    step._menu = null;
    _show(step.value);
    focusQuery();
  }

  /// What to type for the menu that is open.
  String? get menuHint => step._menu?.hint;

  // The short lists.

  /// The list in the place of the results, null when the results show.
  PaletteChoices? get choices {
    if (step._menu case final menu?) {
      return PaletteChoices(
        title: menu.title,
        items: [
          ...menu.choices.where((choice) => choice.matches(field.text.trim())),
        ],
        message: "No matches. Press Escape to return to your search.",
      );
    }
    final draft = this.draft;
    return draft == null ? null : _choicesOf(draft);
  }

  /// The values [draft] can have, or null when it can have any.
  List<SearchFilterValue>? _valuesOf(SearchFilterDraft draft) =>
      switch (draft.definition.value) {
        FreeTextSelectorValue() => null,
        EnumSelectorValue(:final possibleValues) => [
          ...possibleValues.map(SearchFilterValue.new),
        ],
        SourceBackedSelectorValue() => step._suggestions.value.values,
      };

  ({SearchFilterDraft draft, Object answer, PaletteChoices choices})? _listed;

  PaletteChoices _choicesOf(SearchFilterDraft draft) {
    final answer = step._suggestions.value;
    if (_listed case final listed?
        when listed.draft == draft && identical(listed.answer, answer)) {
      return listed.choices;
    }
    final SearchFilterDraft(:definition, :partial) = draft;
    final waiting = _awaitsValues;
    final typed = partial.trim();
    final listed = _valuesOf(draft);
    // A filter also works while its values cannot be looked up.
    final values = listed == null || answer.warning != null && listed.isEmpty
        ? [if (typed.isNotEmpty) SearchFilterValue(typed)]
        : _matching(listed, partial.trimLeft());
    final choices = PaletteChoices(
      title: "Filter by ${definition.label.toLowerCase()}",
      items: [
        for (final value in values)
          PaletteChoice(
            title: value.text,
            kind: value.kind ?? definition.label,
            detail: value.detail,
            icon: value.icon ?? definition.shownIcon,
            color: value.color,
            verb: "Apply",
            onChoose: () => _edit(step.query.complete(value)),
          ),
      ],
      message: waiting
          ? "Finding values…"
          : answer.warning ??
                (listed == null
                    ? "Type what to look for."
                    : "Nothing has that name. Try another one."),
      waiting: waiting,
    );
    if (!waiting) _listed = (draft: draft, answer: answer, choices: choices);
    return choices;
  }

  // The keys.

  /// The result the keys apply to, null while a short list shows.
  SearchResult? get target => choices == null && onToResults == null
      ? step.controller.submitTarget
      : null;

  /// Whether the keys go to what the page shows.
  VoidCallback? get toResults =>
      choices == null && completion == null ? onToResults : null;

  void walk(int by) {
    final choices = this.choices;
    if (toResults case final go?) return by > 0 ? go() : null;
    if (choices == null) {
      final controller = step.controller;
      return controller.walk(
        by,
        from: step.request.borrowed == null
            ? controller.submitTarget
            : controller.currentPreview,
      );
    }
    if (choices.items.isEmpty) return;
    _active = (_active + by) % choices.items.length;
    notifyListeners();
  }

  void submit() {
    final choices = this.choices;
    if (choices != null) {
      choices.items.elementAtOrNull(_active)?.onChoose?.call();
      return;
    }
    if (toResults case final go? when !filteredAway) {
      go();
    } else if (target case final result?) {
      unawaited(step.controller.activate(result));
    } else if (completion != null) {
      completeName();
    } else if (filteredAway) {
      searchEverywhere();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final step in _steps.reversed) {
      step
        .._complete(null)
        .._release();
    }
    field.dispose();
    queryField.surroundingFocusNode.removeListener(_queryFocusChanged);
    if (_ownsQueryField) queryField.dispose();
    super.dispose();
  }
}

TextEditingValue _ending(String text) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: text.length),
);

/// The [values] that contain [partial], those that start with it first.
List<SearchFilterValue> _matching(
  List<SearchFilterValue> values,
  String partial,
) {
  final text = partial.toLowerCase();
  final matching = values.where(
    (value) => value.text.toLowerCase().contains(text),
  );
  bool starts(SearchFilterValue value) =>
      value.text.toLowerCase().startsWith(text);
  return [...matching.where(starts), ...matching.whereNot(starts)];
}

IconValue? _iconOf(ResolvedSearchCommand? resolved) =>
    switch (resolved?.command.presentation.icon) {
      final icon? => IconValue.from(icon),
      null => null,
    };

extension ShownFilter on KeyValueSelectorDefinition {
  IconValue get shownIcon =>
      icon ?? const IconValue.iconify(MaterialSymbols.filter_list);
}

/// Finds the palette a widget is in, so that a question asked there becomes its
/// next step.
class PaletteScope extends InheritedWidget {
  const PaletteScope({required this.session, required super.child, super.key});

  final PaletteSession session;

  /// The open palette around [context], without listening to it.
  static PaletteSession? maybeRead(BuildContext context) {
    final session = context
        .getInheritedWidgetOfExactType<PaletteScope>()
        ?.session;
    return (session?.isOpen ?? false) ? session : null;
  }

  @override
  bool updateShouldNotify(PaletteScope oldWidget) =>
      session != oldWidget.session;
}

/// Shows the prompts of a command where the palette is, while it is there.
final class PalettePromptHost implements SearchPromptHost {
  const PalettePromptHost(this._context);

  final BuildContext Function() _context;

  @override
  Future<R?> show<R>(SearchPrompt<R> prompt) {
    final context = _context();
    return context.mounted ? prompt(context) : Future.value();
  }
}
