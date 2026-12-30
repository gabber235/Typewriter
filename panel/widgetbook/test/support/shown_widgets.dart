import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/architecture.dart";

/// The widget classes that were on screen, collected over many stories.
final class ShownWidgets {
  final _types = <String, Set<Type>>{};

  /// Adds every widget [tester] shows now.
  ///
  /// A widget counts when a person could see it: it takes up room, is not kept
  /// offstage and has not faded out. A widget below the edge of a scrolling
  /// area counts, since scrolling is how the panel shows it.
  void record(WidgetTester tester) => _record(tester.binding.rootElement!);

  bool _record(Element element) {
    final render = element is RenderObjectElement ? element.renderObject : null;
    final faded = switch (render) {
      RenderOpacity(:final opacity) => opacity == 0,
      RenderSliverOpacity(:final opacity) => opacity == 0,
      RenderAnimatedOpacityMixin(:final opacity) => opacity.value == 0,
      _ => false,
    };
    if (faded) return false;
    var visible = switch (render) {
      RenderBox() => render.hasSize && !render.size.isEmpty,
      _ => false,
    };
    element.debugVisitOnstageChildren((child) {
      if (_record(child)) visible = true;
    });
    if (visible) {
      final type = element.widget.runtimeType;
      (_types[_nameOf(type)] ??= {}).add(type);
    }
    return visible;
  }

  /// The [declared] widgets that were never on screen. Classes that share a
  /// name are only told apart by number, so all of them count as missing until
  /// each was shown.
  List<PanelWidget> missingFrom(Iterable<PanelWidget> declared) => [
    for (final MapEntry(key: name, value: widgets)
        in declared.groupListsBy((widget) => widget.name).entries)
      if ((_types[name]?.length ?? 0) < widgets.length) ...widgets,
  ];

  static String _nameOf(Type type) => type.toString().split("<").first;
}
