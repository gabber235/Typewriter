import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

const _ready = PanelLocation.component(Text("Startup ready"));

const _startupScreen = "Connecting to Typewriter";
const _unreachable = "Typewriter can't be reached";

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

/// A hidden window draws no frame, so time passes without any build.
extension on WidgetTester {
  void hideWindow() => binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);

  void showWindow() => binding
    ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
    ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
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

  testWidgets("the window has its buttons while the panel starts", (
    tester,
  ) async {
    final start = tester.binding.clock.now();
    final panel = await tester.pumpPanel(
      [
        signedIn(ada),
        slowStartup(const Duration(milliseconds: 500)),
        windowBar(const WindowControls(right: WindowButton.values)),
      ],
      at: _ready,
      settle: false,
    );

    for (final elapsed in [0, 300]) {
      await tester.pumpTo(start, elapsed);
      expect(panel.shows("Startup ready"), isFalse);
      for (final name in ["Minimize", "Maximize", "Close"]) {
        expect(
          find.bySemanticsLabel(name),
          findsOneWidget,
          reason: "$name at $elapsed ms",
        );
      }
    }
    await tester.tap(
      find.bySemanticsLabel("Maximize"),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.bySemanticsLabel("Restore"), findsOneWidget);

    await tester.pumpTo(start, 510);
    await panel.settle();
    expect(panel.shows("Startup ready"), isTrue);
    expect(find.bySemanticsLabel("Close"), findsOneWidget);
  });

  testWidgets("a browser that hands over the keyboard while the loading screen "
      "leaves reaches the panel", (tester) async {
    final start = tester.binding.clock.now();
    final panel = await tester.pumpPanel(
      [signedIn(ada), slowStartup(const Duration(milliseconds: 500))],
      at: _note,
      settle: false,
      motion: true,
    );
    await tester.pumpTo(start, 510);
    await tester.pump(const Duration(milliseconds: 100));
    expect(panel.field("Note").isFocused, isFalse);

    // The loading screen is an app of its own, and both stand there now.
    tester.platformDispatcher.notifyViewFocusChanged(
      ViewFocusEvent(
        viewId: tester.view.viewId,
        state: ViewFocusState.focused,
        direction: ViewFocusDirection.forward,
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    expect(panel.field("Note").isFocused, isTrue);
  });

  testWidgets(
    "an address the browser hands over during startup is not taken by "
    "the loading screen",
    (tester) async {
      final start = tester.binding.clock.now();
      final panel = await tester.pumpPanel(
        [signedIn(ada), slowStartup(const Duration(milliseconds: 500))],
        at: _ready,
        settle: false,
      );
      await tester.pumpTo(start, 300);
      expect(panel.shows(_startupScreen), isTrue);

      await panel.open("/organization/acme/realm/story");

      expect(tester.takeException(), isNull);
      await panel.eventually(
        () => expect(panel.shows("Startup ready"), isTrue),
      );
    },
  );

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

  testWidgets("another attempt keeps the problem on screen until it works", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.identityProvider),
    ], at: _ready);
    panel.world.session.latency = const Duration(seconds: 3);

    await tester.tap(panel.labeled("Try now"));
    for (var elapsed = 200; elapsed < 3000; elapsed += 200) {
      await tester.pump(const Duration(milliseconds: 200));
      expect(panel.shows(_unreachable), isTrue, reason: "$elapsed ms");
      expect(panel.says("Connecting, in progress"), isTrue);
      expect(panel.shows(_startupScreen), isFalse);
    }
    await tester.pump(const Duration(milliseconds: 210));
    await panel.settle();
    expect(panel.shows("Startup ready"), isTrue);
  });

  testWidgets("a start that fails is tried again until it works", (
    tester,
  ) async {
    final panel = await tester.pumpPanel(
      [
        signedIn(ada),
        unreachableAtStartup(StartupDependency.credentials, times: 3),
      ],
      at: _ready,
      settle: false,
    );
    await tester.pump();
    expect(panel.shows(_unreachable), isTrue);
    expect(find.textContaining(RegExp(r"^ in \d s$")), findsWidgets);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(panel.world.session.credentialFailures, 1);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(panel.world.session.credentialFailures, 0);
    expect(panel.shows(_unreachable), isTrue);
    await tester.pump(const Duration(seconds: 8));
    await panel.settle();
    expect(panel.shows("Startup ready"), isTrue);
  });

  testWidgets("a session that fails to reload is tried again out of sight", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _ready);
    panel.world.session.identityProviderFailures = 2;
    panel.container.invalidate(authProvider);
    await panel.settle();
    for (var second = 0; second < 8; second++) {
      await tester.pump(const Duration(seconds: 1));
      expect(panel.shows("Startup ready"), isTrue);
    }
    expect(panel.world.session.identityProviderFailures, 0);
    expect(panel.container.read(authProvider).hasError, isFalse);
  });

  testWidgets("a start that fails goes on while the window is hidden", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.credentials, times: 3),
    ], at: _ready);
    tester.hideWindow();
    for (var second = 0; second < 16; second++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(panel.world.session.credentialFailures, 0);
    expect(panel.container.read(sentinelCredentialsProvider).hasValue, isTrue);

    tester.showWindow();
    await panel.settle();
    expect(panel.shows("Startup ready"), isTrue);
  });

  testWidgets("a server newer than the panel asks for the new version", (
    tester,
  ) async {
    var reloads = 0;
    final panel = await tester.pumpPanel([
      signedIn(ada),
      _reloads(() => reloads++),
      unreachableAtStartup(
        StartupDependency.credentials,
        times: 5,
        failure: ApiException.unknownResponseMessage(),
      ),
    ], at: _ready);
    expect(panel.shows("Reload for the new version"), isTrue);
    expect(panel.shows("TW-301"), isTrue);

    await tester.pump(const Duration(minutes: 5));
    expect(panel.world.session.credentialFailures, 4);
    await panel.tapOn(panel.labeled("Reload"));
    expect(reloads, 1);
  });

  testWidgets("where nothing can reload it says what to do", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      _reloads(null),
      unreachableAtStartup(
        StartupDependency.credentials,
        failure: ApiException.unknownResponseMessage(),
      ),
    ], at: _ready);
    expect(panel.shows("Update Typewriter"), isTrue);
    expect(find.textContaining("install it over this one"), findsOneWidget);
    expect(panel.labeled("Reload"), findsNothing);
    expect(panel.labeled("Get the newest version"), findsOneWidget);
  });

  testWidgets("a wait that lasts admits it", (tester) async {
    final panel = await tester.pumpPanel(
      [signedIn(ada), startupPending],
      at: _ready,
      settle: false,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(panel.says("This takes longer than usual"), isFalse);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(panel.says("This takes longer than usual"), isTrue);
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
      await tester.pumpPanel([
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

      expectTheme(_unreachable);
    });
  }

  testWidgets("one try recovers every dependency that failed", (tester) async {
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(StartupDependency.credentials),
    ], at: _ready);
    panel.world.session.identityProviderFailures = 1;
    panel.container.invalidate(authProvider);
    await panel.settle();

    await panel.tapOn(panel.labeled("Try now"));

    expect(panel.shows("Startup ready"), isTrue);
  });

  for (final (name, at) in [("a component", _ready), ("a routed page", null)]) {
    testWidgets("the wait for the connection goes on where the startup was, "
        "on $name", (tester) async {
      final start = tester.binding.clock.now();
      final panel = await tester.pumpPanel(
        [
          signedIn(ada, organization: acme),
          slowStartup(const Duration(milliseconds: 2000)),
          natsConnection(const NatsConnectionState.connecting()),
        ],
        at: at,
        settle: false,
        motion: true,
      );

      // Its words are there and nothing of them comes a second time.
      final words = find.byType(TypedText);
      for (var elapsed = 0; elapsed <= 3200; elapsed += 20) {
        await tester.pumpTo(start, elapsed);
        if (elapsed < 300) continue;
        expect(panel.shows(_startupScreen), isTrue, reason: "$elapsed ms");
        if (elapsed < 1900) continue;
        expect(
          [
            for (final fade in tester.widgetList<FadeTransition>(
              find.ancestor(of: words, matching: find.byType(FadeTransition)),
            ))
              fade.opacity.value,
          ],
          everyElement(1),
          reason: "$elapsed ms",
        );
        // The caret stands there only while they are typed.
        expect(words, isNot(paints..rrect()), reason: "$elapsed ms");
      }

      // Only the wait that follows the startup screen continues it.
      final connection = panel.world.nats.connection
        ..setConnectionState(const NatsConnected());
      await tester.pump();
      expect(panel.shows(_startupScreen), isFalse);
      connection.setConnectionState(const NatsConnecting());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(panel.shows(_startupScreen), isFalse);
    });
  }

  for (final (dependency, title, code) in [
    (StartupDependency.telemetry, "Typewriter could not start", "TW-901"),
    (StartupDependency.credentials, _unreachable, "TW-111"),
    (StartupDependency.identityProvider, _unreachable, "TW-121"),
  ]) {
    testWidgets("Try now recovers an unreachable ${dependency.name}", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([
        signedIn(ada),
        unreachableAtStartup(dependency),
      ], at: _ready);

      expect(panel.shows("Startup ready"), isFalse);
      expect(panel.shows(title), isTrue);
      expect(panel.shows(code), isTrue);

      await panel.tapOn(panel.labeled("Try now"));

      expect(panel.shows("Startup ready"), isTrue);
      expect(panel.world.session.user, ada);
    });
  }

  testWidgets("the details of a failed start can be copied", (tester) async {
    final clipboard = tester.recordClipboard();
    final panel = await tester.pumpPanel([
      signedIn(ada),
      unreachableAtStartup(
        StartupDependency.credentials,
        failure: const TracedFailure(
          ApiException(code: 503, message: "super-secret"),
          "trace-of-the-start",
        ),
      ),
    ], at: _ready);

    await panel.tapOn(panel.labeled("Copy details"));

    expect(
      clipboard.single.split("\n"),
      containsAll([
        "Code: TW-112 (credentialsBroken)",
        "Detail: HTTP 503",
        "Trace: trace-of-the-start",
        "Panel: ${AppConfig.version}",
      ]),
    );
    expect(clipboard.single, isNot(contains("super-secret")));
  });
}

/// Loads the panel again with [reload], or cannot when that is null.
Trait _reloads(VoidCallback? reload) => _Reloads(reload);

final class _Reloads extends Trait {
  const _Reloads(this.reload);

  final VoidCallback? reload;

  @override
  Slot get slot => const Slot("reload");

  @override
  String get description => "reloads(${reload != null})";

  @override
  void applyTo(WorldBuilder world) =>
      world.overrides.add(panelReloadProvider.overrideWithValue(reload));
}
