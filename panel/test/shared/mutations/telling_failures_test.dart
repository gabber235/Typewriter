import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  /// Shows a button that waits for the answer, and starts it.
  Future<({PanelDriver panel, Completer<void> answer, NavigatorState pages})>
  press(WidgetTester tester, {bool placeStays = true}) async {
    final answer = Completer<void>();
    final pages = GlobalKey<NavigatorState>();
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Navigator(
          key: pages,
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => Center(
              child: Builder(
                builder: (context) => Button(
                  label: "Send",
                  onPressed: () => tellingFailures(
                    context,
                    (_) => answer.future,
                    unsure: "Look whether it arrived.",
                    placeStays: placeStays,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text("Send"));
    await tester.pump();
    return (panel: panel, answer: answer, pages: pages.currentState!);
  }

  List<String> notices(PanelDriver panel) => [
    for (final notice in panel.world.container.read(noticesProvider))
      notice.message,
  ];

  PageRoute<void> page(Widget child) =>
      PageRouteBuilder(pageBuilder: (_, _, _) => child);

  testWidgets("the button that started it tells it, and no notice does", (
    tester,
  ) async {
    final (:panel, :answer, pages: _) = await press(tester);

    answer.completeError(const ToldFailure("Somebody took this name."));
    await panel.settle();

    expect(find.text("Somebody took this name."), findsOne);
    expect(notices(panel), isEmpty);
  });

  testWidgets("without an answer it says how to be sure", (tester) async {
    final (:panel, :answer, pages: _) = await press(tester);

    answer.completeError(Exception("connection reset"));
    await panel.settle();

    expect(find.text("Look whether it arrived."), findsOne);
    expect(notices(panel), isEmpty);
  });

  testWidgets("a notice tells it once the button is gone", (tester) async {
    final (:panel, :answer, :pages) = await press(tester);
    unawaited(pages.pushReplacement(page(const SizedBox.expand())));
    await panel.settle();

    answer.completeError(Exception("connection reset"));
    await panel.settle();

    expect(notices(panel), ["Look whether it arrived."]);
  });

  testWidgets("a notice tells it while another page covers the button", (
    tester,
  ) async {
    final (:panel, :answer, :pages) = await press(tester);
    unawaited(pages.push(page(const SizedBox.expand())));
    await panel.settle();

    answer.completeError(Exception("connection reset"));
    await panel.settle();

    expect(notices(panel), ["Look whether it arrived."]);
  });

  testWidgets("a notice tells it while the button slides out", (tester) async {
    final answer = Completer<void>();
    final shows = ValueNotifier(1);
    addTearDown(shows.dispose);
    final panel = await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        ValueListenableBuilder(
          valueListenable: shows,
          builder: (context, page, _) => DrillIn(
            page: page,
            depth: page,
            child: page == 0
                ? const SizedBox.expand()
                : Builder(
                    builder: (context) => Button(
                      label: "Send",
                      onPressed: () => tellingFailures(
                        context,
                        (_) => answer.future,
                        unsure: "Look whether it arrived.",
                      ),
                    ),
                  ),
          ),
        ),
      ),
      motion: true,
    );
    await tester.tap(find.text("Send"));
    await tester.pump();

    shows.value = 0;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(Button), findsOne, reason: "it is still on its way");
    answer.completeError(Exception("connection reset"));
    await tester.pump();

    expect(notices(panel), ["Look whether it arrived."]);
    await panel.settle();
  });

  testWidgets("a notice tells it for a button that leaves with its press", (
    tester,
  ) async {
    final (:panel, :answer, pages: _) = await press(tester, placeStays: false);

    answer.completeError(Exception("connection reset"));
    await panel.settle();

    expect(notices(panel), ["Look whether it arrived."]);
  });
}
