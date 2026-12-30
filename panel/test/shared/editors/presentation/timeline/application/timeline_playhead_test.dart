import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  test("a playhead goes on by itself until it waits", () {
    final noon = DateTime(2026, 12, 29, 12);
    final playhead = TimelinePlayhead(player: "Steve", frame: 40, since: noon);
    final later = noon.add(const Duration(milliseconds: 1500));

    expect(playhead.at(later), 70);
    expect(playhead.copyWith(plays: false).at(later), 40);
  });
}
