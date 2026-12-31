import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Finders for the panel's own widgets that `flutter_test` cannot see.
extension PanelFinders on CommonFinders {
  /// The tooltip whose message matches [message].
  ///
  /// `find.byTooltip` reaches a tooltip through semantics alone, so it misses
  /// one that excludes itself from semantics. This finder reads the message
  /// itself.
  Finder tooltip(Pattern message, {bool skipOffstage = true}) =>
      byWidgetPredicate(
        (widget) =>
            widget is Tooltip &&
            (message is RegExp
                ? message.hasMatch(widget.message)
                : widget.message == message),
        skipOffstage: skipOffstage,
      );
}
