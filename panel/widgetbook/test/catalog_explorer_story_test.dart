import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/catalog_explorer.stories.dart";
import "package:widgetbook_workspace/stories/features/realms/presentation/realm_story.dart";
import "package:widgetbook_workspace/support/explorer/catalog_browser.dart";
import "package:widgetbook_workspace/support/explorer/catalog_explorer.dart";
import "package:widgetbook_workspace/support/explorer/catalog_stage.dart";

import "support/stories.dart";

void main() {
  setUpAll(loadStoryFonts);

  testWidgets("walking through the list with the arrows or with j and k shows "
      "each part in the panel and keeps the keyboard in the list", (
    tester,
  ) async {
    await tester.pumpExplorer();
    final first = tester.chosen;
    expect(tester.routed, tester.exampleOf(first).resource);

    await tester.pressInStory(LogicalKeyboardKey.arrowDown);
    final second = tester.chosen;
    await tester.pressInStory(LogicalKeyboardKey.keyJ);
    final third = tester.chosen;

    expect({first.key, second.key, third.key}, hasLength(3));
    expect(tester.routed, tester.exampleOf(third).resource);

    await tester.pressInStory(LogicalKeyboardKey.keyK);
    expect(tester.chosen.key, second.key);
    expect(tester.routed, tester.exampleOf(second).resource);
  });

  testWidgets("a part of a form shows in a window where the inspector is a "
      "sheet, and the sheet goes down again for a page", (tester) async {
    await tester.pumpExplorer(window: const Size(1000, 800));
    final page = tester.chosen;

    await tester.lookFor("deadline event");
    expect(
      (tester.chosen as PublishedLook).role,
      skir.PresentationRole.inspector,
    );
    // The panel puts the sheet back in its place when the window gets another
    // size, also while the part still opens.
    tester.view.physicalSize = const Size(980, 800);
    await tester.runStory(duration: const Duration(seconds: 4));
    expect(tester.covered, isFalse);
    expect(tester.sheet, greaterThan(0.8));

    await tester.lookFor("${page.name} page layout");
    await tester.runStory(duration: const Duration(seconds: 4));
    expect(tester.sheet, lessThan(0.6));

    // Who is quicker than the sheet is not left with one that is up.
    await tester.typeWords("deadline event");
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    for (var frame = 0; frame < 200 && tester.sheet < 0.8; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.sheet, greaterThan(0.8));
    tester.widget<CatalogBrowser>(find.byType(CatalogBrowser)).onChosen(page);
    await tester.runStory(duration: const Duration(seconds: 4));
    expect(tester.sheet, lessThan(0.6));
  });

  testWidgets("a window that gets too narrow for both keeps the list and the "
      "panel as they were", (tester) async {
    await tester.pumpExplorer(window: const Size(1720, 900));
    await tester.pressInStory(LogicalKeyboardKey.arrowDown);
    final before = tester.chosen;

    tester.view.physicalSize = const Size(900, 900);
    await tester.runStory();
    expect(tester.takeException(), isNull);
    expect(tester.chosen.key, before.key);

    await tester.pressInStory(LogicalKeyboardKey.arrowDown);
    expect(tester.chosen.key, isNot(before.key));
    await tester.pressOn("Open");
    expect(find.byType(CatalogBrowser), findsNothing);
    await tester.pressOn("Catalog");
    expect(find.byType(CatalogBrowser), findsOneWidget);
  });

  testWidgets("hiding the list gives the panel the whole window", (
    tester,
  ) async {
    await tester.pumpExplorer(window: const Size(1720, 900));
    double width() => tester.getSize(find.byType(PanelStage).first).width;
    final beside = width();

    await tester.pressOn("Hide the list");
    expect(find.byType(CatalogBrowser), findsNothing);
    expect(width(), 1720);

    await tester.pressOn("Catalog");
    expect(find.byType(CatalogBrowser), findsOneWidget);
    expect(width(), beside);
    final before = tester.chosen;
    await tester.pressInStory(LogicalKeyboardKey.arrowDown);
    expect(
      tester.chosen.key,
      isNot(before.key),
      reason: "the list has the keys",
    );
  });

  testWidgets("a search lists what it finds best match first, tells parts with "
      "one name apart, and Escape ends it", (tester) async {
    await tester.pumpExplorer();
    final before = tester.chosen;
    await tester.pressOn("Realm");
    final opened = tester.rows[1].label;
    expect(tester.rows.first.label, "Realm");

    await tester.typeWords("deadline event");
    final rows = tester.rows;
    expect(rows.length, greaterThan(1));
    expect(rows.first.label, "Deadline Event");
    final same = rows.where((row) => row.label == "Deadline Event");
    expect(same.length, greaterThan(1));
    expect({
      for (final row in same) (row.trailing! as CatalogKind).name,
    }, hasLength(same.length));

    await tester.pressInStory(LogicalKeyboardKey.escape);
    expect(tester.query, isEmpty);
    expect(tester.chosen.key, before.key);
    expect(tester.rows.where((row) => row.selected), hasLength(1));
    expect(
      tester.rows.map((row) => row.label),
      contains(opened),
      reason: "its folders stay open",
    );
  });

  testWidgets("a choice that can be made never says why it cannot", (
    tester,
  ) async {
    await tester.pumpExplorer();
    await tester.lookFor("deadline event inspector");
    final choices = tester
        .widget<ChoiceBar<PartContent>>(
          find.byWidgetPredicate((it) => it is ChoiceBar<PartContent>),
        )
        .choices;
    final made = choices.firstWhere((it) => it.value == PartContent.started);
    expect(made.enabled, isTrue);
    expect(made.note, isNot(contains("Nobody")));
  });

  testWidgets("starting over takes away what was made and stays at the part", (
    tester,
  ) async {
    await tester.pumpExplorer();
    await tester.lookFor("deadline event inspector");
    final part = tester.chosen;
    final before = tester.entries;

    await tester.pressOn(PartContent.started.label);
    await tester.runStory(duration: const Duration(seconds: 3));
    expect(tester.entries, greaterThan(before));

    await tester.pressOn("Start over");
    await tester.runStory(duration: const Duration(seconds: 3));
    expect(tester.entries, before);
    expect(tester.chosen.key, part.key);
  });
}

extension on WidgetTester {
  Future<void> pumpExplorer({Size window = desktopWindow}) async {
    reduceMotion();
    await pumpStory(
      (context) => PageStorage(
        bucket: _places,
        child: Builder(builder: catalogExplorerUseCase),
      ),
      window: window,
    );
    addTearDown(() => _places = PageStorageBucket());
    await runStory();
  }

  /// The button or choice called [label].
  Future<void> pressOn(String label) async {
    final button = find.bySemanticsLabel(label);
    await tap(button.evaluate().isEmpty ? find.text(label) : button.first);
    await runStory();
  }

  Finder get _search => find.descendant(
    of: find.byType(CatalogBrowser),
    matching: find.byType(EditableText),
  );

  EditableText get search => widget<EditableText>(_search);

  String get query => search.controller.text;

  Future<void> typeWords(String words) async {
    await tap(_search);
    await runStory();
    await enterText(_search, words);
    await runStory();
  }

  /// Looks for [words] and goes to the best match.
  Future<void> lookFor(String words) async {
    await typeWords(words);
    await pressInStory(LogicalKeyboardKey.arrowDown);
  }

  List<NavigationRowFace> get rows => widgetList<NavigationRowFace>(
    find.descendant(
      of: find.byType(CatalogBrowser),
      matching: find.byType(NavigationRowFace),
    ),
  ).toList();

  /// Whether something says that the part cannot be shown.
  bool get covered => find
      .descendant(of: find.byType(CatalogNotice), matching: find.byType(Text))
      .evaluate()
      .isNotEmpty;

  /// How much of the height the sheet of the inspector takes.
  double get sheet => widget<DraggableScrollableSheet>(
    find.byType(DraggableScrollableSheet, skipOffstage: false),
  ).controller!.size;

  CatalogExplorer get _explorer =>
      widget(find.byType(CatalogExplorer, skipOffstage: false));

  PublishedPart get chosen =>
      widget<CatalogBrowser>(find.byType(CatalogBrowser, skipOffstage: false))
          .chosen;

  int get entries => _explorer.run.world.container
      .read(workingAuthoringDocumentProvider(showcaseScope))
      .value!
      .entries
      .length;

  skir.ValueLocation exampleOf(PublishedPart part) =>
      (part.example as ShownPart).location;

  skir.ResourceId? get routed =>
      _explorer.run.world.container.read(routedResourceProvider(showcaseScope));
}

/// Widgetbook has one too, for as long as it shows the story.
var _places = PageStorageBucket();
