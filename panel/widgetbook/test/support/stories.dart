import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_workspace/support/press.dart";

/// Marks the subtree a story renders in; a symbol, so no story key matches.
const _storyKey = ValueKey(#widgetbookStory);

/// Starting stories in a widget test, the way Widgetbook shows them.
extension StoryTester on WidgetTester {
  /// Shows [story] with its knobs set to [knobs] (label to option label);
  /// knobs left out keep their initial value. [dark] picks the dark
  /// Widgetbook theme. The story runs for [run] before this returns, longer
  /// for stories whose doubles answer late. A story that starts with
  /// something open runs until it opened, and fails when it never does.
  ///
  /// Like `pumpPanel`, the story renders in a desktop [window] and never
  /// reaches the network. Returns a driver over the story's world once its
  /// first frames ran; every story renders a panel stage. With [viewport] the
  /// window is one a person picked in Widgetbook.
  Future<PanelDriver> pumpStory(
    WidgetBuilder story, {
    Map<String, String> knobs = const {},
    String path = "story",
    bool dark = false,
    Size window = desktopWindow,
    bool viewport = false,
    bool? motion,
    bool sleep = true,
    Duration run = const Duration(seconds: 1),
    Duration frame = const Duration(milliseconds: 100),
  }) async {
    keepOffline();
    if (motion == true) {
      platformDispatcher.clearAccessibilityFeaturesTestValue();
    } else if (motion == false) {
      reduceMotion();
    }
    view
      ..physicalSize = window
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    final state = WidgetbookState(
      path: path,
      root: WidgetbookRoot(children: const []),
      queryParams: {
        "knobs": FieldCodec.encodeQueryGroup(knobs),
        if (viewport) "viewport": "{name:Phone}",
      },
    );
    addTearDown(state.dispose);
    await pumpWidget(
      WidgetbookScope(
        state: state,
        child: KeyedSubtree(
          key: _storyKey,
          child: Theme(
            data: buildTheme(dark ? Brightness.dark : Brightness.light),
            child: Builder(builder: story),
          ),
        ),
      ),
    );
    await runStory(duration: run, frame: frame, sleep: sleep);
    await _finishPresses(path, sleep: sleep);
    return PanelDriver(
      this,
      widget<PanelStage>(find.byType(PanelStage).first).world,
    );
  }

  Future<void> _finishPresses(String path, {required bool sleep}) async {
    final pressed = find.byType(PressedAtStart);
    if (pressed.evaluate().isEmpty) return;
    List<Press> waiting() => state<PressedAtStartState>(pressed.first).waiting;
    if (waiting().isEmpty) return;
    for (var tries = 0; waiting().isNotEmpty; tries++) {
      if (tries == 80) {
        throw TestFailure("$path never showed ${waiting().first.name}");
      }
      await runStory(duration: const Duration(milliseconds: 100), sleep: sleep);
    }
    await runStory(
      duration: sleep
          ? const Duration(seconds: 1)
          : const Duration(milliseconds: 200),
      frame: sleep
          ? const Duration(milliseconds: 100)
          : const Duration(milliseconds: 200),
      sleep: sleep,
    );
  }

  /// Lets a story run for [duration] of test time, one [frame] at a time.
  ///
  /// Stories hold endless animations (loading indicators, shimmers), so this
  /// never waits for them to settle.
  Future<void> runStory({
    Duration duration = const Duration(seconds: 1),
    Duration frame = const Duration(milliseconds: 100),
    bool sleep = true,
  }) async {
    if (sleep) {
      // The engine reads pictures outside of the test's time, in several steps
      // that a wait of nothing at all can miss.
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    for (var waited = Duration.zero; waited < duration; waited += frame) {
      await pump(frame);
    }
  }

  /// Scrolls [target] into view, taps it and lets the story run.
  Future<void> tapInStory(Finder target) async {
    await ensureVisible(target);
    await tap(target);
    await runStory();
  }

  /// Presses [key], with Shift or the platform's primary modifier (Command on
  /// Apple platforms, Control elsewhere) held when asked, and lets the story
  /// run. Stories hold endless animations, so this never waits for them to
  /// settle the way the panel driver's presses do.
  Future<void> pressInStory(
    LogicalKeyboardKey key, {
    bool shift = false,
    bool primary = false,
  }) async {
    final modifiers = [
      if (shift) LogicalKeyboardKey.shiftLeft,
      if (primary)
        switch (defaultTargetPlatform) {
          TargetPlatform.macOS ||
          TargetPlatform.iOS => LogicalKeyboardKey.metaLeft,
          _ => LogicalKeyboardKey.controlLeft,
        },
    ];
    for (final modifier in modifiers) {
      await sendKeyDownEvent(modifier);
    }
    await sendKeyEvent(key);
    for (final modifier in modifiers.reversed) {
      await sendKeyUpEvent(modifier);
    }
    await runStory();
  }

  /// Picks up the item [item] of [panel], moves it past the drag threshold
  /// onto the item [onto] and lets the story run; the drag stays held, so
  /// the test drops or cancels it.
  Future<TestGesture> holdDrag(
    PanelDriver panel,
    String item, {
    required String onto,
  }) async {
    final gesture = await startGesture(panel.item(item).rect.center);
    await gesture.moveBy(const Offset(25, 0));
    await pump();
    await gesture.moveTo(panel.item(onto).rect.center);
    await runStory();
    return gesture;
  }

  /// The knobs the shown story registered, by label.
  Map<String, Knob> get storyKnobs =>
      WidgetbookState.of(element(find.byKey(_storyKey))).knobs;
}

/// Loads the fonts the catalog bundles, so text measures as it does in the
/// catalog and an overflow shows as it would there, not in the test font's
/// square glyphs.
Future<void> loadStoryFonts() async {
  final manifest = jsonDecode(
    await rootBundle.loadString("FontManifest.json"),
  ) as List<Object?>;
  for (final family in manifest.cast<Map<String, Object?>>()) {
    final loader = FontLoader(family["family"]! as String);
    for (final font in (family["fonts"]! as List<Object?>).cast<Map>()) {
      loader.addFont(rootBundle.load(font["asset"]! as String));
    }
    await loader.load();
  }
}

/// The knob values to render besides the initial ones: each other option of
/// each choice knob alone, with the other knobs left at their initial values.
/// Full runs also render each other option in every other window of a story
/// with a Window knob, since the panel lays its states out differently there.
List<Map<String, String>> storyVariants(Iterable<Knob> knobs) {
  final others = [
    for (final knob in knobs)
      for (final field in knob.fields)
        for (final option in _otherOptions(field)) (field.name, option),
  ];
  final windows = Cases.now == Cases.full
      ? others.where((other) => other.$1 == "Window")
      : const <(String, String)>[];
  return [
    for (final (name, option) in others) {name: option},
    for (final (window, size) in windows)
      for (final (name, option) in others)
        if (name != window) {window: size, name: option},
  ];
}

/// The knobs whose options are data, such as every type that is published or
/// every command there is. Those of any other knob are states somebody wrote
/// down for the story, and always show.
const _dataKnobs = {"Opens", "Command"};

/// The option labels of a choice field besides the one it starts with, or none
/// for free input. A short run takes some of the data.
List<String> _otherOptions(Field<dynamic> field) {
  // The fields are generic over the knob's value type; reading them as
  // dynamic avoids a label builder typed for one value type.
  final dynamic choice = field;
  final (all, initial) = switch (field) {
    ObjectDropdownField() || ObjectSegmentedField() => (
      [
        for (final Object? value in choice.values as List)
          choice.labelBuilder(value) as String,
      ],
      choice.labelBuilder(choice.initialValue) as String,
    ),
    BooleanField() => (const ["true", "false"], "${field.initialValue}"),
    _ => (const <String>[], ""),
  };
  final others = [
    for (final option in all)
      if (option != initial) option,
  ];
  return _dataKnobs.contains(field.name)
      ? Cases.now.of(others, short: 8)
      : others;
}
