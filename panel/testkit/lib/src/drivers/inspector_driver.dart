import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/pump_panel.dart";
import "package:typewriter_testkit/src/core/stage.dart";
import "package:typewriter_testkit/src/drivers/component_driver.dart";
import "package:typewriter_testkit/src/drivers/panel_driver.dart";
import "package:typewriter_testkit/src/drivers/semantics.dart";
import "package:typewriter_testkit/src/drivers/shared/holding.dart";

/// The inspector: the selected resources' fields and operations.
final class InspectorDriver extends ComponentDriver {
  InspectorDriver(super.tester);

  /// The inspector panes on screen that have room to show something.
  List<Rect> get panes => [
    for (final pane in semanticsLabeled(InspectorScaffold.semanticsLabel))
      if (pane.screenRect case final rect when !rect.isEmpty) rect,
  ];

  /// Where the one open inspector pane is on screen.
  Rect get rect => switch (panes) {
    [final pane] => pane,
    final panes => throw TestFailure(
      "Expected one open inspector, found ${panes.length}",
    ),
  };

  /// Drags the open inspector by [offset] from its top edge, the way a
  /// phone user pulls its sheet up.
  Future<void> pull(Offset offset) async {
    final pane = rect;
    await tester.dragFrom(pane.topCenter + const Offset(0, 8), offset);
    await settle();
  }

  /// The heading [text] the inspector shows, such as the title of the
  /// selected item.
  Finder heading(String text) => find.text(text, findRichText: true);

  /// Expects the heading [text] to lie whole inside the open inspector and
  /// nothing to have overflowed.
  void expectHeadingInside(String text) {
    final pane = rect;
    final shown = tester.getRect(heading(text));
    expect(pane.contains(shown.topLeft), isTrue, reason: "$shown in $pane");
    expect(pane.contains(shown.bottomRight - const Offset(1, 1)), isTrue);
    expect(tester.takeException(), isNull);
  }

  /// Moves keyboard focus into the inspector by clicking its heading [text].
  Future<void> focusHeading(String text) => tapOn(heading(text));

  /// Whether an inspector pane is open.
  bool get isOpen => panes.isNotEmpty;

  /// The texts the open inspector shows, in reading order.
  List<String> get texts => [
    for (final node in semanticsLabeled(
      InspectorScaffold.semanticsLabel,
    ).expand((pane) => pane.descendants))
      if (node.spoken.isNotEmpty) node.spoken,
  ];

  /// The buttons of what can be done with the selection.
  List<SemanticsNode> get _buttons {
    final actions = semanticsLabeled(InspectorOperations.semanticsLabel);
    if (actions.isEmpty) throw TestFailure("The inspector shows no actions");
    return [
      for (final node in actions.last.descendants)
        if (node.isButton) node,
    ];
  }

  SemanticsNode _button(String label) =>
      _buttons.firstWhereOrNull((button) => button.spoken == label) ??
      (throw TestFailure(
        "The inspector offers no operation $label; it offers $operations",
      ));

  /// The operations the inspector offers as buttons, in reading order.
  List<String> get operations => [for (final button in _buttons) button.spoken];

  /// Where each of those buttons is on screen.
  List<Rect> get operationPlaces => [
    for (final button in _buttons) button.screenRect,
  ];

  /// Whether the operation button [label] can be pressed.
  bool isEnabled(String label) => _button(label).isEnabled;

  /// Runs the operation [label], from the menu beside the name when it is not a
  /// button of its own.
  Future<void> run(String label) async {
    if (operations.contains(label)) return _press(label);
    await openMenu();
    await ContextMenuDriver(tester).choose(label);
  }

  /// Opens the menu beside the name and returns the operations in it.
  Future<List<String>> openMenu() async {
    await _press(InspectorOperations.moreLabel);
    return ContextMenuDriver(tester).entries;
  }

  Future<void> _press(String label) async {
    await tester.tapAt(_button(label).screenRect.center);
    await settle();
  }

  /// Holds the operation [label] until it runs, in the menu beside the name when
  /// it is not a button of its own.
  Future<void> holdOperation(String label) async {
    if (operations.contains(label)) {
      return tester.holdAt(_button(label).screenRect.center);
    }
    await openMenu();
    await tester.holdAt(ContextMenuDriver(tester).rectOf(label).center);
  }
}

/// An inspector beside a page on a desktop.
extension PumpDesktopInspector on WidgetTester {
  /// Pumps an [InspectorScaffold] of 1600 by 800 pixels showing [page]
  /// beside the inspector.
  Future<PanelDriver> pumpDesktopInspector({
    Widget page = const SizedBox.expand(),
  }) => pumpPanel(
    const [],
    at: PanelLocation.component(
      SizedBox(width: 1600, height: 800, child: InspectorScaffold(child: page)),
    ),
  );
}
