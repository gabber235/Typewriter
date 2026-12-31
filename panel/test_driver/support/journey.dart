/// The runner of host driven journeys: what a scenario inside the app cannot
/// reach, such as the identity provider's own pages, which the web sign in
/// leaves the app's page for.
///
/// Flutter Driver works the panel (`test_driver/sign_in_journey.dart`) and the
/// same browser's WebDriver session works the provider's pages. A journey
/// writes its one case, like a scenario's, to the evidence folder.
library;

import "dart:io";

import "package:flutter_driver/flutter_driver.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skirout/harness/v1/test_run.dart"
    as results;

import "../../integration_test/support/reported_run.dart";
import "../../integration_test/support/wait.dart";
import "authentik.dart";
import "evidence.dart";

export "package:typewriter_panel/infrastructure/protocols/skir/skirout/harness/v1/test_run.dart"
    show Demonstrates;

export "../../integration_test/support/wait.dart" show until;
export "authentik.dart" show redirectPatience;

/// Runs the journey [title] proving [requirement] and writes its case to the
/// folder `cargo xtask e2e` names in `EVIDENCE_DIR`. A failed journey still
/// writes its case, then exits non zero.
Future<void> journey(
  String requirement,
  String title,
  results.Demonstrates demonstrates,
  Future<void> Function(Journey journey) body,
) async {
  final evidence = EvidenceFolder(
    Directory(Platform.environment["EVIDENCE_DIR"]!),
  );
  final driver = await FlutterDriver.connect() as WebFlutterDriver;
  final run = ReportedRun(results.Runner.panelWeb);
  final user = Journey._(driver, evidence, requirement);
  final start = DateTime.now().millisecondsSinceEpoch;
  results.Outcome outcome = results.Outcome.passed;
  try {
    await body(user);
  } on Object catch (error, stackTrace) {
    stderr.writeln("$error\n$stackTrace");
    outcome = failedWith(error);
    await user.capture("failure");
    exitCode = 1;
  } finally {
    run.add(
      requirement: requirement,
      title: title,
      demonstrates: demonstrates,
      outcome: outcome,
      start: start,
      end: DateTime.now().millisecondsSinceEpoch,
      artifacts: user._artifacts,
    );
    // Every capture is on disk by now, so the run lists only written ones.
    await evidence.writeRun(run.testRun);
    await driver.close();
  }
}

/// The user a journey acts as: the provider credentials `cargo xtask e2e`
/// hands it, the panel and the provider's pages.
final class Journey {
  Journey._(this._driver, this._evidence, this._requirement)
    : provider = AuthentikPages(_driver);

  final WebFlutterDriver _driver;
  final EvidenceFolder _evidence;
  final String _requirement;
  final List<results.Artifact> _artifacts = [];

  /// The user's name and password on the provider's sign in form.
  final String username = Platform.environment["STACK_SIGN_IN_USERNAME"]!;
  final String password = Platform.environment["STACK_SIGN_IN_PASSWORD"]!;

  /// The identity provider's pages.
  final AuthentikPages provider;

  /// Waits until the panel runs in the current page and answers Flutter
  /// Driver, as it does again after every redirect back from the provider.
  ///
  /// `test_driver/sign_in_journey.dart` sets the flag this reads. Asking through
  /// the browser, one script at a time, leaves no command waiting in a page a
  /// redirect may leave.
  Future<void> panelReady() =>
      until("the panel runs and answers Flutter Driver", () async {
        final running = await _driver.webDriver.execute(
          "return window.panelRunning === true;",
          [],
        );
        return running == true;
      }, within: redirectPatience);

  /// Clicks the panel control that reads [text] with the browser's own mouse,
  /// as a user does. A Flutter Driver tap would wait for its result in a page
  /// the click may just have left, which the sign in button does.
  Future<void> tap(String text) => _click(find.text(text));

  /// Opens the menu of who is signed in, which names them. Its button may show
  /// only their picture, so it is found by its type and clicked in the middle.
  ///
  /// A finder inside another one, such as `find.descendant`, never reaches the
  /// panel: on the web Flutter Driver sends it with its quotes broken.
  Future<void> openUserMenu() => _click(find.byType("UserMenu"));

  /// Holds the panel control that reads [text] down until it acted, which
  /// takes the control away.
  Future<void> hold(String text) async {
    final control = find.text(text);
    await _pointAt(control);
    final mouse = _driver.webDriver.mouse;
    await mouse.down();
    try {
      await _driver.runUnsynchronized(
        () => _driver.waitForAbsent(control, timeout: redirectPatience),
      );
    } finally {
      await mouse.up();
    }
  }

  Future<void> _click(SerializableFinder control) async {
    await _pointAt(control);
    await _driver.webDriver.mouse.click();
  }

  Future<void> _pointAt(SerializableFinder control) async {
    final center = await _settledCenter(control);
    await _driver.webDriver.mouse.moveTo(
      xOffset: center.dx.round(),
      yOffset: center.dy.round(),
      absolute: true,
    );
  }

  /// Waits until the panel shows [text].
  Future<void> expectVisible(String text) => _driver.runUnsynchronized(
    () => _driver.waitFor(find.text(text), timeout: redirectPatience),
  );

  /// Where [control] rests, once an opening menu or page stopped moving it.
  Future<DriverOffset> _settledCenter(SerializableFinder control) async {
    DriverOffset? last;
    await until("${control.serialize()} stops moving", () async {
      final seen = await _center(control);
      final settled = seen.dx == last?.dx && seen.dy == last?.dy;
      last = seen;
      return settled;
    }, within: redirectPatience);
    return last!;
  }

  /// The center of [control], answered unsynchronized because Flutter Driver
  /// otherwise waits for animations to end, and the character on the sign in
  /// page never does.
  ///
  /// A patch around `FlutterDriver.getCenter`, which throws on the web: a whole
  /// coordinate crosses from the browser as a JSON integer, and
  /// `GetOffsetResult.fromJson` casts it to a double. This sends the same
  /// command and reads any number; it can go once Flutter fixes that cast.
  Future<DriverOffset> _center(SerializableFinder control) async {
    final center = await _driver.runUnsynchronized(
      () => _driver.sendCommand(
        GetOffset(control, OffsetType.center, timeout: redirectPatience),
      ),
    );
    return DriverOffset(
      (center["dx"] as num).toDouble(),
      (center["dy"] as num).toDouble(),
    );
  }

  /// Opens the panel again in the same browser, the way a user comes back,
  /// and waits until it runs.
  Future<void> revisit(Uri panel) async {
    await _driver.webDriver.get(panel);
    await panelReady();
  }

  /// Where the browser is now.
  Future<Uri> get location async =>
      Uri.parse(await _driver.webDriver.currentUrl);

  /// Saves what the browser shows as the screenshot [name] of the case.
  Future<void> capture(String name) async {
    final path = "screenshots/$_requirement/$name.png";
    await _evidence.write(
      path,
      await _driver.webDriver.captureScreenshotAsList(),
    );
    _artifacts.add(
      results.Artifact(kind: results.ArtifactKind.screenshot, path: path),
    );
  }
}
