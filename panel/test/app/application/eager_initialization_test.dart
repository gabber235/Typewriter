import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _ready = PanelLocation.component(Text("Startup ready"));

const _startupScreen = "Authenticating User";
const _connectionScreen = "Waiting for connection";

const _note = PanelLocation.component(
  SizedBox(
    width: 300,
    child: TextField(decoration: InputDecoration(labelText: "Note")),
  ),
);

/// Reads the panel at exact moments of a wait.
extension on WidgetTester {
  /// Advances to [elapsed] after [start].
  Future<void> pumpTo(DateTime start, int elapsed) => pump(
    start.add(Duration(milliseconds: elapsed)).difference(binding.clock.now()),
  );
}

void main() {
  for (final wait in [0, 200]) {
    testWidgets("a startup of $wait ms never shows the loading screen", (
      tester,
    ) async {
      final start = tester.binding.clock.now();
      final panel = await tester.pumpPanel(
        [signedIn(ada), slowStartup(Duration(milliseconds: wait))],
        at: _ready,
        settle: false,
      );

      for (var elapsed = 0; elapsed <= 600; elapsed += 10) {
        await tester.pumpTo(start, elapsed);
        expect(panel.shows(_startupScreen), isFalse, reason: "$elapsed ms");
        // Every dependency takes the whole wait, so only loading them
        // together is ready this soon.
        if (elapsed > wait + 50) {
          expect(panel.shows("Startup ready"), isTrue, reason: "$elapsed ms");
        }
      }
    });
  }

  testWidgets("a startup of 500 ms shows the loading screen from 300 ms", (
    tester,
  ) async {
    final start = tester.binding.clock.now();
    final panel = await tester.pumpPanel(
      [signedIn(ada), slowStartup(const Duration(milliseconds: 500))],
      at: _ready,
      settle: false,
    );

    await tester.pumpTo(start, 299);
    expect(panel.shows(_startupScreen), isFalse);
    await tester.pumpTo(start, 300);
    expect(panel.shows(_startupScreen), isTrue);
    await tester.pumpTo(start, 499);
    expect(panel.shows(_startupScreen), isTrue);
    await tester.pumpTo(start, 510);
    await tester.pump();
    expect(panel.shows(_startupScreen), isFalse);
    expect(panel.shows("Startup ready"), isTrue);
  });

  testWidgets("the first wait shows the canvas of the chosen theme", (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpPanel(
      [signedIn(ada), startupPending, dark],
      at: _ready,
      settle: false,
    );

    final canvas = buildTheme(Brightness.dark).scaffoldBackgroundColor;
    expect(
      find.byType(PanelStage),
      paints..something(
        (method, arguments) =>
            method == #drawRRect &&
            arguments[0] ==
                RRect.fromRectAndRadius(
                  Offset.zero & desktopWindow,
                  Radius.zero,
                ) &&
            (arguments[1] as Paint).color.toARGB32() == canvas.toARGB32(),
      ),
    );
  });

  for (final (name, reload) in <(String, ProviderOrFamily)>[
    ("telemetry", panelTelemetryProvider),
    ("credentials", sentinelCredentialsProvider),
    ("session", authProvider),
  ]) {
    testWidgets("reloading the $name keeps the page and its typed text", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([
        signedIn(ada),
        slowStartup(const Duration(milliseconds: 500)),
      ], at: _note);
      await tester.pump(const Duration(milliseconds: 600));
      await panel.field("Note").type("draft");

      panel.container.invalidate(reload);
      for (var elapsed = 0; elapsed <= 700; elapsed += 50) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(panel.shows(_startupScreen), isFalse);
        expect(panel.field("Note").value, "draft");
      }
    });
  }

  testWidgets("a signed out session opens the panel and survives a reload", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(const [], at: _note);
    await panel.field("Note").type("draft");
    panel.world.session.latency = const Duration(milliseconds: 500);

    panel.container.invalidate(authProvider);
    await tester.pump();
    for (final elapsed in [400, 200]) {
      await tester.pump(Duration(milliseconds: elapsed));
      expect(panel.shows(_startupScreen), isFalse);
      expect(panel.field("Note").value, "draft");
    }
  });

  testWidgets("a slow retry keeps the error until the loading screen shows", (
    tester,
  ) async {
    const failure = "The identity provider is unreachable";
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.identityProvider),
    ], at: _ready);
    panel.world.session.latency = const Duration(milliseconds: 500);

    await tester.tap(panel.labeled("Retry"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 299));
    expect(find.textContaining(failure), findsOneWidget);
    expect(panel.shows(_startupScreen), isFalse);

    await tester.pump(const Duration(milliseconds: 1));
    expect(find.textContaining(failure), findsNothing);
    expect(panel.shows(_startupScreen), isTrue);

    await tester.pump(const Duration(milliseconds: 210));
    await tester.pump();
    expect(panel.shows("Startup ready"), isTrue);
  });

  testWidgets("Retry shows loading while the panel also retries by itself", (
    tester,
  ) async {
    const failure = "The credential endpoint is unreachable";
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.credentials, times: 2),
      automaticRetry(after: const Duration(seconds: 30)),
    ], at: _ready);
    expect(find.textContaining(failure), findsOneWidget);
    panel.world.session.latency = const Duration(milliseconds: 500);

    await tester.tap(panel.labeled("Retry"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(panel.shows(_startupScreen), isTrue);

    await tester.pump(const Duration(milliseconds: 210));
    await tester.pump();
    expect(panel.shows(_startupScreen), isFalse);
    expect(find.textContaining(failure), findsOneWidget);
    await panel.settle();
    // Ends the automatic retry that is still scheduled.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("Retry shows it is working from the press until the screen", (
    tester,
  ) async {
    const failure = "The credential endpoint is unreachable";
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.credentials),
    ], at: _ready);
    panel.world.session.latency = const Duration(milliseconds: 500);
    final button = tester.getCenter(panel.labeled("Retry"));

    await tester.tapAt(button);
    await tester.pump();
    expect(panel.says("Loading"), isTrue);
    expect(find.textContaining(failure), findsOneWidget);

    // A second press would start the wait over.
    await tester.pump(const Duration(milliseconds: 200));
    expect(panel.says("Loading"), isTrue);
    await tester.tapAt(button);
    await tester.pump(const Duration(milliseconds: 100));
    expect(panel.shows(_startupScreen), isTrue);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 10));
    expect(panel.shows("Startup ready"), isTrue);
  });

  testWidgets("a Retry that fails quickly can be pressed again", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.credentials, times: 2),
    ], at: _ready);
    panel.world.session.latency = const Duration(milliseconds: 100);

    await tester.tap(panel.labeled("Retry"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(panel.says("Loading"), isTrue);
    await tester.pump(const Duration(milliseconds: 10));
    await panel.settle();
    expect(panel.says("Loading"), isFalse);

    await tester.tap(panel.labeled("Retry"));
    await tester.pump(const Duration(milliseconds: 100));
    await panel.settle();
    expect(panel.shows("Startup ready"), isTrue);
  });

  for (final (name, chosen, system, expected) in [
    ("dark on a light system", dark, Brightness.light, Brightness.dark),
    ("light on a dark system", null, Brightness.dark, Brightness.light),
    ("the system's dark", systemTheme, Brightness.dark, Brightness.dark),
  ]) {
    testWidgets("the startup screens use the chosen theme: $name", (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = system;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final canvas = buildTheme(expected).scaffoldBackgroundColor;
      final panel = await tester.pumpPanel([
        signedIn(ada),
        unreachableAtStartup(StartupDependency.credentials),
        ?chosen,
      ], at: _ready);

      BuildContext shown(String text) => tester.element(find.text(text));
      void expectTheme(String text) {
        expect(Theme.of(shown(text)).brightness, expected, reason: text);
        expect(
          Theme.of(shown(text)).scaffoldBackgroundColor,
          canvas,
          reason: text,
        );
      }

      expectTheme(ErrorScreen.defaultTitle);
      panel.world.session.latency = const Duration(milliseconds: 500);
      await tester.tap(panel.labeled("Retry"));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expectTheme(_startupScreen);
      await tester.pump(const Duration(milliseconds: 300));
    });
  }

  testWidgets("one Retry recovers every dependency that failed", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.credentials),
    ], at: _ready);
    panel.world.session.identityProviderFailures = 1;
    panel.container.invalidate(authProvider);
    await panel.settle();

    await panel.tapOn(panel.labeled("Retry"));

    expect(panel.shows("Startup ready"), isTrue);
  });

  for (final (name, at) in [("a component", _ready), ("a routed page", null)]) {
    testWidgets(
      "a visible startup screen hands over to the connection screen on $name",
      (tester) async {
        final start = tester.binding.clock.now();
        final panel = await tester.pumpPanel(
          [
            signedIn(ada, organization: acme),
            slowStartup(const Duration(milliseconds: 400)),
            natsConnection(const NatsConnectionState.connecting()),
          ],
          at: at,
          settle: false,
        );

        var connecting = false;
        for (var elapsed = 300; elapsed <= 1200; elapsed += 5) {
          await tester.pumpTo(start, elapsed);
          final startup = panel.shows(_startupScreen);
          final connection = panel.shows(_connectionScreen);
          expect(startup || connection, isTrue, reason: "$elapsed ms");
          expect(connecting && startup, isFalse, reason: "$elapsed ms");
          connecting = connection;
        }
        expect(connecting, isTrue);

        // Only the wait that follows the startup screen continues it.
        final connection = panel.world.nats.connection
          ..setConnectionState(const NatsConnected());
        await tester.pump();
        expect(panel.shows(_connectionScreen), isFalse);
        connection.setConnectionState(const NatsConnecting());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(panel.shows(_connectionScreen), isFalse);
      },
    );
  }

  for (final (dependency, failure) in [
    (StartupDependency.telemetry, "The trace exporter is unreachable"),
    (StartupDependency.credentials, "The credential endpoint is unreachable"),
    (
      StartupDependency.identityProvider,
      "The identity provider is unreachable",
    ),
  ]) {
    testWidgets("Retry recovers an unreachable ${dependency.name} at startup", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([
        signedIn(ada),
        unreachableAtStartup(dependency),
      ], at: _ready);

      expect(panel.shows("Startup ready"), isFalse);
      expect(find.textContaining(failure), findsOneWidget);

      await panel.tapOn(panel.labeled("Retry"));

      expect(panel.shows("Startup ready"), isTrue);
      expect(panel.world.session.user, ada);
    });
  }

  testWidgets("a repeated startup failure remains retryable without sign out", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.identityProvider, times: 3),
    ], at: _ready);

    for (var attempt = 0; attempt < 2; attempt++) {
      await panel.tapOn(panel.labeled("Retry"));
      expect(
        find.textContaining("The identity provider is unreachable"),
        findsOneWidget,
      );
      expect(panel.shows("Startup ready"), isFalse);
      expect(panel.world.session.user, ada);
    }
    await panel.tapOn(panel.labeled("Retry"));
    expect(panel.shows("Startup ready"), isTrue);
  });
}
