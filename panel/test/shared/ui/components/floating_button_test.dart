import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  // The user hears it together with the label of the button.
  Finder progress() => find.bySemanticsLabel(RegExp("In progress"));

  testWidgets("a running action shows progress until it finishes", (
    tester,
  ) async {
    final completer = Completer<void>();
    var finished = false;
    final panel = await tester.showComponent(
      FloatingButton(
        icon: const Icon(Icons.add),
        label: "New book",
        onPressed: () async {
          await completer.future;
          finished = true;
        },
        child: const SizedBox.expand(child: Center(child: Text("Content"))),
      ),
    );
    expect(progress(), findsNothing);

    await tester.tap(find.byIcon(Icons.add));

    await panel.eventually(() {
      expect(progress(), findsOneWidget);
      expect(find.byIcon(Icons.add), findsNothing);
      expect(panel.shows("Content"), isTrue);
    });

    completer.complete();
    await panel.eventually(() {
      expect(finished, isTrue);
      expect(progress(), findsNothing);
      expect(find.byIcon(Icons.add), findsOneWidget);
    });
  });

  testWidgets("a failed action reports its error, then can be tried again", (
    tester,
  ) async {
    var runs = 0;
    final panel = await tester.showComponent(
      FloatingButton(
        icon: const Icon(Icons.add),
        label: "New book",
        onPressed: () {
          runs++;
          throw Exception("Boom");
        },
        child: const SizedBox.expand(child: Center(child: Text("Content"))),
      ),
    );

    Color? background() => tester
        .widget<FloatingActionButton>(find.byType(FloatingActionButton))
        .backgroundColor;
    final normal = background();

    await tester.tap(find.text("New book"));
    await panel.eventually(() {
      expect(find.textContaining("Boom"), findsOneWidget);
      expect(background(), isNot(normal));
    });

    await tester.pump(const Duration(seconds: 3));
    await panel.settle();
    expect(background(), normal);

    // The message covers the button until it leaves.
    await tester.pump(const Duration(seconds: 10));
    await panel.settle();
    await tester.tap(find.text("New book"));
    await panel.settle();
    expect(runs, 2);
  });

  testWidgets("a focus ring shows where the keyboard is", (tester) async {
    final panel = await tester.showComponent(
      FloatingButton(
        icon: const Icon(Icons.add),
        label: "New book",
        onPressed: () {},
        child: const SizedBox.expand(),
      ),
    );
    BorderSide ring() =>
        (tester
                    .widget<FloatingActionButton>(
                      find.byType(FloatingActionButton),
                    )
                    .shape!
                as OutlinedBorder)
            .side;
    expect(ring(), BorderSide.none);

    await panel.press(LogicalKeyboardKey.tab);

    expect(ring().width, greaterThan(0));
    expect(ring().color.a, 1);
  });
}
