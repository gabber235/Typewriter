import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/architecture.dart";
import "package:typewriter_testkit/testing.dart";

/// The widget classes that were on screen, collected over many stories.
final class ShownWidgets {
  /// The files below the panel's lib/ that created a shown widget, by its name.
  /// Classes in two files can share a private name. Only their own library can
  /// create such a widget, so the file tells them apart, in another process
  /// too.
  final _files = <String, Set<String>>{};
  final _types = <Type>{};

  /// Adds what [part] of the stories [keep]s in [folder]. False when it never
  /// passed on the sources as they are now, or only in the other [Cases].
  bool addKept(Directory folder, int part) {
    final kept = _fileOf(folder, part);
    if (!kept.existsSync()) return false;
    final record = jsonDecode(kept.readAsStringSync()) as Map<String, Object?>;
    if (record["ran"] != _ran) return false;
    for (final MapEntry(key: name, value: files)
        in (record["shown"]! as Map<String, Object?>).entries) {
      (_files[name] ??= {}).addAll((files! as List).cast());
    }
    return true;
  }

  /// Keeps what the stories of [part] showed in [folder] for [addKept].
  void keep(Directory folder, int part) {
    folder.createSync(recursive: true);
    // Appears whole, since another part may be reading it.
    File("${folder.path}/$part.partial")
      ..writeAsStringSync(
        jsonEncode({
          "ran": _ran,
          "shown": {
            for (final MapEntry(key: name, value: files) in _files.entries)
              name: files.toList(),
          },
        }),
      )
      ..renameSync(_fileOf(folder, part).path);
  }

  static File _fileOf(Directory folder, int part) =>
      File("${folder.path}/$part.json");

  /// Stands for the [Cases] and all code the stories run.
  static final String _ran = () {
    final files = [
      for (final folder in const [
        "../lib",
        "../testkit/lib",
        "lib",
        "test/support",
      ])
        for (final file in Directory(folder).listSync(recursive: true))
          if (file is File && file.path.endsWith(".dart")) file,
    ]..sort((a, b) => a.path.compareTo(b.path));
    return "${Cases.now.name} ${sha256.convert([
      for (final file in files) ...[...utf8.encode(file.path), ...sha256.convert(file.readAsBytesSync()).bytes],
    ])}";
  }();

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
    if (visible && _types.add(element.widget.runtimeType)) {
      final files = _files[_nameOf(element.widget.runtimeType)] ??= {};
      if (_createdIn(element) case final file?) files.add(file);
    }
    return visible;
  }

  /// The [declared] widgets that were never on screen.
  List<PanelWidget> missingFrom(Iterable<PanelWidget> declared) => [
    for (final MapEntry(key: name, value: widgets)
        in declared.groupListsBy((widget) => widget.name).entries)
      ...switch (_files[name]?.map(_libraryOf).toSet()) {
        null => widgets,
        _ when widgets.length == 1 => const [],
        final libraries => widgets.where(
          (widget) => !libraries.contains(_libraryOf(widget.file)),
        ),
      },
  ];

  static String _nameOf(Type type) => type.toString().split("<").first;

  /// The file below the panel's lib/ that created the widget of [element], or
  /// null when that is somewhere else.
  static String? _createdIn(Element element) {
    final described = element.toDiagnosticsNode().toJsonMap(
      InspectorSerializationDelegate(
        service: WidgetInspectorService.instance,
        subtreeDepth: 0,
      ),
    );
    final created = described["creationLocation"] as Map<String, Object?>?;
    return switch (created?["file"]) {
      final String file => _inPanel.firstMatch(file)?.group(1),
      _ => null,
    };
  }

  /// The path below lib/ as the plain compiler writes it, and as
  /// `tool/shared_compiler.dart` does.
  static final _inPanel = RegExp(
    r"^(?:org-dartlang-app:///|file:.*/panel/)lib/(.+)$",
  );

  /// The library that [file], a path below the panel's lib/, belongs to.
  static String _libraryOf(String file) {
    final name = RegExp(
      """^part of ["'](.+)["'];""",
      multiLine: true,
    ).firstMatch(File("../lib/$file").readAsStringSync())?.group(1);
    return name == null ? file : Uri.parse(file).resolve(name).path;
  }
}
