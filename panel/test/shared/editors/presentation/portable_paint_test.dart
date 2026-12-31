import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// The stack around the authored cover text, not one the test app adds.
final coverStack = find
    .ancestor(of: find.text("Cover"), matching: find.byType(Stack))
    .first;

/// The surface the authored container paints around the cover text.
final _surface = find
    .ancestor(of: find.text("Cover"), matching: find.byType(SurfaceContainer))
    .first;

/// The nearest transform above the authored cover text.
final coverTransform = find
    .ancestor(of: find.text("Cover"), matching: find.byType(Transform))
    .first;

void main() {
  late PortablePresentationScope scope;
  setUp(() {
    scope = unboundPresentationScope();
  });

  final selected = skir.PresentationStateMatch(
    required_: [skir.PresentationInteractionState.selected],
    excluded: const [],
  );
  final hovered = skir.PresentationStateMatch(
    required_: [skir.PresentationInteractionState.hovered],
    excluded: const [],
  );
  final selectMotion = skir.PresentationTransitionPolicy(
    rules: [
      skir.PresentationStateTransitionRule(
        match: selected,
        transition: skir.PresentationTransition(
          milliseconds: 750,
          curve: skir.PresentationCurve.wrapElasticOut(0.9),
          delayMilliseconds: 0,
        ),
      ),
    ],
    fallback: skir.PresentationTransition(
      milliseconds: 300,
      curve: skir.PresentationCurve.emphasized,
      delayMilliseconds: 0,
    ),
  );
  final label = presentationText("label", textLiteral("Cover"));

  testWidgets(
    "positioned stack children follow state and animate with the entered state's transition",
    (tester) async {
      final root = presentationNode(
        "stack",
        skir.PresentationElement.wrapChildren(
          skir.ChildrenElement.createStack(
            alignment: skir.PresentationAlignment.center,
            children: [
              skir.StackChild.wrapFlow(label),
              skir.StackChild.createPositioned(
                child: presentationText("spine", textLiteral("Spine")),
                top: stateNumber(10, match: selected, value: 15),
                start: null,
                end: stateNumber(0, match: selected, value: 14),
                bottom: stateNumber(10, match: selected, value: 15),
                width: presentationNumber(30),
                height: null,
                transition: selectMotion,
              ),
            ],
          ),
        ),
      );
      final interact = await tester.showInteractiveNode(
        root,
        scope: scope,
        motion: true,
      );
      // Where the spine sits inside the authored stack: its distance to the
      // stack's top and end edges.
      (double, double) inset() {
        final spine = tester.getRect(find.text("Spine"));
        final stack = tester.getRect(coverStack);
        return (spine.top - stack.top, stack.right - spine.right);
      }

      // The flow child sits at the center of the stack.
      expect(
        tester.getCenter(find.text("Cover")),
        offsetMoreOrLessEquals(tester.getCenter(coverStack)),
      );
      expect(inset(), (10, 0));
      expect(tester.getSize(find.text("Spine")).width, 30);

      // Entering the selected state moves with its own elastic transition:
      // 750 ms that overshoots the target before settling.
      interact(const PresentationInteraction(selected: true));
      await tester.pump();
      var overshoot = false;
      for (var elapsed = 0; elapsed < 750; elapsed += 25) {
        await tester.pump(const Duration(milliseconds: 25));
        if (inset().$1 > 15.01) overshoot = true;
      }
      expect(overshoot, isTrue);
      await tester.pumpAndSettle();
      expect(inset().$1, closeTo(15, 0.01));
      expect(inset().$2, closeTo(14, 0.01));

      // Leaving it uses the 300 ms fallback, which lands without overshoot.
      interact(const PresentationInteraction());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final halfway = inset().$1;
      expect(halfway, inExclusiveRange(10, 15));
      await tester.pump(const Duration(milliseconds: 160));
      expect(inset().$1, closeTo(10, 0.01));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets("what is interrupted goes on from where it is", (tester) async {
    skir.PresentationTransitionPolicy motion() =>
        skir.PresentationTransitionPolicy(
          rules: [
            skir.PresentationStateTransitionRule(
              match: hovered,
              transition: skir.PresentationTransition(
                milliseconds: 300,
                curve: skir.PresentationCurve.linear,
                delayMilliseconds: 200,
              ),
            ),
          ],
          fallback: skir.PresentationTransition(
            milliseconds: 300,
            curve: skir.PresentationCurve.easeOut,
            delayMilliseconds: 0,
          ),
        );
    final interact = await tester.showInteractiveNode(
      presentationNode(
        "transform",
        skir.PresentationElement.createTransform(
          child: presentationNode(
            "stack",
            skir.PresentationElement.wrapChildren(
              skir.ChildrenElement.createStack(
                alignment: null,
                children: [
                  skir.StackChild.wrapFlow(label),
                  skir.StackChild.createPositioned(
                    child: presentationText("spine", textLiteral("Spine")),
                    top: stateNumber(0, match: hovered, value: 80),
                    start: null,
                    end: null,
                    bottom: null,
                    width: null,
                    height: null,
                    transition: motion(),
                  ),
                ],
              ),
            ),
          ),
          origin: skir.PresentationAlignment.topStart,
          perspective: 0,
          scale: null,
          rotateX: null,
          rotateY: null,
          rotateZ: null,
          translateX: stateNumber(0, match: hovered, value: 100),
          translateY: null,
          transition: motion(),
        ),
      ),
      scope: scope,
      motion: true,
    );
    (double, double) at() => (
      tester.getTopLeft(find.text("Cover")).dx,
      tester.getTopLeft(find.text("Spine")).dy,
    );
    final (x, y) = at();

    interact(const PresentationInteraction(hovered: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    interact(const PresentationInteraction());
    await tester.pump(const Duration(milliseconds: 50));
    expect(at(), (x, y), reason: "it has not begun yet");
    await tester.pump(const Duration(milliseconds: 50));
    expect(at(), (x, y), reason: "it has not begun yet");
    await tester.pumpAndSettle();

    interact(const PresentationInteraction(hovered: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final (acrossThen, downThen) = at();
    expect(acrossThen, closeTo(x + 50, 0.5));
    interact(const PresentationInteraction());
    await tester.pump();
    expect(at().$1, closeTo(acrossThen, 0.5));
    expect(at().$2, closeTo(downThen, 0.5));
    await tester.pumpAndSettle();
    expect(at(), (x, y));
  });

  testWidgets("an overconstrained positioned child shows a diagnostic", (
    tester,
  ) async {
    final root = presentationNode(
      "stack",
      skir.PresentationElement.wrapChildren(
        skir.ChildrenElement.createStack(
          alignment: null,
          children: [
            skir.StackChild.wrapFlow(label),
            skir.StackChild.createPositioned(
              child: presentationText("edge", textLiteral("Edge")),
              top: null,
              start: presentationNumber(0),
              end: presentationNumber(0),
              bottom: null,
              width: presentationNumber(10),
              height: null,
              transition: null,
            ),
          ],
        ),
      ),
    );
    await tester.showInteractiveNode(root, scope: scope);
    expect(
      find.text("A positioned child declares at most two bounds per axis"),
      findsOneWidget,
    );
    expect(find.text("Edge"), findsNothing);
  });

  testWidgets("a size layout keeps its exact size inside a looser parent", (
    tester,
  ) async {
    final root = presentationNode(
      "align",
      skir.PresentationElement.createAlign(
        alignment: skir.PresentationAlignment.center,
        child: presentationNode(
          "size",
          skir.PresentationElement.createSize(
            child: presentationNode(
              "surface",
              skir.PresentationElement.createContainer(
                shape: skir.PresentationContainerShape.rounded,
                child: label,
                border: null,
                backgroundColor: skir.PresentationColor.wrapValue(
                  const Color(0xff3f51b5).portableExpression,
                ),
                radius: skir.PresentationRadius.large,
                foregroundColor: null,
                transition: null,
                shadows: const [],
              ),
            ),
            width: numberLiteral(175),
            height: numberLiteral(230),
            minimumWidth: null,
            maximumWidth: null,
            minimumHeight: null,
            maximumHeight: null,
          ),
        ),
      ),
    );
    await tester.showInteractiveNode(
      root,
      scope: scope,
      size: const Size(240, 333),
    );
    expect(tester.getSize(_surface), const Size(175, 230));
  });

  testWidgets("a container paints its authored shadow", (tester) async {
    final root = presentationNode(
      "surface",
      skir.PresentationElement.createContainer(
        shape: skir.PresentationContainerShape.rounded,
        child: label,
        border: null,
        backgroundColor: null,
        radius: skir.PresentationRadius.large,
        foregroundColor: null,
        transition: null,
        shadows: [
          skir.PresentationShadow(
            color: skir.PresentationColor.wrapValue(
              const Color(0x66000000).portableExpression,
            ),
            blur: 8,
            spread: 1,
            offsetX: 0,
            offsetY: 2,
          ),
        ],
      ),
    );
    await tester.showInteractiveNode(root, scope: scope);
    // A shadow has no semantics; the painted decoration is what the user
    // sees.
    final decoration = tester.widget<SurfaceContainer>(_surface).decoration;
    final shadow = (decoration as BoxDecoration).boxShadow!.single;
    expect(shadow.color, const Color(0x66000000));
    expect(
      [shadow.blurRadius, shadow.spreadRadius, shadow.offset.dy],
      [8, 1, 2],
    );
  });

  testWidgets("a sheet has no lower right corner, where it is folded over", (
    tester,
  ) async {
    await tester.showInteractiveNode(
      presentationNode(
        "sheet",
        skir.PresentationElement.createContainer(
          shape: skir.PresentationContainerShape.sheet,
          child: label,
          border: null,
          backgroundColor: null,
          radius: skir.PresentationRadius.none,
          foregroundColor: null,
          transition: null,
          shadows: const [],
        ),
      ),
      scope: scope,
    );

    final sheet = tester.widget<ClipPath>(
      find.ancestor(of: _surface, matching: find.byType(ClipPath)).first,
    );
    const size = Size(200, 100);
    final shape = sheet.clipper!.getClip(size);
    expect(shape.contains(const Offset(197, 97)), isFalse);
    expect(shape.contains(const Offset(3, 97)), isTrue);
    expect(shape.contains(const Offset(197, 3)), isTrue);
  });

  testWidgets("words longer than their sheet stop at its edge", (tester) async {
    final words = [for (var line = 0; line < 40; line++) "line $line"];
    await tester.showComponent(
      Center(
        child: SizedBox(
          width: 200,
          height: 120,
          child: PortablePresentationNodeRenderer(
            node: presentationNode(
              "sheet",
              skir.PresentationElement.createContainer(
                shape: skir.PresentationContainerShape.sheet,
                child: presentationNode(
                  "words",
                  skir.PresentationElement.wrapMarkdown(
                    (skir.TextContent.mutable()
                          ..value = textLiteral(words.join("\n\n")))
                        .toFrozen(),
                  ),
                ),
                border: null,
                backgroundColor: null,
                radius: skir.PresentationRadius.none,
                foregroundColor: null,
                transition: null,
                shadows: const [],
              ),
            ),
            scope: scope,
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text("line 0").hitTestable(), findsOneWidget);
    expect(find.text("line 39").hitTestable(), findsNothing);
  });

  testWidgets(
    "a transform paints state driven values without moving the hit region",
    (tester) async {
      var taps = 0;
      final root = presentationNode(
        "transform",
        skir.PresentationElement.createTransform(
          child: label,
          origin: skir.PresentationAlignment.centerStart,
          perspective: 0.002,
          scale: skir.PresentationNumber.createStates(
            rules: [
              skir.PresentationStateNumberRule(
                match: hovered,
                value: numberLiteral(2),
              ),
            ],
            fallback: numberLiteral(1),
          ),
          rotateX: null,
          rotateY: stateNumber(0, match: selected, value: 0.05),
          rotateZ: null,
          translateX: skir.PresentationNumber.createStates(
            rules: [
              skir.PresentationStateNumberRule(
                match: hovered,
                value: numberLiteral(500),
              ),
            ],
            fallback: numberLiteral(0),
          ),
          translateY: null,
          transition: selectMotion,
        ),
      );
      var interaction = const PresentationInteraction();
      late StateSetter update;
      await tester.showComponent(
        Center(
          child: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: PresentationInteractionScope(
                  value: interaction,
                  child: PortablePresentationNodeRenderer(
                    node: root,
                    scope: scope,
                  ),
                ),
              );
            },
          ),
        ),
        motion: true,
      );
      Matrix4 matrix() => tester.widget<Transform>(coverTransform).transform;
      expect(matrix().getMaxScaleOnAxis(), closeTo(1, 0.0001));
      final bounds = tester.getRect(find.byType(GestureDetector).last);

      update(() => interaction = const PresentationInteraction(hovered: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      final halfway = matrix().getMaxScaleOnAxis();
      expect(halfway, greaterThan(1));
      expect(halfway, lessThan(2));
      await tester.pumpAndSettle();
      expect(matrix().getMaxScaleOnAxis(), closeTo(2, 0.0001));
      expect(matrix().getTranslation().x, closeTo(500, 0.0001));
      expect(
        tester.widget<Transform>(coverTransform).transformHitTests,
        isFalse,
      );
      expect(tester.getRect(find.byType(GestureDetector).last), bounds);
      await tester.tapAt(bounds.center);
      expect(taps, 1);

      update(() => interaction = const PresentationInteraction(selected: true));
      await tester.pumpAndSettle();
      expect(matrix().getMaxScaleOnAxis(), greaterThan(0.99));
      expect(matrix().entry(3, 2), closeTo(0.002, 0.0001));
      expect(tester.takeException(), isNull);
    },
  );

  group("paint colors", () {
    final accent = skir.PresentationColor.wrapValue(
      const Color(0xff3f51b5).portableExpression,
    );
    final light = PresentationValueEnvironment(
      theme: ThemeData(brightness: Brightness.light),
      appearance: SurfaceAppearance(
        color: Colors.black,
        foreground: Colors.white,
        secondaryForeground: Colors.grey,
      ),
      interaction: const PresentationInteraction(),
    );
    final dark = PresentationValueEnvironment(
      theme: ThemeData(brightness: Brightness.dark),
      appearance: SurfaceAppearance(
        color: Colors.black,
        foreground: Colors.white,
        secondaryForeground: Colors.grey,
      ),
      interaction: const PresentationInteraction(),
    );

    test("adjusted colors move lightness and chroma in OkLch", () {
      final colors = light;
      double lightness(Color color) => color.toOkLch().l;
      double chroma(Color color) => color.toOkLch().c;
      final source = colors.resolve(accent, scope);
      final lighter = colors.resolve(
        skir.PresentationColor.createAdjusted(
          source: accent,
          lightness: 0.5,
          chroma: 0,
        ),
        scope,
      );
      final darker = colors.resolve(
        skir.PresentationColor.createAdjusted(
          source: accent,
          lightness: -0.5,
          chroma: -0.5,
        ),
        scope,
      );
      expect(lightness(lighter), greaterThan(lightness(source)));
      expect(lightness(darker), lessThan(lightness(source)));
      expect(chroma(darker), lessThan(chroma(source)));
      expect(
        () => colors.resolve(
          skir.PresentationColor.createAdjusted(
            source: accent,
            lightness: 2,
            chroma: 0,
          ),
          scope,
        ),
        throwsA(isA<PresentationValueFailure>()),
      );
    });

    test("brightness colors follow the editor theme", () {
      final color = skir.PresentationColor.createBrightness(
        light: skir.PresentationColor.wrapValue(
          Colors.white.portableExpression,
        ),
        dark: skir.PresentationColor.wrapValue(Colors.black.portableExpression),
      );
      expect(light.resolve(color, scope).toARGB32(), Colors.white.toARGB32());
      expect(dark.resolve(color, scope).toARGB32(), Colors.black.toARGB32());
    });

    test("a motion that waits stands still at first", () {
      final motion = light.motion(
        skir.PresentationTransitionPolicy(
          rules: const [],
          fallback: skir.PresentationTransition(
            milliseconds: 300,
            curve: skir.PresentationCurve.linear,
            delayMilliseconds: 100,
          ),
        ),
        scope,
      );
      expect(motion.duration, const Duration(milliseconds: 400));
      expect(motion.curve.transform(0.25), 0);
      expect(motion.curve.transform(0.625), closeTo(0.5, 0.001));
      expect(motion.curve.transform(1), 1);
    });

    test("numbers and motions use the first matching state rule", () {
      final idle = light;
      final picked = idle.copyWith(
        interaction: const PresentationInteraction(selected: true),
      );
      final value = stateNumber(1, match: selected, value: 0.9);
      expect(idle.number(value, scope), 1);
      expect(picked.number(value, scope), 0.9);
      expect(
        idle.motion(selectMotion, scope).duration,
        const Duration(milliseconds: 300),
      );
      expect(
        picked.motion(selectMotion, scope).duration,
        const Duration(milliseconds: 750),
      );
      expect(idle.motion(null, scope), PresentationMotion.immediate);
      expect(
        () => idle.number(
          skir.PresentationNumber.wrapValue(textLiteral("wide")),
          scope,
        ),
        throwsA(isA<PresentationValueFailure>()),
      );
    });
  });
}
