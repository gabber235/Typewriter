import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

/// A page holding state the user made: text typed into its field.
const _page = PanelLocation.component(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 300,
      child: TextField(decoration: InputDecoration(labelText: "Note")),
    ),
  ),
);

const _waiting = "Connecting to Typewriter";
const _notice = "Connection lost";
const _unreachable = "Typewriter can't be reached";
const _frame = Duration(milliseconds: 20);
const _dropped = NatsClientException(
  kind: NatsFailureKind.unavailable,
  message: "safe message",
);

NatsClientException _failure(NatsFailureKind kind) =>
    NatsClientException(kind: kind, message: "safe message");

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
  for (final (kind, title, action, code) in [
    (
      NatsFailureKind.authentication,
      "We’ll try again for you",
      "Sign in again",
      "TW-201",
    ),
    (NatsFailureKind.permission, "Sign in again", "Sign in again", "TW-203"),
    (NatsFailureKind.protocol, _unreachable, "Try now", "TW-106"),
    (NatsFailureKind.unavailable, _unreachable, "Try now", "TW-101"),
    (NatsFailureKind.timeout, _unreachable, "Try now", "TW-102"),
    (NatsFailureKind.noResponders, _unreachable, "Try now", "TW-103"),
    (NatsFailureKind.closed, _unreachable, "Try now", "TW-104"),
    (NatsFailureKind.unknown, _unreachable, "Try now", "TW-109"),
  ]) {
    testWidgets("$kind shows what to do about it, and its code", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([signedIn(ada)], at: _page);

      panel.world.nats.disconnect(failure: _failure(kind));
      await panel.settle();

      expect(panel.shows(title), isTrue);
      expect(find.widgetWithText(Button, action), findsOneWidget);
      expect(panel.shows(code), isTrue);
      expect(panel.field("Note").exists, isFalse);
    });
  }

  testWidgets("the details to send us hold identifiers and no secret", (
    tester,
  ) async {
    const secret = "super-secret-token";
    final clipboard = tester.recordClipboard();
    final panel = await tester.pumpPanel([
      signedIn(ada),
      traced(const {}),
    ], at: _page);
    panel.world.nats.disconnect(
      failure: const NatsClientException(
        kind: NatsFailureKind.unknown,
        message: secret,
        cause: secret,
      ),
    );
    await panel.settle();
    expect(find.textContaining(secret), findsNothing);

    await panel.tapOn(panel.labeled("Copy details"));

    final details = clipboard.single;
    expect(
      details.split("\n"),
      containsAll([
        "Code: TW-109 (connectionUnknown)",
        "Trace: ${FakeTelemetry.attemptTrace}",
        "Panel: ${AppConfig.version}",
        "User: ${ada.id}",
      ]),
    );
    expect([
      for (final connection in panel.world.nats.connections)
        "Connection: ${connection.connectionSession}",
    ], contains(details.split("\n").firstWhere((it) => it.startsWith("Conn"))));
    for (final private in [secret, ada.name, ada.email!, "access-token"]) {
      expect(details, isNot(contains(private)));
    }
  });

  testWidgets("without tracing the details name no trace", (tester) async {
    final clipboard = tester.recordClipboard();
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    panel.world.nats.disconnect();
    await panel.settle();
    await panel.tapOn(panel.labeled("Copy details"));
    expect(clipboard.single, isNot(contains("Trace")));
  });

  testWidgets("a connected panel shows its page", (tester) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);

    expect(panel.field("Note").exists, isTrue);
  });

  testWidgets("a failed connection is tried again until it works", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final nats = panel.world.nats..disconnect();
    await tester.pump();
    expect(find.textContaining(RegExp(r"^ in \d s$")), findsWidgets);

    final tries = nats.connections.length;
    await tester.pump(const Duration(seconds: 2));
    expect(nats.connections, hasLength(tries + 1));
    await tester.pump(const Duration(seconds: 4));
    expect(nats.connections, hasLength(tries + 2));
    expect(panel.shows(_unreachable), isTrue);

    nats.openIn(const NatsConnected());
    await tester.pump(const Duration(seconds: 8));
    await panel.settle();
    expect(panel.field("Note").exists, isTrue);
    final done = nats.connections.length;
    await tester.pump(const Duration(minutes: 5));
    expect(nats.connections, hasLength(done));
  });

  for (final (name, kind, wait) in [
    ("lost", NatsFailureKind.unavailable, const Duration(seconds: 2)),
    ("refused", NatsFailureKind.authentication, const Duration(seconds: 5)),
  ]) {
    testWidgets("a $name connection comes back while the window is hidden", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
      final note = panel.field("Note");
      await note.type("draft");
      await panel.settle();
      final nats = panel.world.nats;
      final tries = nats.connections.length;
      tester.hideWindow();

      nats.disconnect(failure: _failure(kind));
      await tester.pump(wait);
      await tester.pump();
      expect(nats.connections, hasLength(tries + 1));
      nats.openIn(const NatsConnected());
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();
      expect(nats.connections, hasLength(tries + 2));
      expect(nats.connection.connectionState, isA<NatsConnected>());

      tester.showWindow();
      await tester.pump();
      expect(note.value, "draft", reason: "the page is there at once");
      await panel.settle();
      await tester.pump(const Duration(minutes: 5));
      expect(nats.connections, hasLength(tries + 2));
    });
  }

  testWidgets("a refused sign in gets in when the server comes back", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final nats = panel.world.nats
      ..disconnect(failure: _failure(NatsFailureKind.authentication));
    await tester.pump();
    final tries = nats.connections.length;
    expect(
      find.textContaining("Typewriter may still be starting."),
      findsOneWidget,
    );
    expect(find.textContaining("Retry 1 of 5"), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(nats.connections, hasLength(tries + 1));
    nats.openIn(const NatsConnected());
    await tester.pump(const Duration(seconds: 15));
    await panel.settle();
    expect(panel.field("Note").exists, isTrue);
    await tester.pump(const Duration(minutes: 10));
    expect(nats.connections, hasLength(tries + 2));
  });

  testWidgets("returning to the window tries again after refused retries "
      "ran out unseen", (tester) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final nats = panel.world.nats;
    final tries = nats.connections.length;
    tester.hideWindow();
    nats.disconnect(failure: _failure(NatsFailureKind.authentication));
    for (final seconds in [5, 15, 45, 120, 240, 600]) {
      await tester.pump(Duration(seconds: seconds));
      await tester.pump();
    }
    expect(nats.connections, hasLength(tries + 5));

    nats.openIn(const NatsConnected());
    tester.showWindow();
    await panel.settle();
    expect(nats.connections, hasLength(tries + 6));
    expect(panel.field("Note").exists, isTrue);
  });

  testWidgets("five refused retries leave signing in up to the user", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final nats = panel.world.nats
      ..disconnect(failure: _failure(NatsFailureKind.authentication));
    await tester.pump();
    final tries = nats.connections.length;
    for (final seconds in [5, 15, 45, 120, 240]) {
      final before = nats.connections.length;
      await tester.pump(Duration(seconds: seconds - 1));
      expect(nats.connections, hasLength(before));
      await tester.pump(const Duration(seconds: 1));
      expect(nats.connections, hasLength(before + 1));
    }
    await tester.pump(const Duration(minutes: 10));
    expect(nats.connections, hasLength(tries + 5));
    expect(find.text("Trying again"), findsNothing);
    expect(find.text("Stopped after 5 retries"), findsOneWidget);
    expect(panel.shows("We couldn’t sign you in"), isTrue);
    expect(
      find.textContaining("Typewriter may still be starting."),
      findsOneWidget,
    );
    expect(find.widgetWithText(Button, "Sign in again"), findsOneWidget);
    expect(panel.shows("TW-201"), isTrue);
  });

  for (final (failure, code) in [
    (
      NatsClientException(
        kind: NatsFailureKind.authentication,
        message: "",
        cause: NatsAuthenticationException(
          "",
          reason: NatsAuthenticationFailure.userExpired,
        ),
      ),
      "TW-202",
    ),
    (_failure(NatsFailureKind.permission), "TW-203"),
  ]) {
    testWidgets("$code is never tried again by itself", (tester) async {
      final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
      final nats = panel.world.nats
        ..disconnect(failure: _failure(NatsFailureKind.authentication));
      await tester.pump();
      nats.disconnect(failure: failure);
      await panel.settle();
      final tries = nats.connections.length;
      await tester.pump(const Duration(minutes: 5));
      expect(nats.connections, hasLength(tries));
      expect(panel.shows(code), isTrue);
      expect(
        find.textContaining("Typewriter no longer accepts your sign in."),
        findsOneWidget,
      );
      expect(find.text("Trying again"), findsNothing);
    });
  }

  testWidgets("a lost connection is left to the client that brings it back", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final nats = panel.world.nats..move(const NatsReconnecting(_dropped));
    final tries = nats.connections.length;
    await tester.pump();
    await tester.pump(const Duration(minutes: 5));
    await tester.pump();
    expect(nats.connections, hasLength(tries));
    expect(panel.shows(_unreachable), isTrue);
    expect(find.text("Trying again"), findsOneWidget);

    await panel.settle();
    await panel.tapOn(panel.labeled("Try now"));
    expect(nats.connections, hasLength(tries + 1));
  });

  group("signing in again", () {
    Future<PanelDriver> refused(WidgetTester tester) async {
      final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
      panel.world.nats.disconnect(
        failure: _failure(NatsFailureKind.authentication),
      );
      await panel.settle();
      return panel;
    }

    final button = find.widgetWithText(Button, "Sign in again");

    testWidgets("signs out and starts signing in", (tester) async {
      final panel = await refused(tester);
      var started = 0;
      panel.world.session.onSignIn = () async => started++;

      await panel.tapOn(button);

      await panel.eventually(() {
        expect(panel.world.session.user, isNull);
        expect(started, 1);
      });
    });

    testWidgets("takes holding when unsaved work is lost by it", (
      tester,
    ) async {
      final panel = await refused(tester);
      panel.world.session.onSignIn = () async {};
      panel.container.read(localWorkProvider.notifier).register(UnsavedWork());
      await panel.settle();
      expect(find.textContaining("You have unsaved changes"), findsOneWidget);

      await panel.tapOn(button);
      expect(panel.world.session.user, ada);

      await tester.hold(button, weight: .light);
      await panel.eventually(() => expect(panel.world.session.user, isNull));
    });

    testWidgets("tells once that signing out failed", (tester) async {
      final panel = await refused(tester);
      final failure = StateError("sign out failed");
      panel.world.session.signOutFailure = failure;

      await tester.tap(button);
      await tester.pump();
      expect(tester.takeException(), same(failure));
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.text("Could not sign out. Please try again."),
        findsOneWidget,
      );
      expect(panel.world.session.user, ada);
      await panel.settle();
    });
  });

  testWidgets("unsaved work is told to be safe", (tester) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    panel.container.read(localWorkProvider.notifier).register(UnsavedWork());
    panel.world.nats.move(const NatsReconnecting(_dropped));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.textContaining("Your unsaved changes are safe"),
      findsOneWidget,
    );
    panel.world.nats.disconnect();
    await panel.settle();
    expect(
      find.textContaining("Your unsaved changes are safe"),
      findsOneWidget,
    );
  });

  testWidgets("an outage keeps the page and its input until reconnected", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final note = panel.field("Note");
    await note.type("draft");

    panel.world.nats.disconnect();
    await panel.settle();
    expect(note.exists, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await panel.settle();

    panel.world.nats.reconnect();
    await panel.settle();
    expect(note.value, "draft");
    expect(note.isFocused, isTrue);
  });

  for (final (name, waiting) in [
    ("reconnect", const NatsConnectionState.reconnecting(_dropped)),
    ("new connection", const NatsConnectionState.connecting()),
  ]) {
    testWidgets("a short $name keeps the page on screen but blocks its input", (
      tester,
    ) async {
      final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
      final note = panel.field("Note");
      await note.type("draft");
      final target = note.rect.center;

      final connection = panel.world.nats.connection
        ..setConnectionState(waiting);
      for (var elapsed = 0; elapsed <= 200; elapsed += 20) {
        await tester.pump(elapsed == 0 ? null : _frame);
        expect(panel.shows(_waiting), isFalse, reason: "$elapsed ms");
        expect(panel.says(_notice), isFalse, reason: "$elapsed ms");
        expect(note.value, "draft", reason: "$elapsed ms");
        await tester.tapAt(target);
        await tester.pump();
        expect(note.isFocused, isFalse, reason: "$elapsed ms");
      }

      connection.setConnectionState(const NatsConnected());
      for (var elapsed = 0; elapsed <= 400; elapsed += 20) {
        await tester.pump(_frame);
        expect(panel.shows(_waiting), isFalse);
      }
      expect(note.value, "draft");
      await tester.tapAt(target);
      await panel.settle();
      expect(note.isFocused, isTrue);
    });
  }

  testWidgets("a long first connection covers the page from 300 ms", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final note = panel.field("Note");
    await note.type("draft");

    final connection = panel.world.nats.connection
      ..setConnectionState(const NatsConnecting());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 299));
    expect(panel.shows(_waiting), isFalse);
    expect(note.exists, isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(panel.shows(_waiting), isTrue);
    expect(note.exists, isFalse);

    connection.setConnectionState(const NatsConnected());
    await tester.pump();
    expect(panel.shows(_waiting), isFalse);
    expect(note.value, "draft");
  });

  testWidgets("a lost connection leaves the page to read for 10 seconds", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final note = panel.field("Note");
    await note.type("draft");

    final connection = panel.world.nats.connection
      ..setConnectionState(const NatsReconnecting(_dropped));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 299));
    expect(panel.says(_notice), isFalse);
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump(const Duration(milliseconds: 100));
    expect(panel.says(_notice), isTrue);
    expect(note.value, "draft");

    await tester.pump(const Duration(seconds: 9));
    expect(note.exists, isTrue);
    expect(panel.shows(_unreachable), isFalse);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(panel.shows(_unreachable), isTrue);
    expect(panel.says(_notice), isFalse);

    connection.setConnectionState(const NatsConnected());
    await panel.settle();
    expect(panel.shows(_unreachable), isFalse);
    expect(note.value, "draft");
  });

  testWidgets("a connection that comes back is told out of the way", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final note = panel.field("Note");
    final connection = panel.world.nats.connection
      ..setConnectionState(const NatsReconnecting(_dropped));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(panel.says(_notice), isTrue);
    await tester.tapAt(note.rect.center);
    await tester.pump(const Duration(milliseconds: 100));
    expect(note.isFocused, isFalse);

    connection.setConnectionState(const NatsConnected());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(panel.says("Connected again"), isTrue);
    await tester.tapAt(note.rect.center);
    await tester.pump();
    expect(note.isFocused, isTrue);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(panel.says("Connected again"), isFalse);
  });

  testWidgets("another attempt keeps the problem on screen, however long", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final nats = panel.world.nats..disconnect();
    await panel.settle();
    expect(
      tester.getSize(find.byType(ConnectionHelp)),
      tester.getSize(find.byType(WidgetsApp)),
      reason: "a failure fills the window",
    );
    nats.openIn(const NatsConnecting());
    final button = tester.getCenter(panel.labeled("Try now"));

    // Two presses before the panel could react count once.
    final tries = nats.connections.length;
    await tester.tapAt(button);
    await tester.tapAt(button);
    await tester.pump(const Duration(milliseconds: 200));
    expect(panel.says("Connecting, in progress"), isTrue);
    expect(nats.connections, hasLength(tries + 1));
    for (var second = 0; second < 5; second++) {
      await tester.pump(const Duration(seconds: 1));
      expect(panel.shows(_unreachable), isTrue);
      expect(panel.shows(_waiting), isFalse);
    }

    nats.reconnect();
    await panel.settle();
    expect(panel.field("Note").exists, isTrue);
  });

  group("focus", () {
    for (final (name, wait) in [
      ("short", const Duration(milliseconds: 100)),
      ("long", const Duration(milliseconds: 800)),
    ]) {
      testWidgets(
        "returns with its selection after a $name wait",
        (tester) async {
          final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
          final note = panel.field("Note");
          const selection = TextSelection(baseOffset: 1, extentOffset: 3);
          await note.focus();
          await note.edit("draft", selection: selection);

          final connection = panel.world.nats.connection
            ..setConnectionState(
              const NatsConnectionState.reconnecting(_dropped),
            );
          await tester.pump();
          await tester.pump(wait);
          expect(tester.testTextInput.hasAnyClients, isFalse);
          await tester.sendKeyEvent(LogicalKeyboardKey.delete);

          connection.setConnectionState(const NatsConnected());
          await panel.settle();
          expect(note.isFocused, isTrue);
          expect(note.value, "draft");
          expect(note.selection, selection);
          expect(tester.testTextInput.hasAnyClients, isTrue);
        },
        // The desktop selects all text of a field that receives focus.
        variant: const TargetPlatformVariant({
          TargetPlatform.macOS,
          TargetPlatform.android,
        }),
      );
    }

    testWidgets("returns after a failure and another try", (tester) async {
      final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
      final note = panel.field("Note");
      await note.type("draft");
      final nats = panel.world.nats..disconnect();
      await panel.settle();
      nats.openIn(const NatsConnecting());

      await tester.tap(panel.labeled("Try now"));
      await tester.pump(const Duration(milliseconds: 400));
      nats.connection.setConnectionState(const NatsConnected());
      await panel.settle();

      expect(note.isFocused, isTrue);
      expect(note.value, "draft");
    });

    testWidgets("stays with a surface that took it during the wait", (
      tester,
    ) async {
      final host = _FocusHost();
      addTearDown(host.dispose);
      final panel = await tester.pumpPanel([signedIn(ada)], at: host.page);
      host.field.requestFocus();
      await panel.settle();
      final connection = panel.world.nats.connection
        ..setConnectionState(const NatsConnecting());
      await tester.pump();

      final other = OverlayEntry(
        builder: (context) => const Center(
          child: SizedBox(
            width: 200,
            child: Material(
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(labelText: "Other"),
              ),
            ),
          ),
        ),
      );
      Overlay.of(host.field.context!, rootOverlay: true).insert(other);
      await tester.pump();
      await tester.pump();
      expect(panel.field("Other").isFocused, isTrue);

      connection.setConnectionState(const NatsConnected());
      await panel.settle();
      expect(panel.field("Other").isFocused, isTrue);
      expect(host.field.hasFocus, isFalse);
      other.remove();
    });

    testWidgets("goes nowhere when its field is gone", (tester) async {
      final host = _FocusHost();
      addTearDown(host.dispose);
      final panel = await tester.pumpPanel([signedIn(ada)], at: host.page);
      host.field.requestFocus();
      await panel.settle();
      final connection = panel.world.nats.connection
        ..setConnectionState(const NatsConnecting());
      await tester.pump();
      host.shown.value = false;
      await tester.pump();

      connection.setConnectionState(const NatsConnected());
      await panel.settle();
      expect(host.field.hasFocus, isFalse);
      expect(tester.testTextInput.hasAnyClients, isFalse);
    });

    testWidgets("goes nowhere when another page covers its field", (
      tester,
    ) async {
      final host = _FocusHost();
      addTearDown(host.dispose);
      final panel = await tester.pumpPanel([signedIn(ada)], at: host.page);
      host.field.requestFocus();
      await panel.settle();
      final connection = panel.world.nats.connection
        ..setConnectionState(const NatsConnecting());
      await tester.pump();
      unawaited(
        Navigator.of(host.field.context!).push(
          MaterialPageRoute<void>(builder: (context) => const Text("Next")),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      connection.setConnectionState(const NatsConnected());
      await panel.settle();
      expect(panel.shows("Next"), isTrue);
      expect(host.field.hasFocus, isFalse);
    });
  });
}

/// A page with one field a test can remove.
final class _FocusHost {
  final field = FocusNode();
  final shown = ValueNotifier(true);

  PanelLocation get page => PanelLocation.component(
    SizedBox(
      width: 300,
      child: ValueListenableBuilder(
        valueListenable: shown,
        builder: (context, shown, _) =>
            shown ? TextField(focusNode: field) : const Text("Gone"),
      ),
    ),
  );

  void dispose() {
    field.dispose();
    shown.dispose();
  }
}
