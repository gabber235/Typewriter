import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/src/core/offline_network.dart";
import "package:typewriter_testkit/src/core/reduce_motion.dart";
import "package:typewriter_testkit/src/core/stage.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";
import "package:typewriter_testkit/src/drivers/panel_driver.dart";
import "package:typewriter_testkit/src/traits/character.dart";

/// Starts the panel in a widget test.
extension PumpPanel on WidgetTester {
  /// Pumps the real panel (router, guards, theme, shortcuts) over a world
  /// built from [traits], opened [at] a location or at the world's home.
  ///
  /// The world renders in the window its traits chose, never reaches the
  /// network (see [keepOffline]) and is disposed with the test. Returns once
  /// the panel finished its first navigation, or right after its first frame
  /// without [settle], for a test about what the panel shows while it starts.
  ///
  /// Animations stay reduced by default so settling takes only a few frames;
  /// pass [motion] as true when a test proves how something moves.
  ///
  /// The typewriter character never stops moving, so nothing it is on would
  /// ever settle. It keeps its place but stays away, unless [traits] hold
  /// [livelyCharacter].
  Future<PanelDriver> pumpPanel(
    List<Trait> traits, {
    PanelLocation? at,
    bool settle = true,
    bool motion = false,
  }) async {
    final world = World.build([
      if (traits.every((trait) => trait.slot != Slot.character)) awayCharacter,
      ...traits,
    ]);
    keepOffline();
    if (motion) {
      platformDispatcher.clearAccessibilityFeaturesTestValue();
    } else {
      reduceMotion();
    }
    view
      ..physicalSize = world.window
      ..devicePixelRatio = 1;
    addTearDown(view.reset);
    addTearDown(world.dispose);
    await pumpWidget(PanelStage.world(world, at: at));
    final panel = PanelDriver(this, world);
    if (settle) await panel.settle();
    return panel;
  }
}
