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
import "package:widgetbook_workspace/support/explorer/catalog_lines.dart";
import "package:widgetbook_workspace/support/explorer/catalog_stage.dart";
import "package:widgetbook_workspace/support/story.dart";

import "support/stories.dart";

void main() {
  setUpAll(loadStoryFonts);

  testWidgets("walking through the list with the arrows or with j and k shows "
      "each part in the panel and keeps the keyboard in the list", (
    tester,
  ) async {
    await tester.openExplorer();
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

  testWidgets("a part that starts new is made by the panel in the same owner, "
      "and only once", (tester) async {
    await tester.openExplorer();
    final example = tester.exampleOf(tester.chosen).resource;
    final before = tester.working.entries.keys.toSet();

    await tester.tapInStory(find.text("New"));
    await tester.runStory(duration: const Duration(seconds: 2));

    final made = tester.working.entries.keys.toSet().difference(before).single;
    final relations = tester.working.relations;
    expect(tester.routed, made);
    expect(relations.ownerOf(made), relations.ownerOf(example));
    expect(
      tester.working.resource(made)!.configuration,
      tester.working.resource(example)!.configuration,
    );

    await tester.tapInStory(find.text("Example"));
    expect(tester.routed, example);
    await tester.tapInStory(find.text("New"));
    expect(tester.routed, made);
    expect(tester.working.entries, hasLength(before.length + 1));
  });

  testWidgets("a part of your own comes from the search of the panel", (
    tester,
  ) async {
    await tester.openExplorer();
    final before = tester.working.entries.keys.toSet();
    final type = tester.chosen.type!;

    await tester.tapInStory(find.text("Your own"));
    await tester.runStory(duration: const Duration(seconds: 2));
    await tester.pressInStory(LogicalKeyboardKey.enter);
    await tester.runStory(duration: const Duration(seconds: 2));

    final made = tester.working.entries.keys.toSet().difference(before).single;
    expect(
      tester.working.resource(made)!.configuration.definition,
      type.definition.id,
    );
    expect(tester.routed, made);
  });

  testWidgets(
    "a part no content has is made to show it, and the next part shows "
    "its example again",
    (tester) async {
      // Its content holds only the types of the conformance extension.
      final published = PublishedCatalog.of(ExampleRealm.conformance);
      await tester.openExplorer(story: _showing(published));
      final example = tester.chosen;
      final before = tester.working.entries.keys.toSet();
      final missing = published.parts.whereType<PublishedTypePart>().firstWhere(
        (it) => switch (it.example) {
          MadePart(:final type) => type.definition == it.type!.definition.id,
          _ => false,
        },
      );

      await tester.choose(missing);
      final made = tester.working.entries.keys
          .toSet()
          .difference(before)
          .single;
      expect(
        tester.working.resource(made)!.configuration,
        (missing.example as MadePart).type,
      );

      await tester.choose(example);
      expect(tester.routed, tester.exampleOf(example).resource);
      expect(tester.working.entries, hasLength(before.length + 1));
    },
  );

  testWidgets("a part nothing shows says why, and can be found as such", (
    tester,
  ) async {
    await tester.openExplorer();

    await tester.tapInStory(find.textContaining("cannot be shown"));
    await tester.tapInStory(
      find.descendant(
        of: find.byType(CatalogBrowser),
        matching: find.byType(EditableText),
      ),
    );
    tester.testTextInput.enterText("a");
    await tester.runStory();
    await tester.pressInStory(LogicalKeyboardKey.arrowDown);

    final reason = (tester.chosen.example as UnseenPart).reason;
    expect(find.text(reason), findsOneWidget);
  });

  testWidgets("leaving the search for something of your own goes back to the "
      "example, and the keyboard to the list", (tester) async {
    await tester.openExplorer();
    final example = tester.exampleOf(tester.chosen).resource;
    final before = tester.working.entries.length;

    await tester.tapInStory(find.text("Your own"));
    await tester.runStory(duration: const Duration(seconds: 2));
    expect(tester.searches, isNotEmpty);
    await tester.pressInStory(LogicalKeyboardKey.escape);
    await tester.runStory(duration: const Duration(seconds: 2));

    expect(tester.searches, isEmpty);
    expect(tester.content, PartContent.example);
    expect(tester.routed, example);
    expect(tester.working.entries, hasLength(before));
    expect(tester.listHasKeyboard, isTrue);

    await tester.tapInStory(find.text("Your own"));
    await tester.runStory(duration: const Duration(seconds: 2));
    expect(tester.searches, isNotEmpty, reason: "it can be asked for again");
  });

  testWidgets("each kind of presentation is really on screen, with the "
      "keyboard still in the list", (tester) async {
    await tester.openExplorer();
    final silent = <String>[];
    final looks = {
      for (final part in tester.published.parts.whereType<PublishedLook>())
        if (part.example is ShownPart &&
            part.role != skir.PresentationRole.inspector)
          (part.role, part.key): part,
    };

    final chosen = switch (Cases.now) {
      Cases.short => {for (final look in looks.values) look.role: look}.values,
      Cases.full => looks.values,
    };
    for (final look in chosen) {
      await tester.choose(look);
      final name = "${look.role.title} of ${look.name}";
      if (!tester.isThere) {
        silent.add("$name does not show");
      }
      if (!tester.listHasKeyboard) silent.add("$name took the keyboard");
    }

    expect(silent.join("\n"), isEmpty);
    expect(looks.keys.map((it) => it.$1).toSet(), hasLength(greaterThan(4)));
  });

  testWidgets("walking past a search or a picker keeps the keyboard in the "
      "list at every step", (tester) async {
    await tester.openExplorer();
    final looks = [
      for (final look in tester.published.parts.whereType<PublishedLook>())
        if (look.example is ShownPart &&
            (look.role == skir.PresentationRole.referencePickerResult ||
                look.role == skir.PresentationRole.resourceSearchResult))
          look,
    ];
    expect(looks, hasLength(greaterThan(2)));

    for (final look in Cases.now.of(looks, short: 2)) {
      tester.widget<CatalogBrowser>(find.byType(CatalogBrowser)).onChosen(look);
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.listHasKeyboard, isTrue, reason: "${look.key} $frame");
      }
    }
  });

  const slices = 3;
  for (var slice = 0; slice < slices; slice++) {
    testWidgets("what is no value inside something else is on screen, "
        "${slice + 1} of $slices", (tester) async {
      await tester.openExplorer();
      final roots = {
        for (final part in tester.published.parts)
          if (part.example case ShownPart(:final location)
              when location.path.segments.isEmpty)
            if (part is PublishedTypePart ||
                part is PublishedLook &&
                    part.role == skir.PresentationRole.inspector)
              (part is PublishedLook ? part.material : null, location): part,
      };
      final silent = <String>[];

      final chosen = Cases.now.of([
        for (final (index, part) in roots.values.indexed)
          if (index % slices == slice) part,
      ], short: 3);
      for (final part in chosen) {
        await tester.choose(part);
        if (!tester.isThere) {
          silent.add("${part.key} ${part.name}");
        }
      }

      expect(roots.length, greaterThan(20));
      expect(silent.join("\n"), isEmpty);
    });
  }

  testWidgets("what is made to show it is on screen as well", (tester) async {
    // Its content holds only the types of the conformance extension.
    final published = PublishedCatalog.of(ExampleRealm.conformance);
    await tester.openExplorer(story: _showing(published));
    final silent = <String>[];
    final made = {
      for (final part in published.parts)
        if (part.example case MadePart(:final type))
          (part is PublishedLook ? part.role : null, type): part,
    };

    for (final part in Cases.now.of(made.values.toList(), short: 3)) {
      await tester.choose(part);
      if (!tester.isThere) silent.add("${part.key} ${part.name}");
    }

    expect(made, isNotEmpty);
    expect(silent.join("\n"), isEmpty);
  });

  testWidgets("walking on after something new goes back to examples and makes "
      "nothing", (tester) async {
    await tester.openExplorer();
    await tester.tapInStory(find.text("New"));
    await tester.runStory(duration: const Duration(seconds: 2));
    final before = tester.working.entries.length;

    for (var step = 0; step < 3; step++) {
      await tester.pressInStory(LogicalKeyboardKey.arrowDown);
      await tester.runStory(duration: const Duration(seconds: 1));
    }

    expect(tester.content, PartContent.example);
    expect(tester.working.entries, hasLength(before));
  });

  testWidgets("a card further down a list is brought into sight", (
    tester,
  ) async {
    await tester.openExplorer(window: const Size(960, 700));
    final book = tester.published.parts.whereType<PublishedLook>().firstWhere(
      (it) => it.role == skir.PresentationRole.item && it.name == "Book",
    );
    await tester.choose(book);
    await tester.runStory(duration: const Duration(seconds: 1));

    final id = AuthoringResourceIdentifier.inScope(
      showcaseScope,
      tester.exampleOf(book).resource,
    );
    expect(
      find
          .byWidgetPredicate((it) => it is SelectableScope && it.id == id)
          .hitTestable(),
      findsWidgets,
    );
  });

  for (final window in [const Size(1440, 900), const Size(960, 700)]) {
    testWidgets("a card on a page stands where nothing covers it in a window "
        "of ${window.width.round()} by ${window.height.round()}", (
      tester,
    ) async {
      await tester.openExplorer(window: window);
      final card = tester.published.parts
          .whereType<PublishedTypePart>()
          .firstWhere((it) => it.name == "Simple Message Action");

      await tester.choose(card);
      expect(tester.isFree(tester.exampleOf(card).resource), isTrue);

      await tester.tapInStory(find.text("New"));
      await tester.runStory(duration: const Duration(seconds: 3));
      final made = tester.working.entries.keys.last;
      expect(made, isNot(tester.exampleOf(card).resource));
      expect(tester.isFree(made), isTrue, reason: "also what was just made");
    });
  }

  testWidgets("a search that finds nothing here leads to where it does", (
    tester,
  ) async {
    await tester.openExplorer();
    await tester.tapInStory(find.text("Type"));
    await tester.search("sequence page editor");

    await tester.tapInStory(find.textContaining(" under Place"));
    await tester.runStory(duration: const Duration(seconds: 2));

    expect(tester.chosen, isA<PublishedLook>());
    expect(tester.listHasKeyboard, isTrue);
  });

  testWidgets("the problems it counts are those of the example content, not of "
      "values nobody filled in", (tester) async {
    await tester.openExplorer();
    final issues = tester.world.container
        .read(realmChangesProvider(showcaseScope))
        .issues;
    final all = tester.world.container
        .read(resourceIssuesProvider(showcaseScope))
        .requireValue
        .findings;

    expect(issues, isNotEmpty, reason: "a real problem still counts");
    expect(
      issues.map((it) => it.primary?.resource),
      everyElement(isNot(isIn(tester.published.madeUp))),
    );
    expect(
      issues.whereType<RealmChangesFinding>(),
      hasLength(
        all
            .where(
              (it) => !tester.published.madeUp.contains(it.primary?.resource),
            )
            .length,
      ),
    );
  });

  testWidgets("the focus ring travels with the mark from row to row", (
    tester,
  ) async {
    await tester.openExplorer();
    double ring() {
      late double top;
      expect(
        find
            .descendant(
              of: find.descendant(
                of: find.byType(CatalogBrowser),
                matching: find.byType(GlidingSelection),
              ),
              matching: find.byType(CustomPaint),
            )
            .first,
        paints
          ..rrect()
          ..something((method, arguments) {
            if (method != #drawRRect) return false;
            final paint = arguments[1] as Paint;
            top = (arguments[0] as RRect).top;
            return paint.style == PaintingStyle.stroke;
          }),
      );
      return top;
    }

    final before = ring();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final between = ring();
    await tester.runStory(duration: const Duration(seconds: 1));

    expect(between, greaterThan(before));
    expect(between, lessThan(ring()));
  });

  for (final window in [const Size(1440, 900), const Size(390, 844)]) {
    testWidgets("everything in the list fits with text twice as large, "
        "${window.width.round()} wide", (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.openExplorer(window: window, viewport: window.width < 960);

      final browser = find.byType(CatalogBrowser);
      for (final row
          in find
              .descendant(of: browser, matching: find.byType(NavigationRowFace))
              .evaluate()) {
        final label = find.descendant(
          of: find.byElementPredicate((it) => it == row),
          matching: find.byType(RichText),
        );
        expect(
          tester.getSize(label.last).height,
          lessThanOrEqualTo(row.size!.height),
        );
      }
      for (final choice in ["Source", "Type", "Place", "Example", "Your own"]) {
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byWidgetPredicate((it) => it is ChoiceBar),
            matching: find.byWidgetPredicate(
              (it) => it is RichText && it.text.toPlainText() == choice,
            ),
          ),
        );
        expect(text.didExceedMaxLines, isFalse, reason: "$choice is cut off");
      }
    });
  }

  testWidgets("a phone shows the list and the panel one at a time", (
    tester,
  ) async {
    await tester.openExplorer(window: const Size(390, 844), viewport: true);
    final name = tester.chosen.name;
    expect(find.byType(CatalogBrowser).hitTestable(), findsOneWidget);

    await tester.tapInStory(find.text("Open"));
    expect(find.byType(CatalogBrowser), findsNothing);
    expect(find.text(name), findsWidgets);

    await tester.tapInStory(find.text("Catalog"));
    expect(find.byType(CatalogBrowser).hitTestable(), findsOneWidget);
  });
}

/// The explorer over [published], with the content that belongs to it.
WidgetBuilder _showing(PublishedCatalog published) =>
    (_) => Story(
      [
        signedIn(ada, organization: acme),
        exampleRealm(
          content: published.document,
          definitions: ExampleRealm.conformance,
        ),
      ],
      at: PanelLocation.route(
        const RealmRouteTree().surface(
          showcaseScope,
          const SurfaceTarget.home(),
        ),
      ),
      around: (run) =>
          CatalogExplorer(run: run, published: published, scope: showcaseScope),
    );

extension on WidgetTester {
  Future<void> openExplorer({
    Size window = desktopWindow,
    bool viewport = false,
    WidgetBuilder story = catalogExplorerUseCase,
  }) async {
    await pumpStory(story, window: window, viewport: viewport);
    await runStory(duration: const Duration(seconds: 2));
  }

  /// Chooses [part] in the list, wherever it stands.
  Future<void> choose(PublishedPart part) async {
    widget<CatalogBrowser>(find.byType(CatalogBrowser)).onChosen(part);
    if (part.example is UnseenPart) return runStory();
    // It says so only after it gave the panel its time.
    for (var tries = 0; tries < 50; tries++) {
      await runStory(duration: const Duration(milliseconds: 500));
      if (_opened?.part == part) return;
    }
    throw TestFailure("${part.name} never opened");
  }

  ({PublishedPart part, bool there})? get _opened =>
      widget<CatalogNotice>(find.byType(CatalogNotice, skipOffstage: false))
          .opened
          .value;

  /// Whether the panel really shows what was chosen last.
  bool get isThere => _opened?.there ?? false;

  CatalogExplorer get _explorer =>
      widget(find.byType(CatalogExplorer, skipOffstage: false));

  PublishedPart get chosen =>
      widget<CatalogBrowser>(find.byType(CatalogBrowser, skipOffstage: false))
          .chosen;

  skir.ValueLocation exampleOf(PublishedPart part) =>
      (part.example as ShownPart).location;

  PublishedCatalog get published => _explorer.published;

  World get world => _explorer.run.world;

  /// What the part below the list is shown with.
  PartContent? get content => widget<ChoiceBar<PartContent>>(
    find.byType(ChoiceBar<PartContent>, skipOffstage: false),
  ).selected;

  bool get listHasKeyboard {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.findAncestorWidgetOfExactType<CatalogBrowser>() != null;
  }

  /// The searches and pickers that are open in the panel.
  Iterable<PaletteScope> get searches =>
      widgetList<PaletteScope>(find.byType(PaletteScope))
          .where((it) => it.session.isOpen);

  /// Looks for [words] in the list.
  Future<void> search(String words) async {
    await tapInStory(
      find.descendant(
        of: find.byType(CatalogBrowser),
        matching: find.byType(EditableText),
      ),
    );
    testTextInput.enterText(words);
    await runStory();
  }

  /// Whether the whole card of [resource] on the page can be pressed.
  bool isFree(skir.ResourceId resource) {
    final id = AuthoringResourceIdentifier.inScope(showcaseScope, resource);
    final card = find.descendant(
      of: find.byType(InteractiveViewer),
      matching: find.byWidgetPredicate(
        (it) => it is SelectableScope && it.id == id,
      ),
    );
    if (card.evaluate().isEmpty) return false;
    final box = renderObject<RenderBox>(card.first);
    // Its corners are round, and a line can start at its side.
    final place = getRect(card.first).deflate(12);
    return [
      place.center,
      place.topCenter,
      place.bottomCenter,
      place.centerLeft,
      Offset(place.right - 40, place.center.dy),
    ].every((at) {
      final hit = HitTestResult();
      binding.hitTestInView(hit, at, view.viewId);
      return hit.path.any((entry) {
        for (
          var node = entry.target is RenderObject
              ? entry.target as RenderObject
              : null;
          node != null;
          node = node.parent
        ) {
          if (identical(node, box)) return true;
        }
        return false;
      });
    });
  }

  /// The resource the panel beside the list has open.
  skir.ResourceId? get routed =>
      _explorer.run.world.container.read(routedResourceProvider(showcaseScope));

  AuthoringDocument get working => _explorer.run.world.container
      .read(workingAuthoringDocumentProvider(showcaseScope))
      .requireValue;
}
