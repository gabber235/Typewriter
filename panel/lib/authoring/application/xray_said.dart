import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "xray_said.g.dart";

/// What the types of the entries in [document] say about what the game tells.
/// The game only tells what happens; the words and the histories are theirs.
class XRaySaid {
  XRaySaid(this.document);

  final AuthoringDocument document;

  /// A run is told again with every step of a replay.
  final _known = <(skir.ResourceId, XRaySaying, skir.XRaySight), String?>{};

  /// [page] in the words of its entries.
  PageXRay on(PageXRay page) => page.copyWith(
    states: page.states.map(
      (entry, state) => MapEntry(
        entry,
        state.copyWith(
          told: _say(
            entry,
            state.holds ? XRaySaying.now : XRaySaying.otherwise,
            player: page.player,
            outcome: state.told,
          ),
        ),
      ),
    ),
    paths: [
      for (final path in page.paths)
        path.copyWith.path(
          moments: [
            for (final moment in path.moments)
              moment.copyWith(
                told: _say(
                  moment.entry,
                  XRaySaying.happened,
                  player: page.player,
                  outcome: moment.told,
                  event: moment.event,
                  failed: moment.failed,
                ),
              ),
          ],
        ),
    ],
  );

  /// [path] in the history that the entry it began at keeps it in.
  XRayPath kept(XRayPath path) {
    final trigger = path.trigger;
    final history = _say(
      trigger.entry,
      XRaySaying.history,
      event: trigger.event,
    );
    return history == null || history == trigger.event
        ? path
        : path.copyWith(trigger: trigger.copyWith(event: history));
  }

  String? _say(
    skir.ResourceId entry,
    XRaySaying saying, {
    String player = "",
    String? outcome,
    String event = "",
    bool failed = false,
  }) {
    final sight = skir.XRaySight(
      player: player,
      event: event,
      failed: failed,
      outcome: outcome ?? "",
    );
    return _known.putIfAbsent((entry, saying, sight), () {
      final record = document.resource(entry);
      return record == null
          ? outcome
          : document.catalog.xrayMeaning(record, saying, sight);
    });
  }
}

@riverpod
XRaySaid? xRaySaid(Ref ref, AuthoringScope scope) =>
    switch (ref.watch(workingAuthoringDocumentProvider(scope)).value) {
      final document? => XRaySaid(document),
      null => null,
    };
