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

const _waiting = "Waiting for connection";
const _frame = Duration(milliseconds: 20);
const _dropped = NatsClientException(
  kind: NatsFailureKind.unavailable,
  message: "safe message",
);

void main() {
  for (final (kind, title, action) in [
    (NatsFailureKind.authentication, "Access denied", "Sign out"),
    (NatsFailureKind.permission, "Access denied", "Sign out"),
    (NatsFailureKind.protocol, "Connection incompatible", "Retry"),
    (NatsFailureKind.unavailable, "Server unavailable", "Retry"),
    (NatsFailureKind.timeout, "Server unavailable", "Retry"),
    (NatsFailureKind.noResponders, "Server unavailable", "Retry"),
    (NatsFailureKind.closed, "Connection failed", "Retry"),
    (NatsFailureKind.unknown, "Connection failed", "Retry"),
  ]) {
    testWidgets("$kind shows its actionable failure category", (tester) async {
      final panel = await tester.pumpPanel([signedIn(ada)], at: _page);

      panel.world.nats.disconnect(
        failure: NatsClientException(kind: kind, message: "safe message"),
      );
      await panel.settle();

      expect(panel.shows(title), isTrue);
      expect(panel.labeled(action), findsOneWidget);
      expect(panel.field("Note").exists, isFalse);
    });
  }

  testWidgets("an unknown failure never shows its secret cause", (
    tester,
  ) async {
    const secret = "super-secret-token";
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);

    panel.world.nats.disconnect(
      failure: const NatsClientException(
        kind: NatsFailureKind.unknown,
        message: secret,
        cause: secret,
      ),
    );
    await panel.settle();

    expect(panel.shows("Connection failed"), isTrue);
    expect(find.textContaining(secret), findsNothing);
  });

  testWidgets("a connected panel shows its page", (tester) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);

    expect(panel.field("Note").exists, isTrue);
  });

  testWidgets("Retry opens a new connection", (tester) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final failed = panel.world.nats.connection;
    panel.world.nats.disconnect(
      failure: NatsClientException(
        kind: NatsFailureKind.unavailable,
        message: "safe message",
      ),
    );
    await panel.settle();

    await panel.tapOn(panel.labeled("Retry"));

    expect(panel.world.nats.connection, isNot(same(failed)));
  });

  testWidgets("Sign out on an access denial signs the user out", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    panel.world.nats.disconnect(
      failure: NatsClientException(
        kind: NatsFailureKind.permission,
        message: "safe message",
      ),
    );
    await panel.settle();

    await panel.tapOn(panel.labeled("Sign out"));

    await panel.eventually(() => expect(panel.world.session.user, isNull));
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

  testWidgets("a long wait covers the page from 300 ms", (tester) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final note = panel.field("Note");
    await note.type("draft");

    final connection = panel.world.nats.connection
      ..setConnectionState(const NatsConnectionState.reconnecting(_dropped));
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

  testWidgets("a retry keeps the failure until the loading screen shows", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    panel.world.nats.disconnect();
    await panel.settle();
    expect(panel.shows("Server unavailable"), isTrue);
    expect(
      tester.getSize(find.byType(ErrorScreen)),
      tester.getSize(find.byType(WidgetsApp)),
      reason: "a failure fills the window",
    );

    panel.world.nats.hold(const NatsConnecting());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 299));
    expect(panel.shows("Server unavailable"), isTrue);
    expect(panel.field("Note").exists, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(panel.shows("Server unavailable"), isFalse);
    expect(panel.shows(_waiting), isTrue);
  });

  testWidgets("Retry shows it is working until the connection answers", (
    tester,
  ) async {
    final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
    final nats = panel.world.nats..disconnect();
    await panel.settle();
    final failed = nats.connection;
    nats.openIn(const NatsConnecting());
    final button = tester.getCenter(panel.labeled("Retry"));

    // Two presses before the panel could react count once.
    await tester.tapAt(button);
    await tester.tapAt(button);
    await tester.pump(const Duration(milliseconds: 150));
    expect(panel.says("Connecting, in progress"), isTrue);
    expect(panel.shows("Server unavailable"), isTrue);
    final retried = nats.connection;
    expect(retried, isNot(same(failed)));

    await tester.pump(const Duration(milliseconds: 200));
    expect(panel.says("Connecting, in progress"), isTrue);
    await tester.tapAt(button);
    await tester.pump();
    expect(nats.connection, same(retried));

    retried.setConnectionState(const NatsFailed(_dropped));
    await panel.settle();
    expect(panel.says("Connecting, in progress"), isFalse);
    nats.openIn(const NatsConnected());
    await panel.tapOn(panel.labeled("Retry"));
    expect(nats.connection, isNot(same(retried)));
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

    testWidgets("returns after a failure and a retry", (tester) async {
      final panel = await tester.pumpPanel([signedIn(ada)], at: _page);
      final note = panel.field("Note");
      await note.type("draft");
      final nats = panel.world.nats..disconnect();
      await panel.settle();
      nats.openIn(const NatsConnecting());

      await tester.tap(panel.labeled("Retry"));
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
