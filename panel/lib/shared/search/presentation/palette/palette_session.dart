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
          (ref) => _controller ??= _create(ref, session),
        ),
      ],
    )..listen(searchProvider, (_, _) {});
    // A search that cannot start reports its own error here.
    container.read(searchProvider);
    controller.addListener(() => session._controllerChanged(this));
    value = _ending(controller.query);
    _query = controller.query;
  }

  final PaletteRequest<T> request;
  late final ProviderContainer container;
  final _completer = Completer<T?>();
  SearchController<T>? _controller;
  SearchController<T> get controller => _controller!;

  /// The query with its cursor, while something else is in the field.
  late TextEditingValue value;

  /// The query the controller had last.
  late String _query;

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
    ) = request.contributionBuilder(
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
    if (controller.isApplyingOutcome) {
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
  }) {
    field.addListener(_fieldChanged);
    queryField.surroundingFocusNode.addListener(_queryFocusChanged);
  }

  final ProviderContainer parent;
  final SearchPromptHost prompts;
  final VoidCallback onClosed;

  final field = TextEditingController();
  final queryField = InputFieldController(inputDebugLabel: "Palette query");

  final _steps = <PaletteStep<dynamic>>[];
  List<PaletteStep<dynamic>> get steps => List.unmodifiable(_steps);
  PaletteStep<dynamic> get step => _steps.last;
  bool get isNested => _steps.length > 1;

  /// Whether a person can use the palette. A closed one still shows what it
  /// had until it is out of sight.
  bool get isOpen => _open;
  var _open = true;
  var _disposed = false;

  /// The words and filters of the current search.
  SearchQueryReading get reading => _reading;
  var _reading = SearchQueryReading.parse("", definitions: const []);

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
    if (unfinishedFilter case final filter?) {
      return edit(field.value.dropFilter(filter));
    }
    end(step);
  }

  /// Whether [back] stays in the palette.
  bool get canGoBack =>
      isNested || step._menu != null || unfinishedFilter != null;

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
  void edit(TextEditingValue value) {
    field.value = value;
    focusQuery();
  }

  void _keepValue() {
    if (step._menu == null) step.value = field.value;
  }

  void _show(TextEditingValue value) {
    _active = 0;
    field.removeListener(_fieldChanged);
    field.value = value;
    field.addListener(_fieldChanged);
    _read();
    notifyListeners();
  }

  void _fieldChanged() {
    if (_steps.isEmpty || !_open) return;
    if (step._menu != null) {
      _active = 0;
      notifyListeners();
      return;
    }
    final previous = _reading.open;
    final typed = field.text != step.value.text;
    step.value = field.value;
    _read();
    if (typed) {
      _active = 0;
      step.controller
        ..preview(null)
        ..updateQuery(field.text);
      _controllerChanged(step);
    }
    if (typed || previous != _reading.open) notifyListeners();
  }

  void _read() {
    if (step._menu != null) return;
    final step_ = step;
    _reading = field.value.readQuery(step_.controller.selectors);
    final request = _reading.open?.completionRequest;
    if (request == step_._asked) return;
    step_._asked = request;
    step_._answers ??= step_._suggestions.results.listen((_) {
      if (identical(step_, _steps.lastOrNull)) notifyListeners();
    });
    step_._suggestions.update(request);
  }

  void _controllerChanged(PaletteStep<dynamic> changed) {
    if (_disposed) return;
    final query = changed.controller.query;
    if (query != changed._query) {
      changed._query = query;
      // A command can write another query.
      if (query != changed.value.text) {
        changed.value = _ending(query);
        if (identical(changed, step) && changed._menu == null) {
          _show(changed.value);
        }
      }
      changed.request.onQueryChanged?.call(query);
    }
    if (identical(changed, step)) notifyListeners();
  }

  // The filters.

  /// The filter that still needs a value.
  OpenSearchFilter? get unfinishedFilter {
    final open = _reading.open;
    if (open == null || step._menu != null) return null;
    return switch (open.definition.value) {
      FreeTextSelectorValue() => open.partial.isEmpty ? open : null,
      _ => _valuesOf(open) == null ? null : open,
    };
  }

  /// The filters that are not in the query yet.
  List<KeyValueSelectorDefinition> get filters {
    if (step._menu != null) return const [];
    final open = _reading.open?.definition.id;
    final unfinished = unfinishedFilter?.definition.id;
    return [
      for (final filter
          in step.controller.selectors.whereType<KeyValueSelectorDefinition>())
        if (!_reading.used.contains(filter.id) &&
            (filter.id != open || filter.id == unfinished))
          filter,
    ];
  }

  void startFilter(KeyValueSelectorDefinition filter) =>
      edit(field.value.startFilter(filter, open: unfinishedFilter));

  void showFilters() {
    final offered = filters;
    _openMenu(
      PaletteMenu(
        title: "Choose a filter",
        hint: "Search filters",
        choices: [
          for (final filter in offered)
            PaletteChoice(
              title: filter.key,
              detail: filter.description,
              icon: MaterialSymbols.filter_list,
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
              icon: controller
                  .primaryCommandFor(result)
                  ?.command
                  .presentation
                  .icon,
              verb: "Run",
              onChoose: () {
                closeMenu();
                unawaited(controller.activate(result));
              },
            ),
          for (final resolved in controller.secondaryCommandsFor(result))
            PaletteChoice(
              title: resolved.command.presentation.label,
              icon: resolved.command.presentation.icon,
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

  String get hint => step._menu?.hint ?? step.request.hint;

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
    final open = _reading.open;
    return open == null ? null : _valuesOf(open);
  }

  /// The values [open] can take, or null when its value is complete or can be
  /// any text.
  PaletteChoices? _valuesOf(OpenSearchFilter open) {
    final OpenSearchFilter(:definition, :partial, :closed, :completionRequest) =
        open;
    final title = definition.description ?? definition.key;
    final List<String> values;
    String? warning;
    switch (definition.value) {
      case FreeTextSelectorValue():
        return null;
      case EnumSelectorValue(:final possibleValues):
        values = _matching(possibleValues, partial);
      case SourceBackedSelectorValue():
        if (step._suggestions.isWaitingFor(completionRequest!)) {
          return PaletteChoices(
            title: title,
            items: const [],
            message: "Finding values…",
            waiting: true,
          );
        }
        final answer = step._suggestions.value;
        values = _matching(answer.values, partial);
        warning = answer.warning;
    }
    final exact = values.any(
      (value) => value.toLowerCase() == partial.toLowerCase(),
    );
    if (exact && (closed || values.length == 1)) return null;
    return PaletteChoices(
      title: title,
      items: [
        for (final value in values)
          PaletteChoice(
            title: value,
            verb: "Apply",
            onChoose: () => edit(field.value.completeFilter(open, value)),
          ),
      ],
      message:
          warning ??
          "No matching values. Try another name, or press Escape to go back.",
    );
  }

  // The keys.

  /// The result the keys apply to, null while a short list shows.
  SearchResult? get target =>
      choices == null ? step.controller.submitTarget : null;

  void walk(int by) {
    final choices = this.choices;
    if (choices == null) return step.controller.walk(by);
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
    if (target case final result?) unawaited(step.controller.activate(result));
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
    queryField.dispose();
    super.dispose();
  }
}

TextEditingValue _ending(String text) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: text.length),
);

/// The [values] that contain [partial], those that start with it first.
List<String> _matching(List<String> values, String partial) {
  final text = partial.toLowerCase();
  final matching = values.where((value) => value.toLowerCase().contains(text));
  bool starts(String value) => value.toLowerCase().startsWith(text);
  return [...matching.where(starts), ...matching.whereNot(starts)];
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
