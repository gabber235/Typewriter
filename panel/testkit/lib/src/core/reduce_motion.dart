import "package:flutter_test/flutter_test.dart";

/// Asking for less motion, as a person does in the settings of their system.
extension ReduceMotion on WidgetTester {
  /// Turns animations off until the test ends. It also lets a test settle
  /// while something shows that turns or shines without end.
  void reduceMotion() {
    platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
}
