import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/authoring/realm_world.dart";
import "package:typewriter_testkit/src/core/stage.dart";
import "package:typewriter_testkit/src/core/test_world.dart";
import "package:typewriter_testkit/src/core/world.dart";
import "package:typewriter_testkit/src/doubles/realm.dart";
import "package:typewriter_testkit/src/drivers/component_driver.dart";
import "package:typewriter_testkit/src/drivers/finders.dart";
import "package:typewriter_testkit/src/support/portable_operations.dart";
import "package:typewriter_testkit/src/traits/authoring/realm.dart";

/// A link control and the link target chooser it opens: the author opens
/// the chooser, picks a target resource with the counterpart it should get,
/// and saves the edit to the Realm.
final class LinkChooserDriver extends ComponentDriver {
  LinkChooserDriver._(super.tester, this.world, this.binding);

  /// The world serving the Realm the link is edited in.
  final World world;

  /// The open editing of the resource holding the link.
  final RealmEditingBinding binding;

  /// Serves [document] in a Realm, opens editing of the resource holding
  /// [source] and shows the link control of [source], [readOnly] or not,
  /// preparing new counterparts through [prepareValue]. The control's link
  /// field builder is [linkFieldBuilder] when given.
  static Future<LinkChooserDriver> show(
    WidgetTester tester,
    AuthoringDocument document, {
    required skir.ValueLocation source,
    Future<skir.PreparedValue> Function(skir.ValuePreparationRequest)?
    prepareValue,
    Widget Function(BuildContext, skir.ValueLocation, Widget)? linkFieldBuilder,
    bool readOnly = false,
  }) async {
    // An edited document names no saved state, while the Realm's reply does.
    final saved = document.copyWith(
      confirmedObservation:
          document.confirmedObservation ??
          skir.AuthoringObservationId(value: "fixture:saved"),
    );
    final world = testWorld(adaServing(saved));
    tester.view
      ..physicalSize = world.window
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      PanelStage.world(world, at: const PanelLocation.component(SizedBox())),
    );
    final opening = world.openRealmEditing();
    await tester.pumpAndSettle();
    final binding = (await opening).form(source.resource);
    final root = skir.ExpressionBindingId(value: "configured_value");
    final budget = skir.EvaluationBudget(
      maxSteps: 100,
      maxCollectionItems: 100,
    );
    final host = AuthoredPresentationHost(
      resource: source.resource,
      source: binding.document,
      material: skir.PresentationMaterial.defaultInstance,
      role: skir.PresentationRole.workspace,
      budget: budget,
      capabilities: const PortablePresentationCapabilities(),
      prepareValue: prepareValue,
      readCollection: world.requireRealm.commands.readCollection,
      edit: binding,
    );
    addTearDown(host.dispose);
    await tester.pumpWidget(
      PanelStage.world(
        world,
        at: PanelLocation.component(
          Scaffold(
            body: PortableResourcesInteractionScope(
              itemBuilder: (context, view, member, child) => child,
              layoutBuilder: (context, view, child) => child,
              linkFieldBuilder: linkFieldBuilder,
              child: PortablePresentationNodeRenderer(
                node: skir.PresentationNode(
                  nodeId: "link",
                  properties: skir.PresentationProperties.defaultInstance,
                  element: skir.PresentationElement.wrapLinkInput(
                    skir.LinkControl(
                      control: skir.BoundControl(
                        binding: skir.BindingRef(
                          bindingId: root,
                          path: source.path,
                        ),
                        label: null,
                        description: null,
                        prefix: null,
                        semanticLabel: null,
                      ),
                      allowReorder: false,
                      candidatePolicy: null,
                      rejectionDisplay: skir.LinkRejectionDisplay.disabled,
                      sourceId: null,
                      appearance: null,
                      content: null,
                      inputAppearance: null,
                      inputContent: null,
                      popup: null,
                    ),
                  ),
                  header: null,
                ),
                scope: PortablePresentationScope(
                  operations: testPortableOperations(),
                  bindings: {
                    root: PortableExpressionBinding(
                      value: skir.DataValue.createRecord(
                        fields: document.resource(source.resource)!.fields,
                      ),
                      location: skir.ValueLocation(
                        resource: source.resource,
                        path: skir.ValuePath(segments: const []),
                      ),
                    ),
                  },
                  budget: budget,
                  catalog: document.catalog,
                  host: host,
                  readOnly: readOnly,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return LinkChooserDriver._(tester, world, binding);
  }

  /// The Realm the link is edited in.
  FakeRealm get realm => world.requireRealm;

  /// Opens the chooser through the control's button [tooltip].
  Future<void> open({String tooltip = "Choose linked resource"}) async {
    await tester.tap(find.tooltip(tooltip));
    await tester.pumpAndSettle();
  }

  /// Closes the open chooser without choosing.
  Future<void> close() async {
    await tester.tap(find.tooltip("Close"));
    await tester.pumpAndSettle();
  }

  /// The chooser row that links [target] with the counterpart [choice],
  /// found by what it announces.
  Finder choice(skir.ResourceId target, String choice) => find.bySemanticsLabel(
    RegExp("^${RegExp.escape(target.value)}: ${RegExp.escape(choice)}"),
  );

  /// Chooses [target] with the counterpart [counterpart].
  Future<void> choose(skir.ResourceId target, String counterpart) async {
    await tester.tap(choice(target, counterpart));
    await tester.pumpAndSettle();
  }

  /// Where each range the open chooser read started.
  List<int> get rangesRead => [
    for (final read in realm.collectionReads) read.range.from,
  ];

  /// Whether the first row of [first] stands above the first of [second].
  bool isAbove(skir.ResourceId first, skir.ResourceId second) =>
      tester.getTopLeft(choice(first, "").first).dy <
      tester.getTopLeft(choice(second, "").first).dy;

  /// Asks for the order the chooser holds back, through its notice.
  Future<void> showNewOrder() async {
    await tester.tap(
      find.descendant(
        of: find.byType(SearchNewOrderNotice),
        matching: find.text(searchNewOrderLabel),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Scrolls the chooser down, or [up], until it shows the row that links
  /// [target] with the counterpart [counterpart]; fails once dragging moves
  /// nothing any more.
  Future<void> scrollTo(
    skir.ResourceId target,
    String counterpart, {
    bool up = false,
  }) async {
    final results = find.byType(SearchTreeResults);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: results, matching: find.byType(Scrollable)).first,
        )
        .position;
    final row = choice(target, counterpart).hitTestable();
    while (row.evaluate().isEmpty) {
      final before = position.pixels;
      await tester.drag(results, Offset(0, up ? 400 : -400));
      await tester.pumpAndSettle();
      if (position.pixels == before) {
        throw TestFailure("Scrolling never reached ${target.value}");
      }
    }
  }

  /// Selects the row that links [target] with [counterpart] by keyboard,
  /// without choosing it.
  Future<void> select(skir.ResourceId target, String counterpart) async {
    Focus.of(tester.element(choice(target, counterpart))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
  }

  /// Whether the row that links [target] with [counterpart] shows as selected.
  bool isSelected(skir.ResourceId target, String counterpart) {
    var selected = false;
    // The card inside the announced row tells whether it is selected.
    bool visit(SemanticsNode node) {
      selected |=
          node.getSemanticsData().flagsCollection.isSelected == Tristate.isTrue;
      node.visitChildren(visit);
      return true;
    }

    visit(tester.getSemantics(choice(target, counterpart)));
    return selected;
  }

  /// Saves the edit and returns the Realm's saved document.
  Future<AuthoringDocument> save() async {
    final saving = binding.save();
    await tester.pumpAndSettle();
    await saving;
    await tester.pump();
    return world.requireRealm.document;
  }
}
