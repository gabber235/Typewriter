import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  group("a row with interactive content", () {
    testWidgets("a click on that content activates the row instead", (
      tester,
    ) async {
      var rowActivations = 0;
      var innerActivations = 0;
      final panel = await tester.showComponent(
        innerActionRow(
          onRow: () => rowActivations++,
          onInner: () => innerActivations++,
        ),
      );

      await tester.tapAt(tester.getCenter(find.text("Inner action")));
      await panel.settle();

      expect(rowActivations, 1);
      expect(innerActivations, 0);
    });

    testWidgets("Tab reaches the row but never that content", (tester) async {
      var rowActivations = 0;
      var innerActivations = 0;
      final panel = await tester.showComponent(
        innerActionRow(
          onRow: () => rowActivations++,
          onInner: () => innerActivations++,
        ),
      );

      await panel.press(LogicalKeyboardKey.tab);
      expect(panel.search.result("Resource").isFocused, isTrue);

      await panel.press(LogicalKeyboardKey.tab);
      expect(panel.focused, isNot("Inner action"));
    });
  });

  testWidgets("a busy row shows its work beside its kind and shortcut", (
    tester,
  ) async {
    final busy = ValueNotifier(false);
    addTearDown(busy.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 360,
          child: ValueListenableBuilder(
            valueListenable: busy,
            builder: (context, loading, _) => SearchResultRow(
              row: searchRowContext(loading: loading),
              density: SearchResultDensity.row,
              kindLabel: "page",
              title: "Meet the Mayor",
            ),
          ),
        ),
      ),
    );

    // The spinner never settles, so the row turns busy after the panel did.
    busy.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(panel.search.result("Meet the Mayor").lines, [
      searchResultWorkingSemanticLabel,
      "Meet the Mayor",
      "Page",
      "1",
    ]);
  });

  for (final density in SearchResultDensity.values) {
    testWidgets(
      "a ${density.name} result takes its name, accent and icon from the appearance",
      (tester) async {
        final operations = PortableOperationResults();
        addTearDown(operations.dispose);
        const accent = Color(0xff3f51b5);
        final icon = skir.Icon.wrapIconify("material-symbols:book");
        final panel = await tester.pumpPanel(
          const [],
          at: PanelLocation.component(
            SizedBox(
              width: 360,
              child: PortableResultContent(
                node: presentationText("details", textLiteral("Act one")),
                scope: PortablePresentationScope(
                  bindings: const {},
                  budget: skir.EvaluationBudget(
                    maxSteps: 100,
                    maxCollectionItems: 100,
                  ),
                  operations: operations,
                ),
                row: searchRowContext(),
                density: density,
                appearance: skir.ResourceAppearance(
                  label: "Main story",
                  accent: accent.toSkirColor(),
                  icon: icon,
                  kind: "Thing",
                ),
                kindLabel: "Book",
              ),
            ),
          ),
        );

        final row = panel.search.result("Main story");
        expect(row.lines, containsAll(["Main story", "Book"]));
        expect(panel.shows("Act one"), isTrue);
        expect(row.rect.height, lessThan(64));
        // The accent and icon only show as pixels, so they are read from the
        // widgets that paint them.
        expect(
          tester.widget<ResourceIcon>(find.byType(ResourceIcon)).icon,
          icon,
        );
        if (density == SearchResultDensity.row) {
          expect(
            tester
                .widget<SearchResultCard>(find.byType(SearchResultCard))
                .color,
            accent,
          );
        }
      },
    );
  }

  testWidgets("a result that cannot be used loses its color", (tester) async {
    Future<Color> nameOf({required bool available}) async {
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          SizedBox(
            width: 360,
            child: SearchResultRow(
              row: searchRowContext(),
              density: SearchResultDensity.row,
              accent: Colors.purple,
              title: _title,
              available: available,
              body: const SearchResultDescription(description: _details),
            ),
          ),
        ),
      );
      return tester._inkOf(_title);
    }

    expect(await nameOf(available: true), isNot(tester._inkOf(_details)));
    expect(await nameOf(available: false), tester._inkOf(_details));
  });

  testWidgets("a dot only parts the kind from details that show something", (
    tester,
  ) async {
    Future<Finder> summary(Widget details) async {
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          SizedBox(
            width: 360,
            child: SearchResultSummary(
              name: const SearchResultTitle(title: _title),
              kindLabel: "tag",
              details: [details],
            ),
          ),
        ),
      );
      return find.byType(SearchResultSummary);
    }

    expect(await summary(const Text("Quests")), paints..circle(radius: 1.5));
    expect(
      await summary(const SizedBox.shrink()),
      isNot(paints..circle(radius: 1.5)),
    );
  });

  testWidgets("a result without details shows only its name and kind", (
    tester,
  ) async {
    final operations = PortableOperationResults();
    addTearDown(operations.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        SizedBox(
          width: 360,
          child: PortableResultContent(
            node: presentationColumn("details", const []),
            scope: PortablePresentationScope(
              bindings: const {},
              budget: skir.EvaluationBudget(
                maxSteps: 100,
                maxCollectionItems: 100,
              ),
              operations: operations,
            ),
            row: searchRowContext(),
            density: SearchResultDensity.row,
            appearance: skir.ResourceAppearance(
              label: "Lost tag",
              accent: const Color(0xff9e9e9e).toSkirColor(),
              icon: skir.Icon.wrapIconify("material-symbols:book"),
              kind: "Thing",
            ),
            kindLabel: "Tag",
          ),
        ),
      ),
    );

    expect(panel.search.result("Lost tag").lines, ["Lost tag", "Tag", "1"]);
  });

  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    for (final density in SearchResultDensity.values) {
      final name = "a ${theme.name} ${density.name} result";

      testWidgets("$name shows selection as a fill and focus as an outline", (
        tester,
      ) async {
        final shown = <(bool, bool), _ShownRow>{};
        for (final selected in [false, true]) {
          for (final focused in [false, true]) {
            shown[(selected, focused)] = await tester._showRow(
              _row(density: density, selected: selected, focused: focused),
              theme: theme,
            );
          }
        }
        final idle = shown[(false, false)]!;
        final selected = shown[(true, false)]!;

        expect(idle.fill, density.filled ? isNot(idle.surface) : idle.surface);
        expect(
          _distance(selected.fill, selected.surface),
          greaterThan(_distance(idle.fill, idle.surface) * 2),
        );
        expect(shown[(true, true)]!.fill, selected.fill);

        for (final MapEntry(key: (_, focused), value: row) in shown.entries) {
          expect(row.outlines, focused ? [2.0] : isEmpty);
          expect(row.shadows, isEmpty);
          expect(row.titleRect, idle.titleRect);
          expect(row.iconRect, idle.iconRect);
        }
      });

      testWidgets("$name stays readable in its accent in every state", (
        tester,
      ) async {
        for (final accent in [
          Colors.purple,
          Colors.yellow,
          Colors.black,
          Colors.white,
        ]) {
          for (final selected in [false, true]) {
            for (final focused in [false, true]) {
              final row = await tester._showRow(
                _row(
                  density: density,
                  selected: selected,
                  focused: focused,
                  accent: accent,
                ),
                theme: theme,
              );
              for (final label in [_title, "Page", _details, "1"]) {
                expect(
                  wcagContrast(tester._inkOf(label), row.fill),
                  greaterThanOrEqualTo(4.5),
                  reason: "$label on $accent, $selected, $focused",
                );
              }
              // Without a hue of its own the kind would be as loud as the name.
              final neutral = accent == Colors.black || accent == Colors.white;
              expect(
                tester._inkOf("Page"),
                tester._inkOf(neutral ? _details : _title),
              );
              expect(tester._inkOf(_title), isNot(tester._inkOf(_details)));
            }
          }
        }
      });
    }
  }

  for (final density in SearchResultDensity.values) {
    testWidgets("a ${density.name} result reads its kind and details below its "
        "name, with the shortcut at the end", (tester) async {
      await tester._showRow(_row(density: density));

      final title = tester.getRect(find.text(_title));
      final kind = tester.getRect(find.text("Page"));
      final details = tester.getRect(find.text(_details));
      expect(kind.top, greaterThanOrEqualTo(title.bottom));
      expect(kind.left, title.left);
      expect(details.left, greaterThan(kind.right));
      expect(details.center.dy, closeTo(kind.center.dy, 1));
      expect(
        tester.getRect(find.byType(ShortcutDisplay)).left,
        greaterThan(details.right),
      );
    });

    testWidgets("a ${density.name} result fits long content in a narrow place "
        "with large text", (tester) async {
      await tester.pumpPanel(
        const [],
        at: PanelLocation.component(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(
              width: 240,
              child: SearchResultRow(
                row: searchRowContext(),
                density: density,
                leading: const Icon(Icons.article_outlined),
                title: "A very long name for a page that nobody shortened",
                kindLabel: "an unusually long resource type name",
                body: const SearchResultDescription(
                  description: "Every chapter this page is a part of",
                ),
                footer: const Text("A reason that wraps over several lines"),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      final row = tester.getRect(find.byType(SearchResultRow));
      final reason = tester.getRect(
        find.text("A reason that wraps over several lines"),
      );
      expect(row.expandToInclude(reason), row);
      expect(reason.left, tester.getRect(find.byType(SearchResultTitle)).left);
    });
  }

  testWidgets("a value without a name reads its content as the name", (
    tester,
  ) async {
    await tester._showRow(
      SearchResultRow(
        row: searchRowContext(),
        density: SearchResultDensity.compact,
        accent: Colors.purple,
        leading: const Icon(Icons.article_outlined),
        body: const Text(_title),
        footer: const Text(_details),
      ),
    );

    expect(tester._inkOf(_title), isNot(tester._inkOf(_details)));
    expect(
      tester.getRect(find.text(_details)).top,
      greaterThanOrEqualTo(tester.getRect(find.text(_title)).bottom),
    );
  });

  testWidgets("Tab outlines the row it reaches", (tester) async {
    final panel = await tester.showComponent(
      _row(density: SearchResultDensity.row),
    );
    expect(tester._shownRow.outlines, isEmpty);

    await panel.press(LogicalKeyboardKey.tab);

    expect(tester._shownRow.outlines, [2.0]);
  });
}

const _title = "Meet the Mayor";
const _details = "Main Quest. Village";

SearchResultRow _row({
  required SearchResultDensity density,
  bool selected = false,
  bool focused = false,
  Color accent = Colors.purple,
}) => SearchResultRow(
  row: searchRowContext().copyWith(selected: selected, focused: focused),
  density: density,
  accent: accent,
  leading: const Icon(Icons.article_outlined),
  kindLabel: "page",
  title: _title,
  body: const SearchResultDescription(description: _details),
);

/// How far apart two opaque colors are, summed over their channels.
double _distance(Color a, Color b) =>
    (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();

/// What a row paints. Its fill and outline only show as pixels, so they are
/// read from the boxes that paint them.
final class _ShownRow {
  const _ShownRow({
    required this.surface,
    required this.fill,
    required this.outlines,
    required this.shadows,
    required this.titleRect,
    required this.iconRect,
  });

  final Color surface;
  final Color fill;

  /// The widths of the visible outlines around the whole row.
  final List<double> outlines;
  final List<BoxShadow> shadows;
  final Rect titleRect;
  final Rect iconRect;
}

extension on WidgetTester {
  Future<_ShownRow> _showRow(
    SearchResultRow row, {
    ThemeMode theme = ThemeMode.light,
  }) async {
    await pumpWidget(const SizedBox.shrink());
    await pumpPanel([
      if (theme == ThemeMode.dark) dark,
    ], at: PanelLocation.component(SizedBox(width: 440, child: row)));
    return _shownRow;
  }

  _ShownRow get _shownRow {
    final row = find.byType(SearchResultRow);
    final size = getSize(row);
    final surface = Surface.colorOf(element(row));
    final decorations = [
      for (final box
          in find
              .descendant(of: row, matching: find.byType(DecoratedBox))
              .evaluate())
        if ((box.widget as DecoratedBox).decoration case final BoxDecoration it)
          (size: box.size, decoration: it),
    ];
    final frame = [
      for (final box in decorations)
        if (box.size == size) box.decoration,
    ];
    return _ShownRow(
      surface: surface,
      fill: frame
          .map((box) => box.color)
          .nonNulls
          .fold(surface, (under, color) => Color.alphaBlend(color, under)),
      outlines: [
        for (final box in frame)
          if (box.border case final Border border when border.top.color.a > 0)
            border.top.width,
      ],
      shadows: [for (final box in decorations) ...?box.decoration.boxShadow],
      titleRect: getRect(find.text(_title)),
      iconRect: getRect(find.byIcon(Icons.article_outlined)),
    );
  }

  Color _inkOf(String label) => paragraphOf(label).text.style!.color!;
}
