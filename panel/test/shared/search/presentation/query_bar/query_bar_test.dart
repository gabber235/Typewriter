import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _duplicateQuerySelectors = <QuerySelectorDefinition>[
  KeyValueSelectorDefinition(id: "status_1", key: "status"),
  KeyValueSelectorDefinition(id: "status_2", key: "status"),
  KeyValueSelectorDefinition(id: "type", key: "type"),
];

const _sourceBackedSelectors = <QuerySelectorDefinition>[
  KeyValueSelectorDefinition(
    id: "page",
    key: "page:",
    value: QuerySelectorValue.sourceBacked(),
  ),
];

void main() {
  group("suggestions", () {
    testWidgets("a click focuses the query field", (tester) async {
      final bar = await tester.showQueryBar();

      await bar.focus();

      expect(bar.isFocused, isTrue);
    });

    testWidgets("a selector key offers the values matching its partial", (
      tester,
    ) async {
      final bar = await tester.showQueryBar();

      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));

      expect(bar.showsHelper, isFalse);
      expect(bar.suggestions, ["active", "archived"]);
    });

    testWidgets("a source backed completion waits until typing pauses", (
      tester,
    ) async {
      final requests = <SearchSelectorCompletionRequest>[];
      final bar = await tester.showQueryBar(
        selectors: _sourceBackedSelectors,
        completeSelector: (request) async {
          requests.add(request);
          return const SearchSelectorCompletionResult(values: ["arrival"]);
        },
      );
      await bar.type("page:a");
      await tester.pump(const Duration(milliseconds: 100));
      await bar.type("page:ar");
      await tester.pump(const Duration(milliseconds: 149));

      expect(requests, isEmpty);

      await tester.pump(const Duration(milliseconds: 2));
      await tester.pump();

      expect(requests.map((request) => request.partial), ["ar"]);
      expect(bar.suggestions, ["arrival"]);
    });

    testWidgets("an answer for an older partial is ignored", (tester) async {
      final completions = <Completer<SearchSelectorCompletionResult>>[];
      final bar = await tester.showQueryBar(
        selectors: _sourceBackedSelectors,
        completeSelector: (_) {
          final completion = Completer<SearchSelectorCompletionResult>();
          completions.add(completion);
          return completion.future;
        },
      );
      await bar.type("page:a");
      await tester.pump(const Duration(milliseconds: 151));
      await bar.type("page:b");
      await tester.pump(const Duration(milliseconds: 151));
      expect(completions, hasLength(2));

      completions.first.complete(
        const SearchSelectorCompletionResult(values: ["arrival"]),
      );
      await tester.pump();
      expect(bar.suggestions, isNot(contains("arrival")));

      completions.last.complete(
        const SearchSelectorCompletionResult(values: ["bravo"]),
      );
      await tester.pumpAndSettle();
      expect(bar.suggestions, ["bravo"]);
    });

    testWidgets("the helper line gives way to suggestions", (tester) async {
      final bar = await tester.showQueryBar();

      await bar.focus();
      await tester.eventually(() => expect(bar.showsHelper, isTrue));
      expect(bar.showsSuggestions, isFalse);
      expect(bar.helperMentions("status:"), 1);

      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));

      expect(bar.showsHelper, isFalse);
    });

    testWidgets("opening suggestions keeps the query bar's height", (
      tester,
    ) async {
      final bar = await tester.showQueryBar(query: "status:active");
      final before = bar.rect.height;

      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));

      expect(bar.rect.height, before);
    });

    testWidgets("suggestions are as wide as the query field", (tester) async {
      final bar = await tester.showQueryBar(width: 420);

      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));

      expect(bar.suggestionsRect.width, closeTo(bar.rect.width, 4.1));
    });

    testWidgets("values stand under one heading named after their selector", (
      tester,
    ) async {
      final bar = await tester.showQueryBar();

      for (final (query, heading) in [("type:", "Type"), ("#", "Tag")]) {
        await bar.type(query);
        await tester.eventually(() => expect(bar.showsSuggestions, isTrue));

        expect(find.text(heading), findsOneWidget);
        expect(find.text("Value"), findsNothing);
        expect(bar.suggestions, ["quest", "book", "chapter"]);
      }
    });

    testWidgets("an operator offers no suggestions", (tester) async {
      final bar = await tester.showQueryBar(query: "AND");

      await bar.focus();
      await tester.pump(const Duration(milliseconds: 400));

      expect(bar.showsSuggestions, isFalse);
    });

    testWidgets("the helper's key grows once with larger text", (tester) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final heights = <double>[];
      for (final scale in [1.0, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpWidget(const SizedBox.shrink());
        final bar = await tester.showQueryBar();
        await bar.focus();
        await tester.eventually(() => expect(bar.showsHelper, isTrue));
        await tester.pump(const Duration(milliseconds: 500));
        heights.add(tester.getRect(find.byType(LogicalKeyBoardDisplay)).height);
      }

      expect(heights.last, closeTo(heights.first * 2, 0.01));
    });

    testWidgets("the helper names selectors that share a label once", (
      tester,
    ) async {
      final bar = await tester.showQueryBar(
        selectors: _duplicateQuerySelectors,
      );

      await bar.focus();
      await tester.eventually(() => expect(bar.showsHelper, isTrue));

      expect(bar.helperMentions("status"), 1);
    });

    testWidgets("Enter applies the first suggestion when none is active", (
      tester,
    ) async {
      var latestQuery = "";
      final bar = await tester.showQueryBar(
        onQueryChanged: (value) => latestQuery = value,
      );

      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));
      await bar.submit();

      expect(latestQuery, "status:active");
      expect(bar.text, "status:active");
    });

    testWidgets("a chosen suggestion replaces only the partial it completes", (
      tester,
    ) async {
      var latestQuery = "";
      final bar = await tester.showQueryBar(
        onQueryChanged: (value) => latestQuery = value,
      );

      await bar.type("hello status:a world", cursor: 14);
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));
      await bar.chooseSuggestion("active");

      expect(latestQuery, "hello status:active world");
      expect(bar.text, "hello status:active world");
    });
  });

  group("keyboard", () {
    testWidgets("Enter submits when no suggestions are shown", (tester) async {
      String? submitted;
      final bar = await tester.showQueryBar(
        selectors: const [],
        onSubmitted: (value) => submitted = value,
      );

      await bar.type("mdi:home");
      await bar.submit();

      expect(submitted, "mdi:home");
    });

    testWidgets("Escape dismisses the bar when no suggestions are shown", (
      tester,
    ) async {
      var dismissals = 0;
      final bar = await tester.showQueryBar(
        selectors: const [],
        onDismiss: () => dismissals++,
      );

      await bar.focus();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      expect(dismissals, 1);
    });

    testWidgets("arrow keys move through suggestions and Enter applies one", (
      tester,
    ) async {
      final bar = await tester.showQueryBar();

      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(bar.text, "status:archived");
    });

    testWidgets("Enter on a suggestion wins over the containing input", (
      tester,
    ) async {
      var containingActivations = 0;
      final bar = await tester.showQueryBar(
        textFieldActions: [
          ActionShortcut(
            command: ItemCommands.activate,
            priority: 1,
            onInvoke: (_) => containingActivations++,
          ),
        ],
      );

      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(bar.text, "status:active");
      expect(containingActivations, 0);
    });

    testWidgets("Control N and P move through suggestions", (tester) async {
      final bar = await tester.showQueryBar();

      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(bar.text, "status:active");
    });

    testWidgets("Escape closes the suggestions", (tester) async {
      final bar = await tester.showQueryBar();
      await bar.type("status:a");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);

      await tester.eventually(() => expect(bar.showsSuggestions, isFalse));
    });

    testWidgets("arrows and Enter leave the text alone in helper mode", (
      tester,
    ) async {
      final bar = await tester.showQueryBar();
      await bar.focus();
      await tester.eventually(() => expect(bar.showsHelper, isTrue));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(bar.showsSuggestions, isFalse);
      expect(bar.text, "");
    });
  });

  testWidgets("changing selectors keeps the text and cursor", (tester) async {
    final selectors = ValueNotifier(mockQuerySelectors);
    addTearDown(selectors.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 500,
          child: ValueListenableBuilder(
            valueListenable: selectors,
            builder: (context, current, _) =>
                QueryBar(query: "", selectors: current, onQueryChanged: (_) {}),
          ),
        ),
      ),
    );
    final bar = panel.queryBar;
    await bar.type("main");
    expect(bar.selection, const TextSelection.collapsed(offset: 4));

    selectors.value = [
      ...mockQuerySelectors,
      const KeyValueSelectorDefinition(id: "book", key: "book:"),
    ];
    await tester.pump();

    expect(bar.text, "main");
    expect(bar.selection, const TextSelection.collapsed(offset: 4));
  });

  group("an unfinished filter", () {
    const missingType = "Missing value for selector type";

    for (final isDark in [false, true]) {
      final theme = isDark ? "dark" : "light";

      testWidgets("keeps the normal $theme field while choosing its value", (
        tester,
      ) async {
        final bar = await tester._showBar("", isDark: isDark);
        await bar.type("type:");
        await tester.eventually(() => expect(bar.showsSuggestions, isTrue));

        final style = bar.stylesOf("type:").single!;
        expect(
          style.color,
          mockQuerySelectorColor("type")!
              .readableOn(tester._decoration.fillColor!, contrast: 4.7),
        );
        expect(style.decoration, isNot(TextDecoration.underline));
        expect(tester._decoration.errorText, isNull);
        expect(find.text(missingType), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.eventually(() => expect(bar.showsSuggestions, isFalse));

        expect(find.text(missingType), findsOneWidget);
        expect(tester._borderColors, everyElement(tester._colors.danger));
        expect(
          bar.stylesOf("type:").single?.color,
          tester._colors.contentDanger,
        );
      });
    }

    testWidgets("is reported when the field loses focus", (tester) async {
      final bar = await tester._showBar("", isDark: false);
      await bar.type("type:");
      await tester.eventually(() => expect(bar.showsSuggestions, isTrue));
      expect(find.text(missingType), findsNothing);

      FocusManager.instance.primaryFocus!.unfocus();

      await tester.eventually(
        () => expect(find.text(missingType), findsOneWidget),
      );
    });

    testWidgets("does not hide the problems of other filters", (tester) async {
      final bar = await tester._showBar("", isDark: false);

      for (final (query, message) in [
        ("role: type:", "Missing value for selector role"),
        ("id:1 id:2 type:", "Selector id can only appear once"),
        ("status:bogus type:", "Value bogus is invalid for selector status"),
        ("status:a type:q", "Value a is invalid for selector status"),
      ]) {
        await bar.type(query);
        await tester.eventually(() => expect(bar.showsSuggestions, isTrue));

        await tester.eventually(
          () => expect(find.text(message), findsOneWidget),
        );
        expect(
          bar.stylesOf("type:").single?.decoration,
          isNot(TextDecoration.underline),
        );
      }
    });

    for (final isDark in [false, true]) {
      final theme = isDark ? "dark" : "light";

      testWidgets("keeps the normal $theme field while completing its value", (
        tester,
      ) async {
        const message = "Value q is invalid for selector type";
        final bar = await tester._showBar("", isDark: isDark);
        await bar.type("type:quest");
        final accepted = bar.stylesOf("quest").single!;
        final borders = tester._borderColors;

        await bar.type("type:q");
        await tester.eventually(() => expect(bar.suggestions, ["quest"]));

        expect(bar.stylesOf("q").single, accepted);
        expect(tester._borderColors, borders);
        expect(find.text(message), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.eventually(() => expect(bar.showsSuggestions, isFalse));

        expect(find.text(message), findsOneWidget);
        expect(tester._borderColors, everyElement(tester._colors.warning));
        expect(bar.stylesOf("q").single?.color, tester._colors.contentWarning);
      });
    }

    testWidgets("matches the start of a value like its suggestions do", (
      tester,
    ) async {
      final bar = await tester._showBar("", isDark: false);

      await bar.type("type:QU");
      await tester.eventually(() => expect(bar.suggestions, ["quest"]));

      expect(find.text("Value QU is invalid for selector type"), findsNothing);
    });

    testWidgets("reports a partial value once the cursor leaves it", (
      tester,
    ) async {
      const message = "Value q is invalid for selector type";
      final bar = await tester._showBar("", isDark: false);
      await bar.type("type:q");
      expect(find.text(message), findsNothing);

      await bar.type("type:q village");
      expect(find.text(message), findsOneWidget);

      await bar.type("type:q village", cursor: 6);
      expect(find.text(message), findsNothing);

      FocusManager.instance.primaryFocus!.unfocus();
      await tester.eventually(() => expect(find.text(message), findsOneWidget));
    });

    testWidgets("reports a value that no valid value starts with", (
      tester,
    ) async {
      final bar = await tester._showBar("", isDark: false);

      for (final (query, cursor, value) in [
        ("type:unknown", null, "unknown"),
        ("type:unknown village", null, "unknown"),
        ("type:unknown village", 5, "unknown"),
        ("type:qx", 6, "qx"),
      ]) {
        await bar.type(query, cursor: cursor);

        expect(
          find.text("Value $value is invalid for selector type"),
          findsOneWidget,
          reason: "$query at $cursor",
        );
        expect(
          bar.stylesOf(value).single?.color,
          tester._colors.contentWarning,
        );
      }
    });

    testWidgets("waits for its source before it is reported", (tester) async {
      const missingPage = "Missing value for selector page";
      final answer = Completer<SearchSelectorCompletionResult>();
      final bar = await tester._showBar(
        "",
        isDark: false,
        selectors: _sourceBackedSelectors,
        completeSelector: (_) => answer.future,
      );
      await bar.type("page:");
      expect(find.text(missingPage), findsNothing);
      await tester.pump(const Duration(milliseconds: 151));
      expect(find.text(missingPage), findsNothing);

      answer.complete(const SearchSelectorCompletionResult());

      await tester.eventually(
        () => expect(find.text(missingPage), findsOneWidget),
      );
    });
  });

  for (final (severity, query, message) in [
    ("warning", "type:unknown", "Value unknown is invalid for selector type"),
    ("error", "type:book type:quest", "Selector type can only appear once"),
  ]) {
    testWidgets("a long $severity wraps in a narrow bar", (tester) async {
      await tester._showBar(query, isDark: false, width: 240);

      final paragraph = tester.paragraphOf(message);

      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        paragraph.size.height,
        greaterThan(
          paragraph.getFullHeightForCaret(const TextPosition(offset: 0)) * 1.5,
        ),
      );
    });
  }

  group("highlighting", () {
    for (final isDark in [false, true]) {
      final theme = isDark ? "dark" : "light";

      testWidgets("$theme selectors read well in their own hue", (
        tester,
      ) async {
        final bar = await tester._showBar(
          "status:active id:1 hello",
          isDark: isDark,
        );
        final field = tester._decoration.fillColor!;

        for (final (selector, texts) in [
          ("status", ["status", "active"]),
          ("id", ["id"]),
        ]) {
          for (final text in texts) {
            final color = bar.stylesOf(text).first!.color!;
            expect(wcagContrast(color, field), greaterThanOrEqualTo(4.7));
            expect(
              color,
              mockQuerySelectorColor(selector)!
                  .readableOn(field, contrast: 4.7),
            );
          }
        }
        expect(
          bar.stylesOf("hello").first?.color,
          isNot(bar.stylesOf("status").first?.color),
        );
      });

      testWidgets("a $theme selector reads well on an unfilled bar", (
        tester,
      ) async {
        const surface = Color(0xFF7A4A20);
        final bar = await tester._showBar(
          "status:active",
          isDark: isDark,
          surface: surface,
          decoration: const InputDecoration(filled: false),
        );

        expect(
          wcagContrast(bar.stylesOf("status").first!.color!, surface),
          greaterThanOrEqualTo(4.7),
        );
      });

      testWidgets("a $theme warning is amber in its text, wave and border", (
        tester,
      ) async {
        const message = "Value bogus is invalid for selector status";
        final bar = await tester._showBar("status:bogus", isDark: isDark);
        final colors = tester._colors;
        final style = bar.stylesOf("bogus").first!;

        expect(style.color, colors.contentWarning);
        expect(style.decoration, TextDecoration.underline);
        expect(style.decorationColor, colors.contentWarning);
        expect(
          tester.paragraphOf(message).text.style?.color,
          colors.contentWarning,
        );
        expect(tester._borderColors, everyElement(colors.warning));
        expect(
          wcagContrast(colors.contentWarning, tester._decoration.fillColor!),
          greaterThanOrEqualTo(4.5),
        );
      });

      testWidgets("a $theme error wins over an earlier warning", (
        tester,
      ) async {
        const message = "Selector id can only appear once";
        final bar = await tester._showBar(
          "status:bogus id:1 id:2",
          isDark: isDark,
          validationIssues: const [
            QueryParseIssue(
              code: QueryIssueCode.invalidSelectorValue,
              severity: QuerySeverity.warning,
              message: "Another warning",
            ),
          ],
        );
        final colors = tester._colors;
        final ids = bar.stylesOf("id");

        expect(ids.first?.decoration, isNot(TextDecoration.underline));
        expect(ids.last?.color, colors.contentDanger);
        expect(ids.last?.decoration, TextDecoration.underline);
        expect(ids.last?.decorationColor, colors.contentDanger);
        expect(bar.stylesOf("bogus").first?.color, colors.contentWarning);
        expect(
          tester.paragraphOf(message).text.style?.color,
          colors.contentDanger,
        );
        expect(find.text("Another warning"), findsNothing);
        expect(tester._borderColors, everyElement(colors.danger));
      });

      testWidgets("a validation error wins over a $theme parse warning", (
        tester,
      ) async {
        await tester._showBar(
          "status:bogus",
          isDark: isDark,
          validationIssues: const [
            QueryParseIssue(
              code: QueryIssueCode.invalidSelectorValue,
              severity: QuerySeverity.error,
              message: "Rejected",
            ),
          ],
        );

        expect(
          tester.paragraphOf("Rejected").text.style?.color,
          tester._colors.contentDanger,
        );
        expect(tester._borderColors, everyElement(tester._colors.danger));
      });

      testWidgets("a $theme completion warning is amber", (tester) async {
        final bar = await tester._showBar(
          "",
          isDark: isDark,
          selectors: _sourceBackedSelectors,
          completeSelector: (_) async =>
              const SearchSelectorCompletionResult(warning: "Pages are late"),
        );
        await bar.type("page:a");
        await tester.eventually(
          () => expect(find.text("Pages are late"), findsOneWidget),
        );

        expect(
          tester.paragraphOf("Pages are late").text.style?.color,
          tester._colors.contentWarning,
        );
      });
    }
  });
}

extension on WidgetTester {
  Future<QueryBarDriver> _showBar(
    String query, {
    required bool isDark,
    List<QuerySelectorDefinition>? selectors,
    List<QueryParseIssue> validationIssues = const [],
    InputDecoration decoration = const InputDecoration(),
    Color surface = Colors.transparent,
    double width = 500,
    Future<SearchSelectorCompletionResult> Function(
      SearchSelectorCompletionRequest request,
    )?
    completeSelector,
  }) async {
    final panel = await pumpPanel(
      [if (isDark) dark],
      at: PanelLocation.component(
        Surface(
          color: surface,
          child: SizedBox(
            width: width,
            child: QueryBar(
              query: query,
              selectors: selectors ?? mockQuerySelectors,
              validationIssues: validationIssues,
              inputDecoration: decoration,
              completeSelector: completeSelector,
              onQueryChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    return panel.queryBar;
  }

  TypewriterColors get _colors => element(find.byType(QueryBar)).colors;

  /// The decoration the field paints, with the theme's defaults applied.
  InputDecoration get _decoration =>
      widget<InputDecorator>(find.byType(InputDecorator)).decoration;

  /// The color of the border at rest and while focused.
  List<Color?> get _borderColors {
    final decoration = _decoration;
    final borders = decoration.errorText == null
        ? [decoration.enabledBorder, decoration.focusedBorder]
        : [decoration.errorBorder, decoration.focusedErrorBorder];
    return [for (final border in borders) border?.borderSide.color];
  }
}
