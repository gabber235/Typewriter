import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

final _admin = role("admin", color: Colors.red);
final _editor = role("editor", color: Colors.blue);
final _guest = role("guest", color: Colors.grey);

void main() {
  const picture = ValueKey("picture");

  /// How much color there is at the start and at the stub of a ticket that
  /// gives [roles], from 0 to 1.
  Future<List<double>> show(
    WidgetTester tester,
    List<skir.OrganizationRole> roles,
  ) async {
    await tester.pumpPanel(
      const [],
      at: PanelLocation.component(
        Center(
          child: RepaintBoundary(
            key: picture,
            child: InviteTicket(
              asksFirst: false,
              once: true,
              roles: roles,
              size: 100,
            ),
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(picture),
    );
    final found = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return [
        for (final x in [6, 92])
          () {
            final at = (50 * 100 + x) * 4;
            final color = [for (var c = 0; c < 3; c++) bytes!.getUint8(at + c)];
            return (color.max - color.min) / color.max;
          }(),
      ];
    });
    return found!;
  }

  testWidgets("a ticket has the color of a role from end to end, also when it "
      "gives a grey role too", (tester) async {
    for (final roles in [
      [_admin],
      [_admin, _guest],
      [_guest, _admin],
      [_admin, _editor, _guest],
    ]) {
      final names = roles.map((role) => role.name).join(", ");
      expect(
        await show(tester, roles),
        everyElement(greaterThan(0.4)),
        reason: names,
      );
    }
  });

  testWidgets("a ticket of only a grey role is grey", (tester) async {
    expect(await show(tester, [_guest]), everyElement(lessThan(0.1)));
  });
}
