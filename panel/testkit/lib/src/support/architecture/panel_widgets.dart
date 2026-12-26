import "dart:io";

import "package:analyzer/dart/analysis/analysis_context_collection.dart";
import "package:analyzer/dart/analysis/results.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/element/element.dart";
import "package:typewriter_testkit/src/support/architecture/dart_sdk.dart";
import "package:typewriter_testkit/src/support/architecture/element_references.dart";

/// A widget class the panel declares.
final class PanelWidget {
  const PanelWidget(this.name, this.file);

  final String name;

  /// The declaring file's path below lib/.
  final String file;

  @override
  String toString() => "$name in panel/lib/$file";
}

/// The widget classes [library] declares that can be on screen.
///
/// Leaves out abstract classes, which are never built, and proxy widgets such
/// as inherited widgets, which only pass data to their child.
Iterable<PanelWidget> widgetsOf(LibraryElement library) => [
  for (final declared in library.classes)
    if (!declared.isAbstract &&
        declared.allSupertypes.any(
          (type) => _isFlutter(type.element, "Widget"),
        ) &&
        !declared.allSupertypes.any(
          (type) => _isFlutter(type.element, "ProxyWidget"),
        ))
      PanelWidget(
        declared.displayName,
        declared.firstFragment.libraryFragment.source.uri.pathSegments
            .skip(1)
            .join("/"),
      ),
];

bool _isFlutter(InterfaceElement element, String name) =>
    element.name == name &&
    element.library.uri.toString() ==
        "package:flutter/src/widgets/framework.dart";

/// Every widget class declared below [lib], the panel's lib/ folder.
Future<List<PanelWidget>> panelWidgetsIn(Directory lib) async {
  final root = lib.absolute.uri.normalizePath().toFilePath();
  final collection = AnalysisContextCollection(
    includedPaths: [root.substring(0, root.length - 1)],
    sdkPath: dartSdkPath(),
  );
  final widgets = <PanelWidget>[];
  for (final context in collection.contexts) {
    for (final path in context.contextRoot.analyzedFiles()) {
      if (!path.endsWith(".dart")) continue;
      final library = await context.currentSession.getLibraryByUri(
        context.currentSession.uriConverter.pathToUri(path)!.toString(),
      );
      // A part belongs to the library that names it.
      if (library is LibraryElementResult) {
        widgets.addAll(widgetsOf(library.element));
      }
    }
  }
  await collection.dispose();
  return widgets;
}

/// Which declarations of the panel use which others, and so which of its
/// widgets the app can never build.
final class DeclarationUses {
  final _uses = <String, Set<String>>{};
  final _widgets = <String, PanelWidget>{};

  /// Records what each declaration of [library] uses, its generated parts
  /// included.
  void addLibrary(ResolvedLibraryResult library) {
    for (final widget in widgetsOf(library.element)) {
      _widgets[_keyIn(library.element, widget.name)] = widget;
    }
    for (final unit in library.units) {
      for (final declaration in unit.unit.declarations) {
        final collector = _UseCollector();
        declaration.accept(collector);
        final names = switch (declaration) {
          TopLevelVariableDeclaration(:final variables) => [
            for (final variable in variables.variables)
              variable.declaredFragment?.element,
          ],
          _ => [declaration.declaredFragment?.element],
        };
        for (final element in names) {
          if (_keyOf(element) case final key?) {
            (_uses[key] ??= {}).addAll(collector.used);
          }
        }
      }
    }
  }

  /// The widgets that the `main` of [library], a path below lib/, does not
  /// reach through any chain of uses.
  List<PanelWidget> unusedWidgets({String library = "main.dart"}) {
    final main = "package:typewriter_panel/$library#main";
    if (!_uses.containsKey(main)) {
      throw StateError("No main in the scanned library $library");
    }
    final reached = {main};
    final open = [main];
    while (open.isNotEmpty) {
      for (final used in _uses[open.removeLast()] ?? const <String>{}) {
        if (reached.add(used)) open.add(used);
      }
    }
    return [
      for (final MapEntry(:key, value: widget) in _widgets.entries)
        if (!reached.contains(key)) widget,
    ];
  }
}

final class _UseCollector extends ElementReferences {
  final used = <String>{};

  @override
  void add(AstNode node, Element? element) {
    if (_keyOf(element) case final key?) used.add(key);
  }

  /// A mention in documentation is not a use.
  @override
  void visitComment(Comment node) {}
}

/// Names the top level declaration of the panel that holds [element], or null
/// when another package declares it.
String? _keyOf(Element? element) {
  var declaration = element?.baseElement;
  final library = declaration?.library;
  if (declaration == null ||
      library == null ||
      library.uri.scheme != "package" ||
      library.uri.pathSegments.first != "typewriter_panel") {
    return null;
  }
  while (declaration!.enclosingElement is! LibraryElement) {
    declaration = declaration.enclosingElement;
    if (declaration == null) return null;
  }
  if (declaration is PropertyAccessorElement) {
    declaration = declaration.variable;
  }
  return _keyIn(
    library,
    declaration.name ?? "unnamed ${declaration.firstFragment.offset}",
  );
}

String _keyIn(LibraryElement library, String name) => "${library.uri}#$name";
