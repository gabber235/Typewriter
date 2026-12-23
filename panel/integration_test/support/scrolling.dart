/// How a scenario's user scrolls to what is not on screen, in either direction.
///
/// What a scrollable built beyond its edge is revealed directly, by the
/// scrollables around it and no other. What no scrollable built yet has no
/// place to scroll to, so the user looks for it: through each scrollable from
/// its start to its end.
library;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Scrolls the panel [_tester] shows.
final class Scrolling {
  Scrolling(this._tester);

  /// How far one look moves, as a part of what the scrollable shows, so
  /// nothing falls between two looks.
  static const _page = 0.8;

  final WidgetTester _tester;

  /// Scrolls what is around [node] until it shows, as a screen reader does when
  /// its user reaches a node beyond an edge.
  Future<void> reveal(SemanticsNode node) async {
    _tester.semantics.showOnScreen(
      find.semantics.byPredicate((candidate) => identical(candidate, node)),
    );
    await _tester.pump();
  }

  /// Looks through every scrollable on screen until [built] says the target
  /// exists, and says whether it does. The scrollable that built it stays
  /// there; every other one returns to where it was.
  Future<bool> seek(bool Function() built) async {
    for (final scrollable in _scrollables()) {
      final position = scrollable.position;
      final before = position.pixels;
      var offset = position.minScrollExtent;
      while (scrollable.mounted) {
        position.jumpTo(offset);
        await _tester.pump();
        if (built()) return true;
        // Read again each time: a lazy list learns its length as it builds.
        if (!scrollable.mounted || offset >= position.maxScrollExtent) break;
        offset = min(
          offset + position.viewportDimension * _page,
          position.maxScrollExtent,
        );
      }
      if (!scrollable.mounted) continue;
      position.jumpTo(
        before.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
      await _tester.pump();
    }
    return false;
  }

  /// The scrollables the user can scroll now: those with more than they show
  /// that nothing covers.
  List<ScrollableState> _scrollables() => find
      .byType(Scrollable)
      .hitTestable()
      .evaluate()
      .map((element) => (element as StatefulElement).state as ScrollableState)
      .where((scrollable) {
        final position = scrollable.position;
        return position.hasContentDimensions &&
            position.axis == Axis.vertical &&
            position.physics.shouldAcceptUserOffset(position);
      })
      .toList();
}
