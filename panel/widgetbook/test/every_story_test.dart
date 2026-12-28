import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/architecture.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/main.directories.g.dart";
import "package:widgetbook_workspace/support/catalog.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

import "support/shown_widgets.dart";
import "support/stories.dart";

/// Every story of the catalog, by its path such as
/// `organization/people/people-page`.
final Map<String, WidgetbookUseCase> stories = {
  for (final useCase in _useCases) useCase.path: useCase,
};

final _useCases = WidgetbookRoot(children: catalog).leaves
    .whereType<WidgetbookUseCase>()
    .toList();

/// The widgets no story can show, each with the reason. Prefer a story that
/// starts opened or a knob for the state over an entry here.
const _cannotBeShown = {
  "RevealedActions":
      "gets another design at the position field, and its story with that",
  "MissingSearchResultRendererRow":
      "stands in for a kind of result nobody registered a row for, which is a "
      "mistake in the code and not a state of the panel",
  "_PlacePicture":
      "places a file that a person picks on their computer, and a test cannot "
      "read a picture while a story runs",
  "_PictureStage": "shows the picture that _PlacePicture places",
  "_ReadingStart":
      "holds the keyboard when the organizations page opens and draws nothing",
};

/// The window of an iPhone, one of the viewports Widgetbook offers.
const phoneWindow = Size(390, 844);

/// Renders every story with each option of its choice knobs (dropdowns,
/// segments and switches) and each state of its switchboards in turn, its
/// initial knobs, its loading state and its switchboards again in the window of
/// a phone, and its initial knobs in the dark theme.
///
/// A story fails when it throws or overflows in any variant. A widget of the
/// panel fails when none of them shows it.
void main() {
  setUpAll(loadStoryFonts);

  final shown = ShownWidgets();
  final rendered = <String>{};

  /// Watches a story as long as a person would before turning a knob, since
  /// some states come or go by themselves.
  Future<void> watch(WidgetTester tester, String story) async {
    for (var second = 0; second < 5; second++) {
      expect(tester.takeException(), isNull, reason: story);
      shown.record(tester);
      await tester.runStory(frame: const Duration(seconds: 1));
    }
    expect(tester.takeException(), isNull, reason: story);
    shown.record(tester);
  }

  /// Goes to each state of every switchboard the story shows, and watches it.
  Future<void> watchStates(WidgetTester tester, String story) async {
    final boards = find.byType(Switchboard);
    for (var board = 0; board < boards.evaluate().length; board++) {
      Switchboard switchboard() => tester.widget(boards.at(board));
      for (final (index, name) in switchboard().states.indexed) {
        if (index == switchboard().state) continue;
        switchboard().onChanged(index);
        await watch(tester, "$story, $name");
        // What arrives in steps takes no more than a short one per frame.
        await tester.runStory(frame: const Duration(milliseconds: 25));
        shown.record(tester);
      }
    }
  }

  // Widgetbook opens a story by its path, so it cannot show the second of two
  // stories with the same name in one folder.
  test("every story has its own place in the catalog", () {
    expect(stories, hasLength(_useCases.length));
    expect(
      {for (final story in _useCases) story.name},
      {
        for (final story in WidgetbookRoot(
          children: directories,
        ).leaves.whereType<WidgetbookUseCase>())
          story.name,
      },
      reason: "a story outside catalogFolders is never shown",
    );
  });

  test("every folder of the catalog holds stories", () {
    for (final area in catalog) {
      for (final folder in area.children!) {
        expect(folder.children, isNotEmpty, reason: folder.path);
      }
    }
  });

  for (final MapEntry(key: path, value: story) in stories.entries) {
    testWidgets("$path renders every variant", (tester) async {
      await tester.pumpStory(story.builder, path: path);
      await watch(tester, "$path (initial)");
      final variants = storyVariants(tester.storyKnobs.values);
      await watchStates(tester, "$path (initial)");

      for (final variant in variants) {
        final name = variant.entries
            .map((knob) => "${knob.key}=${knob.value}")
            .join(",");
        await tester.pumpStory(story.builder, path: path, knobs: variant);
        await watch(tester, "$path ($name)");
      }

      for (final knobs in [
        const <String, String>{},
        // What stands in for a list is made for the phone separately.
        ...variants.where(
          (variant) => variant.values.any(
            (value) => value.toLowerCase().contains("loading"),
          ),
        ),
      ]) {
        // Nothing of the window before carries over to the phone.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpStory(
          story.builder,
          path: path,
          knobs: knobs,
          window: phoneWindow,
          viewport: true,
        );
        await watch(tester, "$path (phone $knobs)");
        if (knobs.isEmpty) await watchStates(tester, "$path (phone)");
      }

      await tester.pumpStory(story.builder, path: path, dark: true);
      await watch(tester, "$path (dark)");
      await tester.pumpWidget(const SizedBox.shrink());
      rendered.add(path);
    });
  }

  // Reads what the stories above recorded, so it stays the last test.
  test("a story shows every widget of the panel", () async {
    expect(
      stories.keys.toSet().difference(rendered),
      isEmpty,
      reason: "run the whole file, and fix the stories that failed first",
    );
    final widgets = await panelWidgetsIn(Directory("../lib"));
    // Positive control: a scan that found nothing would pass silently.
    expect(widgets.map((widget) => widget.name), contains("TypewriterPanel"));
    final missing = shown.missingFrom(widgets);
    expect(
      // One text, since a failure cuts a long list off.
      [
        for (final widget in missing)
          if (!_cannotBeShown.containsKey(widget.name)) widget,
      ].join("\n"),
      isEmpty,
      reason:
          "no story shows these widgets. Let a story start with them open, or "
          "add their state to a knob or a switchboard",
    );
    expect(
      _cannotBeShown.keys.toSet().difference({
        for (final widget in missing) widget.name,
      }),
      isEmpty,
      reason: "a story shows these widgets now, so remove their exceptions",
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
