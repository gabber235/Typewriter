part of "portable_presentation_renderer.dart";

/// Owns an inline search binding and controller for the current lexical inputs.
/// A pending activation retains its invocation across host notifications, then
/// subsequent sessions use refreshed bindings. An open search keeps its place
/// while a host notification changes nothing it reads. A supplied HTTP client is borrowed.
/// Hiding the search surface keeps this mounted controller and query alive.
///
/// Closed, it is one field with the chosen value. Opening it grows the same
/// surface into a query and its choices, and closing reverses that from
/// wherever it is. A search that closes keeps what it showed until it is gone.
final class PortableSearchInput extends HookWidget {
  const PortableSearchInput({
    required this.control,
    required this.scope,
    this.client,
    super.key,
  });

  final skir.SearchControl control;
  final PortablePresentationScope scope;
  final Client? client;

  @override
  Widget build(BuildContext context) {
    final summaryFocus = useFocusNode(debugLabel: "Portable search summary");
    useListenable(summaryFocus);
    final tapRegionGroup = useMemoized(Object.new);
    final shell = useMemoized(GlobalKey.new);
    final queryField = useInputFieldController(
      inputDebugLabel: "Portable search query",
      surroundingDebugLabel: "Surrounding portable search query",
    );
    useEffect(() {
      // Escape closes the picker, so the query has no outer stop to focus.
      queryField.surroundingFocusNode.canRequestFocus = false;
      return null;
    }, [queryField]);
    final progress = useAnimationController();
    // Only what is mounted depends on the status. The parts follow the value.
    final status = useState(progress.status);
    useEffect(() {
      void follow(AnimationStatus next) => status.value = next;
      progress.addStatusListener(follow);
      return () => progress.removeStatusListener(follow);
    }, [progress]);
    final editing = useState(false);
    final openings = useState(0);
    final choosing = useState(false);
    // A pending selection owns its invocation until completion. Its own host
    // notification must not dispose the controller awaiting that write.
    final sessionScope = useRef(scope);
    final leaving = !editing.value && !progress.isDismissed;
    if (!choosing.value && !leaving) sessionScope.value = scope;
    final searchScope = sessionScope.value;
    final searchFocus = useFocusNode(
      debugLabel: "Portable inline search",
      canRequestFocus: false,
    );
    final query = useRef<String?>(null);
    final http = useMemoized(() => client ?? Client(), [client]);
    useEffect(() => client == null ? http.close : null, [http]);
    void closeSearch({bool restoreFocus = true}) {
      if (!context.mounted || !editing.value) return;
      editing.value = false;
      progress.travelTo(context, open: false);
      if (restoreFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && !editing.value) {
            summaryFocus.requestFocus();
          }
        });
      }
    }

    final host = scope.host;
    final catalog = scope.catalog ?? host?.document.catalog;
    if (host == null || catalog == null) {
      throw StateError("Portable search requires a checked presentation host");
    }
    final history = useMemoized<SearchHistoryStorage>(
      () => scope.searchHistoryNamespace == null
          ? _EphemeralSearchHistoryStorage()
          : PortableLocalSearchHistoryStorage(catalog: catalog),
      [catalog, scope.searchHistoryNamespace],
    );
    final invocation = searchScope.invocation;
    final observed = useRef(PortableSearchObservation(invocation));
    if (!observed.value.follow(invocation)) {
      observed.value = PortableSearchObservation(invocation);
    }
    final observation = observed.value;
    final picker = useMemoized(
      () {
        final environment = PortableSearchEnvironment(
          catalog: catalog,
          budget: searchScope.budget,
          observation: observation,
          http: http,
          historyStorage: history,
          historyNamespace: scope.searchHistoryNamespace ?? "ephemeral",
          watchRealm: searchScope.watchSearch,
          candidateHost: host is PortableCandidateHost
              ? host as PortableCandidateHost
              : null,
          collectionHost: host is PortableProjectedRowsHost
              ? host as PortableProjectedRowsHost
              : null,
          reportedHost: host is PortableReportedRowsHost
              ? host as PortableReportedRowsHost
              : null,
          material: searchScope.material,
          subject: searchScope.materialSubject,
        );
        return const PortableSearchCompiler().bindControl(
          control: control,
          environment: environment,
          host: host,
        );
      },
      [
        http,
        history,
        control,
        observation,
        host,
        searchScope.material,
        catalog,
        scope.searchHistoryNamespace,
        searchScope.budget,
        searchScope.watchSearch,
      ],
    );
    useEffect(() => picker.dispose, [picker]);
    final controller = useMemoized(() {
      final expression = control.initialQuery;
      final initialQuery = expression == null
          ? ""
          : switch (scope.evaluate(expression)) {
                  PortableExpressionAvailable(:final value) =>
                    value.authoredString,
                  _ => null,
                } ??
                "";
      return SearchController<void>(
        session: picker.session(initialQuery: query.value ?? initialQuery),
        baseSelectors: const [],
        onCloseRequested: closeSearch,
        onCompleted: (_) => closeSearch(),
      );
    }, [picker]);
    useEffect(() {
      void rememberQuery() {
        query.value = controller.query;
        choosing.value = controller.activationRunning;
      }

      controller.addListener(rememberQuery);
      return controller.dispose;
    }, [controller]);
    void openSearch() {
      if (!editing.value && scope.enabled && !scope.readOnly) {
        final initial = control.initialQuery;
        controller
          ..updateQuery(
            initial == null
                ? ""
                : switch (scope.evaluate(initial)) {
                    PortableExpressionAvailable(:final value) =>
                      value.authoredString ?? "",
                    _ => "",
                  },
          )
          ..preview(null)
          ..refresh();
        editing.value = true;
        openings.value++;
        progress.travelTo(context, open: true);
        // A search that was still closing is mounted already, so it does not
        // take the focus by itself.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && editing.value) queryField.requestInputFocus();
        });
      }
    }

    final style = _controlStyle(context, scope, control.appearance);
    final inputContent = control.content;
    final placeholder =
        _entryPlaceholder(inputContent, scope) ??
        (control.placeholder == null
            ? "Search"
            : switch (scope.evaluate(control.placeholder!)) {
                    PortableExpressionAvailable(:final value) =>
                      value.authoredString,
                    _ => null,
                  } ??
                  "Search");
    final maximum = switch (scope.evaluate(control.maximumExtent)) {
      PortableExpressionAvailable(
        value: skir.DataValue_integerWrapper(:final value),
      ) =>
        double.tryParse(value),
      PortableExpressionAvailable(
        value: skir.DataValue_floatWrapper(:final value),
      ) =>
        value,
      PortableExpressionAvailable(
        value: skir.DataValue_decimalWrapper(:final value),
      ) =>
        double.tryParse(value),
      _ => null,
    };
    final editable = scope.enabled && !scope.readOnly;
    useEffect(() {
      if (!editable && editing.value) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => closeSearch(restoreFocus: false),
        );
      }
      return null;
    }, [editable]);
    final leading = _entryLeading(
      context,
      control.control,
      inputContent,
      scope,
      style,
      null,
    );
    final suffix = _entrySuffix(inputContent, scope);
    final outsideLeading = _interactiveAdornment(
      switch (inputContent?.leading) {
        skir.InputAdornment_contentWrapper(:final value) => value,
        _ => scope.associationFor(control.control).prefix?.node,
      },
    );
    final outsideSuffix = _interactiveAdornment(inputContent?.suffix);
    final open = editing.value && editable;
    final minimumHeight = _touchTargets || style.dense == false ? 48.0 : 40.0;
    final summary = Semantics(
      button: true,
      enabled: editable,
      label: "Activate search input",
      child: InkWell(
        key: const ValueKey("authored_search_summary"),
        focusNode: summaryFocus,
        canRequestFocus: editable,
        onTap: editable ? openSearch : null,
        // The surface itself answers a tap by opening, and the outline shows
        // the focus.
        splashFactory: NoSplash.splashFactory,
        highlightColor: context.colors.surface.withValues(alpha: 0),
        focusColor: context.colors.surface.withValues(alpha: 0),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minimumHeight),
          child: Padding(
            padding:
                style.padding ??
                EdgeInsets.symmetric(
                  horizontal: context.spacing.space3,
                  vertical: context.spacing.space1,
                ),
            child: Row(
              spacing: context.spacing.space2,
              children: [
                if (!outsideLeading) ?leading,
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: style.valueStyle,
                    textAlign: style.alignment,
                    maxLines: _enlargedText(context) ? null : 1,
                    overflow: TextOverflow.ellipsis,
                    child: IgnorePointer(child: _summary(context, placeholder)),
                  ),
                ),
                if (!outsideSuffix) ?suffix,
                SizedBox(width: _PickerShell.chevronRoom - 8),
              ],
            ),
          ),
        ),
      ),
    );
    final closedFill = _PickerFills.resolve(
      context,
      field: style.decoration.fillColor,
    ).closed;
    Widget surface(_OpenPicker? picker) => _PickerShell(
      key: shell,
      progress: progress,
      open: open,
      above: control.popupSide == skir.PopupSide.above,
      focused: summaryFocus.hasFocus,
      closedFill: closedFill,
      style: style,
      summary: open && status.value.isCompleted ? null : summary,
      picker: picker,
      leading: outsideLeading ? leading : null,
      trailing: outsideSuffix ? suffix : null,
      indicator: scope.readOnly
          ? Icon(
              Icons.lock_outline_rounded,
              size: 18,
              color: style.iconColor ?? context.colors.contentSecondary,
              semanticLabel: "Read only",
            )
          : null,
      onClose: closeSearch,
    );
    final content = _controlFrame(
      control.control,
      control.appearance == null
          ? scope
          : scope.withAppearance(control.appearance!),
      TapRegion(
        groupId: tapRegionGroup,
        onTapOutside: (_) => closeSearch(restoreFocus: false),
        child: Focus(
          focusNode: searchFocus,
          canRequestFocus: false,
          onFocusChange: (focused) {
            if (!focused && editing.value) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (context.mounted && !searchFocus.hasFocus) {
                  closeSearch(restoreFocus: false);
                }
              });
            }
          },
          child: ManagedActionSet(
            shortcuts: [
              if (editable && !editing.value && summaryFocus.hasPrimaryFocus)
                ActionShortcut(
                  command: ItemCommands.activate,
                  label: "Search",
                  description: "Edit the selected value",
                  priority: 100,
                  onInvoke: (_) => openSearch(),
                ),
            ],
            child: TextFieldTapRegion(
              child: open || !status.value.isDismissed
                  ? SearchRoot.borrowed(
                      controller: controller,
                      child: _PortableSearchSurface(
                        placeholder: placeholder,
                        picker: picker,
                        scope: scope,
                        control: control,
                        style: style,
                        maximumExtent: (maximum ?? 320).clamp(80, 800),
                        queryField: queryField,
                        opening: openings.value,
                        progress: progress,
                        leading: outsideLeading ? null : leading,
                        suffix: outsideSuffix ? null : suffix,
                        surface: surface,
                      ),
                    )
                  : surface(null),
            ),
          ),
        ),
      ),
      labelTrailing: _PickerState(
        label: switch (scope.read(control.control.binding)?.authoredItems) {
          _ when scope.readOnly => "Read only",
          final items?
              when open &&
                  control.selectionMode == skir.SearchSelectionMode.multiple =>
            "${items.length} selected",
          _ => null,
        },
      ),
    );
    if (PortableDiagnosticScope.maybeOf(context) != null) return content;
    final document = host.document;
    return _PortableDiagnosticBoundary(
      key: ValueKey(document.catalog.snapshot.generation),
      operations: scope.operations,
      observations: document.diagnosticObservations,
      diagnostics: document.diagnostics,
      diagnosticFallback: document.diagnosticFallback,
      child: PortablePresentationChrome(role: scope.role, child: content),
    );
  }

  Widget _summary(BuildContext context, String placeholder) {
    final quiet = context.colors.contentSecondary;
    final current = scope.read(control.control.binding);
    if (current == null ||
        current.authoredPayload == skir.DataValue.unfilled ||
        current.authoredPayload == skir.DataValue.null_) {
      return Text("No value").withColor(quiet);
    }
    final text = current.authoredString;
    if (text != null && text.trim().isEmpty) {
      return Text(placeholder).withColor(quiet);
    }
    final summary = control.summary;
    if (summary != null) {
      return PortablePresentationNodeRenderer(
        node: summary,
        scope: scope
            .declare(control.summaryBinding, current)
            .withReadOnly(true),
      );
    }
    final items = current.authoredItems;
    if (items != null) return Text("${items.length} selected");
    return Text(text ?? "Selected value");
  }
}

final class _EphemeralSearchHistoryStorage implements SearchHistoryStorage {
  final Map<String, List<SearchResult>> _results = {};

  @override
  Future<List<SearchResult>> loadValidResults({
    required String key,
    required int capacity,
  }) async => _results[key]?.take(capacity).toList(growable: false) ?? const [];

  @override
  Future<void> replaceResults({
    required String key,
    required List<SearchResult> results,
  }) async {
    _results[key] = List.unmodifiable(results);
  }
}

extension on Text {
  Widget withColor(Color color) => Builder(
    builder: (context) => DefaultTextStyle.merge(
      style: DefaultTextStyle.of(context).style.copyWith(color: color),
      child: this,
    ),
  );
}

/// What a picker says about itself at the end of its label.
class _PickerState extends StatelessWidget {
  const _PickerState({required this.label});

  final String? label;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _pickerChange,
    layoutBuilder: (current, previous) => Stack(
      alignment: AlignmentDirectional.centerEnd,
      children: [...previous, ?current],
    ),
    child: switch (label) {
      null => null,
      final label => Text(
        label,
        // Counting on changes the text in place.
        key: const ValueKey("state"),
        style: context.theme.textTheme.labelSmall?.copyWith(
          color: context.colors.contentSecondary,
          height: 20 / 12,
        ),
      ),
    },
  );
}

final class _PortableSearchSurface extends HookConsumerWidget {
  const _PortableSearchSurface({
    required this.placeholder,
    required this.picker,
    required this.scope,
    required this.control,
    required this.style,
    required this.maximumExtent,
    required this.queryField,
    required this.opening,
    required this.progress,
    required this.leading,
    required this.suffix,
    required this.surface,
  });

  final skir.SearchControl control;
  final double maximumExtent;
  final _PortableControlStyle style;
  final String placeholder;
  final PortableSearchBinding picker;
  final PortablePresentationScope scope;
  final InputFieldController queryField;

  /// Counts how often the search opened. Each time starts a query of its own.
  final int opening;
  final Animation<double> progress;

  /// Authored display content inside the query.
  final Widget? leading;
  final Widget? suffix;

  /// Builds the surface shared with the closed field.
  final Widget Function(_OpenPicker picker) surface;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(searchProvider)!;
    final session = _useSession(context, controller);
    final popup = control.popup;
    final shape = _popupShape(context, scope, popup);
    final popupFill = popup?.fill == null
        ? null
        : PresentationValueEnvironment.of(context).resolve(popup!.fill!, scope);
    final fills = _PickerFills.resolve(
      context,
      field: style.decoration.fillColor,
      // Choices with a shape of their own lie on the field as a surface.
      popup: shape == null ? popupFill : null,
    );
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    // Results that load again hold the height of those they replace, so the
    // field does not bounce with every key.
    final results = useMemoized(GlobalKey.new);
    final heldHeight = useRef(0.0);
    final loading = controller.snapshot.status == SearchSourceStatus.loading;
    final wasLoading = useRef(loading);
    if (loading && !wasLoading.value) {
      final box = results.currentContext?.findRenderObject();
      if (box is RenderBox && box.hasSize) heldHeight.value = box.size.height;
    }
    wasLoading.value = loading;

    Widget waiting(Widget child) => SearchInlineMessage(
      minHeight: min(heldHeight.value, maximumExtent),
      delay: 120.ms,
      child: child,
    );
    final placeholderStyle =
        _hasControlAppearance(
          scope,
          control.appearance,
          (appearance) => appearance.placeholderStyle,
        )
        ? style.decoration.hintStyle
        : style.valueStyle.copyWith(color: context.colors.contentSecondary);

    final query = Row(
      children: [
        if (leading != null ||
            control.content?.leading != skir.InputAdornment.none)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 7, end: 5),
            child:
                leading ??
                Icon(
                  Icons.search_rounded,
                  size: style.iconSize,
                  color: style.iconColor ?? context.colors.contentBrand,
                ),
          ),
        Expanded(
          child: PaletteQuery(
            session: session,
            look: style.look.copyWith(
              hint: placeholder,
              shape: style.look.shape.copyWith(
                hint: placeholderStyle,
                padding:
                    style.padding ??
                    // The focus ring around the input takes 2 on each side.
                    EdgeInsets.symmetric(
                      horizontal: context.spacing.space2,
                      vertical: _touchTargets ? 10 : 5,
                    ),
              ),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: session,
          builder: (context, _) =>
              _PickerQueryEnd(clear: session.clear, suffix: suffix),
        ),
      ],
    );

    // Each row brings half of the gap between rows along.
    final near = _pickerInset - context.spacing.space1 / 2;
    final choices = Padding(
      padding: popup?.padding == null
          ? EdgeInsets.symmetric(horizontal: _pickerInset, vertical: near)
          : _presentationInsets(popup!.padding),
      child: KeyedSubtree(
        key: results,
        child: PaletteListKeys(
          session: session,
          child: ListenableBuilder(
            listenable: session,
            builder: (context, _) =>
                _list(context, controller, session, waiting),
          ),
        ),
      ),
    );

    return ValueListenableBuilder(
      valueListenable: picker.feedback,
      builder: (context, feedback, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Leaves together with the choices it is about.
          AnimatedBuilder(
            animation: progress,
            builder: (context, message) => ClipRect(
              child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: progress.value,
                child: message,
              ),
            ),
            child: AnimatedSize(
              duration: reducedMotion ? Duration.zero : _pickerChange,
              curve: Curves.easeInOutCubic,
              alignment: Alignment.topCenter,
              child: feedback == null
                  ? const SizedBox(width: double.infinity)
                  : Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: EdgeInsets.all(context.spacing.space2),
                        child: Text(
                          feedback,
                          style: context.theme.textTheme.bodySmall?.copyWith(
                            color: context.colors.contentDanger,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          Flexible(
            child: SearchSurfaceAppearance(
              style: SearchSurfaceStyle(
                fill: popupFill ?? fills.open,
                results: SearchResultLayout.inline,
              ),
              child: PaletteKeys(
                session: session,
                child: surface(
                  _OpenPicker(
                    fills: fills,
                    query: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: _touchTargets ? 44 : 34,
                      ),
                      child: Align(heightFactor: 1, child: query),
                    ),
                    results: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Flexible(
                          child: Align(
                            alignment: AlignmentDirectional.topStart,
                            heightFactor: 1,
                            child: ConstrainedBox(
                              constraints:
                                  (_popupConstraints(scope, popup) ??
                                          const BoxConstraints())
                                      .enforce(
                                        BoxConstraints(
                                          maxHeight: maximumExtent,
                                        ),
                                      ),
                              child: shape == null
                                  ? choices
                                  : Material(
                                      color: popupFill ?? fills.open,
                                      shape: shape,
                                      clipBehavior: Clip.antiAlias,
                                      child: choices,
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The query of this [opening] over [controller].
  ///
  /// Another controller for the same opening goes on with what was typed.
  PaletteSession _useSession(
    BuildContext context,
    SearchController<dynamic> controller,
  ) {
    final last = useRef<(int, PaletteSession)?>(null);
    final session = useMemoized(() {
      final session = PaletteSession(
        parent: ProviderScope.containerOf(context, listen: false),
        prompts: PalettePromptHost(() => context),
        queryField: queryField,
        onClosed: controller.close,
      );
      unawaited(session.push(PaletteRequest.borrowed(controller)));
      final before = switch (last.value) {
        (final count, final session) when count == opening =>
          session.field.value,
        _ => null,
      };
      final text = session.field.text;
      session.field.selection = before?.text == text
          ? before!.selection
          : TextSelection(baseOffset: 0, extentOffset: text.length);
      last.value = (opening, session);
      return session;
    }, [controller, opening]);
    useEffect(() => session.dispose, [session]);
    return session;
  }

  /// The filters with the results, or with the short list that stands in for
  /// them.
  Widget _list(
    BuildContext context,
    SearchController<dynamic> controller,
    PaletteSession session,
    Widget Function(Widget child) waiting,
  ) {
    final choices = session.choices;
    final results = SearchTreeResults(
      shrinkWrap: true,
      onFocusLost: session.focusQuery,
      empty: _empty(controller, session),
      loading: waiting(
        control.loading == null
            ? Text(
                _operationText(
                  scope,
                  control.loadingText,
                  searchLoadingSemanticLabel,
                ),
              )
            : PortablePresentationNodeRenderer(
                node: control.loading!,
                scope: scope,
              ),
      ),
      rowRenderers: _rows(context, controller),
    );
    if (session.filters.isEmpty && session.choices == null) return results;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaletteFilterBar(session: session),
        Flexible(
          child: choices == null
              ? results
              : PaletteShortList(session: session, choices: choices),
        ),
      ],
    );
  }

  /// What stands in the place of no results, null for the usual words.
  Widget? _empty(SearchController<dynamic> controller, PaletteSession session) {
    if (controller.validationIssues.firstOrNull case final issue?) {
      return SearchInlineMessage(child: Text(issue.message));
    }
    if (session.filteredAway) {
      return PaletteNothingInFilters(onEverywhere: session.searchEverywhere);
    }
    if (control.empty case final empty?) {
      return PortablePresentationNodeRenderer(node: empty, scope: scope);
    }
    return control.emptyText == null
        ? null
        : SearchInlineMessage(
            child: Text(_operationText(scope, control.emptyText, "No results")),
          );
  }

  Map<String, SearchResultRowBuilder> _rows(
    BuildContext context,
    SearchController<dynamic> controller,
  ) => {
    portableSearchResultType.rowRendererId: (rowContext) {
      // A dropdown registers no result shortcuts, so its rows must
      // not hint at one.
      final row = rowContext.copyWith(shortcutActivator: null);
      final payload = row.result.payload;
      if (payload is! PortableSearchPayload) {
        return MissingSearchResultRendererRow(result: row.result);
      }
      final current = scope.read(control.control.binding);
      final selectedValue = payload.selectedValue;
      final selected =
          control.selectionMode == skir.SearchSelectionMode.multiple
          ? current?.authoredItems?.any(
                  (item) => item.value == selectedValue,
                ) ??
                false
          : current == selectedValue;
      final appearance = _resourceAppearance(selectedValue, scope);
      final result = switch (payload) {
        PortableMappedSearchPayload(:final mapping) => PortableResultContent(
          node: appearance == null && !_enlargedText(context)
              ? mapping.presentation.onOneLine
              : mapping.presentation,
          // A resource result shows its name, accent and icon
          // like every other resource result.
          appearance: appearance,
          scope: picker.resultScope(row.result, scope),
          row: row.copyWith(
            selected: selected,
            onTap: controller.isBusy
                ? null
                : () => controller.activate(row.result),
          ),
          density: SearchResultDensity.compact,
        ),
        PortableCustomSearchPayload() => SearchResultRow(
          row: row.copyWith(
            selected: selected,
            onTap: controller.isBusy
                ? null
                : () => controller.activate(row.result),
          ),
          density: SearchResultDensity.compact,
          leading: const Icon(Icons.add_rounded),
          body: Text(
            switch (row.result.title) {
              null => "Use custom value",
              final value => "Use “$value”",
            },
            maxLines: _enlargedText(context) ? null : 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        PortableReportedSearchPayload(row: final reported) => ReportedValueRow(
          reported: reported,
          row: row.copyWith(
            selected: selected,
            onTap: controller.isBusy || (reported.refusal != null && !selected)
                ? null
                : () => controller.activate(row.result),
          ),
        ),
      };
      return _PortableSearchResult(
        highlighted: row.focused,
        child: Tooltip(message: row.result.title ?? "", child: result),
      );
    },
  };
}

extension on skir.PresentationNode {
  /// Cuts plain text off after one line, unless it declares its own limit.
  skir.PresentationNode get onOneLine {
    final element = this.element;
    if (element is! skir.PresentationElement_textWrapper ||
        element.value.paragraph.maxLines != null) {
      return this;
    }
    final text = element.value.toMutable();
    text.paragraph = text.paragraph.toFrozen().toMutable()
      ..maxLines = 1
      ..overflow = skir.PresentationTextOverflow.ellipsis;
    return (toMutable()
          ..element = skir.PresentationElement.wrapText(text.toFrozen()))
        .toFrozen();
  }
}

/// The appearance of the resource [value] links to, or null when it links to
/// no resource the host can project.
skir.ResourceAppearance? _resourceAppearance(
  skir.DataValue value,
  PortablePresentationScope scope,
) {
  final resource = value.authoredLink?.target.resource;
  final host = switch (scope.host) {
    final PortableCollectionProjectionHost projection => projection,
    _ => null,
  };
  if (resource == null || host == null) return null;
  return host.projectResource(resource, context: scope.invocation)?.appearance;
}

/// Keeps keyboard navigation visible while the query retains focus.
final class _PortableSearchResult extends HookWidget {
  const _PortableSearchResult({required this.highlighted, required this.child});
  final bool highlighted;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    useEffect(() {
      if (highlighted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            unawaited(
              Scrollable.ensureVisible(
                context,
                alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
              ),
            );
          }
        });
      }
      return null;
    }, [highlighted]);
    // A finger needs more room than a pointer.
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: _touchTargets ? 48 : 0),
      child: child,
    );
  }
}
