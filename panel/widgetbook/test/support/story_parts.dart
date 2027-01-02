import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/architecture.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/support/catalog.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

import "shown_widgets.dart";
import "stories.dart";

/// Every story of the catalog in its order.
final List<WidgetbookUseCase> catalogStories = WidgetbookRoot(children: catalog)
    .leaves
    .whereType<WidgetbookUseCase>()
    .toList();

/// Every story of the catalog, by its path such as
/// `organization/people/people-page`.
final Map<String, WidgetbookUseCase> stories = {
  for (final useCase in catalogStories) useCase.path: useCase,
};

/// The parts the stories are split into, each in a file of its own in
/// `test/stories` so that they run side by side.
const storyParts = 6;

/// The stories of [part], which counts from one.
Map<String, WidgetbookUseCase> storiesOf(int part) => {
  for (final (index, MapEntry(:key, :value)) in stories.entries.indexed)
    if (index % storyParts == part - 1) key: value,
};

/// The widgets no story can show, each with the reason. Prefer a story that
/// starts opened or a knob for the state over an entry here.
const _cannotBeShown = {
  "MissingSearchResultRendererRow":
      "stands in for a kind of result nobody registered a row for, which is a "
      "mistake in the code and not a state of the panel",
  "_ReadingStart":
      "holds the keyboard when the organizations page opens and draws nothing",
};

/// The window of an iPhone, one of the viewports Widgetbook offers.
const phoneWindow = Size(390, 844);

/// Renders every story of [part] with each option of its choice knobs
/// (dropdowns, segments and switches) and each state of its switchboards in
/// turn. An option can bring knobs of its own, and then each of their options
/// shows with it. All of that shows again in the window of a phone, and the
/// initial knobs in the dark theme.
///
/// A short run takes some of the options of a knob over data, such as every
/// published type. On a phone it only shows the initial knobs, the loading state
/// and the switchboards.
///
/// A story fails when it throws or overflows in any variant. A widget of the
/// panel fails when no story of any part shows it, which the part that finishes
/// last finds out.
void renderStories(int part) {
  setUpAll(loadStoryFonts);

  final full = Cases.now == Cases.full;
  final shown = ShownWidgets();
  final rendered = <String>{};

  /// Watches a story across delayed states and checks that it neither throws
  /// nor overflows. Full runs keep motion and real picture decoding sleeps on;
  /// short runs use reduced motion so two frames cover the window.
  Future<void> watch(WidgetTester tester, String story) async {
    if (full) {
      for (var second = 0; second < 5; second++) {
        expect(tester.takeException(), isNull, reason: story);
        shown.record(tester);
        await tester.runStory(frame: const Duration(seconds: 1));
      }
      expect(tester.takeException(), isNull, reason: story);
      shown.record(tester);
      return;
    }
    expect(tester.takeException(), isNull, reason: story);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull, reason: story);
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull, reason: story);
  }

  /// Goes to each state of every switchboard the story shows, and watches it.
  Future<void> watchStates(WidgetTester tester, String story) async {
    final boards = find.byType(Switchboard);
    for (var board = 0; board < boards.evaluate().length; board++) {
      Switchboard switchboard() => tester.widget(boards.at(board));
      for (final (index, name) in switchboard().states.indexed) {
        if (index == switchboard().state) continue;
        switchboard().onChanged(index);
        // A state that mounts a new Story needs its mount frame and initial
        // connections before watch jumps seconds ahead.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 100));
        await watch(tester, "$story, $name");
        if (full) {
          // What arrives in steps takes no more than a short one per frame.
          await tester.runStory(frame: const Duration(milliseconds: 25));
          shown.record(tester);
        }
      }
    }
  }

  Future<void> pump(
    WidgetTester tester,
    WidgetBuilder builder, {
    required String path,
    Map<String, String> knobs = const {},
    bool dark = false,
    Size window = desktopWindow,
    bool viewport = false,
  }) => tester.pumpStory(
    builder,
    path: path,
    knobs: knobs,
    dark: dark,
    window: window,
    viewport: viewport,
    motion: full,
    sleep: full,
    run: full ? const Duration(seconds: 1) : const Duration(milliseconds: 400),
    frame: const Duration(milliseconds: 100),
  );

  for (final MapEntry(key: path, value: story) in storiesOf(part).entries) {
    testWidgets("$path renders every variant", (tester) async {
      await pump(tester, story.builder, path: path);
      await watch(tester, "$path (initial)");
      final options = storyOptions(tester.storyKnobs.values);
      await watchStates(tester, "$path (initial)");

      final variants = [
        for (final (knob, option) in options) {knob: option},
      ];
      // It grows with the options that a variant brings.
      for (var index = 0; index < variants.length; index++) {
        final variant = variants[index];
        final name = variant.entries
            .map((knob) => "${knob.key}=${knob.value}")
            .join(",");
        await pump(tester, story.builder, path: path, knobs: variant);
        await watch(tester, "$path ($name)");
        for (final (knob, option) in storyOptions(tester.storyKnobs.values)) {
          if (options.add((knob, option))) {
            variants.add({...variant, knob: option});
          }
        }
      }

      for (final knobs in [
        const <String, String>{},
        // What stands in for a list is made for the phone separately.
        ...variants.where(
          (variant) =>
              full ||
              variant.values.any(
                (value) => value.toLowerCase().contains("loading"),
              ),
        ),
      ]) {
        // Nothing of the window before carries over to the phone.
        await tester.pumpWidget(const SizedBox.shrink());
        await pump(
          tester,
          story.builder,
          path: path,
          knobs: knobs,
          window: phoneWindow,
          viewport: true,
        );
        await watch(tester, "$path (phone $knobs)");
        if (knobs.isEmpty) await watchStates(tester, "$path (phone)");
      }

      await pump(tester, story.builder, path: path, dark: true);
      await watch(tester, "$path (dark)");
      await tester.pumpWidget(const SizedBox.shrink());
      // Drain zero duration timers scheduled during the final build (for
      // example flutter_animate's initState timer).
      await tester.pump(Duration.zero);
      rendered.add(path);
    });
  }

  // The tests below read what the stories above recorded, so they stay last.
  final folder = Directory("build/shown_stories");

  test("part $part showed all of its stories", () {
    expect(
      storiesOf(part).keys.toSet().difference(rendered),
      isEmpty,
      reason: "run the whole file, and fix the stories that failed first",
    );
    if (full) shown.keep(folder, part);
  });

  test("with all parts, a story shows every widget of the panel", () async {
    if (!full) {
      markTestSkipped(
        "The full widget completeness scan runs with TYPEWRITER_CASES=full, "
        "where motion, picture decoding and every window variant run.",
      );
      return;
    }
    final all = ShownWidgets();
    final waiting = [
      for (var other = 1; other <= storyParts; other++)
        if (!all.addKept(folder, other)) other,
    ];
    if (waiting.isNotEmpty) {
      markTestSkipped(
        "Not checked yet: part ${waiting.join(", ")} of test/stories did not "
        "pass on these sources so far. The last one to finish checks this.",
      );
      return;
    }
    final widgets = await panelWidgetsIn(Directory("../lib"));
    // Positive control: a scan that found nothing would pass silently.
    expect(widgets.map((widget) => widget.name), contains("TypewriterPanel"));
    final missing = all.missingFrom(widgets);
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
