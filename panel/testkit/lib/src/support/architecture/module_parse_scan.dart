import "dart:io";

import "package:analyzer/dart/analysis/utilities.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/visitor.dart";
import "package:typewriter_testkit/src/support/architecture/module_graph.dart";
import "package:typewriter_testkit/src/support/architecture/module_scan.dart";

typedef _Sym = ({PanelModule module, String library, bool isRoute});
typedef _File = (String, PanelModule, CompilationUnit, List<String>);

/// Parses panel libraries without semantic analysis and checks cross module
/// references against a flat map from public top level name to declaring
/// module, skipping any name the file declares itself.
///
/// Used for fast local runs; [ModuleScanner] still runs at night and covers
/// what this parse scan misses:
/// - Operators (`+`, `unary-`, `[]`, `[]=`), pattern fields and implicit
///   `.call()` tear offs whose targets depend on static types.
/// - Member and extension accesses on values whose type is inferred rather than
///   named in source.
/// - Names declared in multiple modules when at least one declaration is
///   allowed for the referencing module, or hidden by an export `show` clause.
/// - Cross module references shadowed by any declaration of the same name in
///   the same file (local variable, parameter, field, method or type).
/// - Unused widget reachability and `analysis_options.yaml` exclusions.
final class ParseModuleScanner {
  /// Scans `lib/` with [fixtures], keyed by their library path below `lib/`,
  /// laid over it without writing them to disk.
  factory ParseModuleScanner({required Map<String, String> fixtures}) {
    final root = Directory("lib").absolute.path;
    for (final path in fixtures.keys) {
      if (File("$root/$path").existsSync()) {
        throw ArgumentError("The fixture $path would hide a panel library");
      }
    }
    return ParseModuleScanner._(root, fixtures);
  }

  ParseModuleScanner._(this._root, this._fixtures);

  final String _root;
  final Map<String, String> _fixtures;
  Map<String, List<_Sym>>? _symbols;
  final _panel = <_File>[];
  final _fixturesList = <_File>[];

  /// Checks every real non generated, non barrel library of the panel.
  Future<ModuleScan> scanPanel() async => _scan(_ensureIndexed(_panel));

  /// Checks only the fixtures overlaid onto the panel symbol map.
  Future<ModuleScan> scanFixtures() async =>
      _scan(_ensureIndexed(_fixturesList));

  List<_File> _ensureIndexed(List<_File> target) {
    if (_symbols != null) return target;
    final parsed = <(String, String, bool, CompilationUnit, List<String>)>[];
    final shown = <String, Set<String>>{};

    void parse(String relative, String source, bool fixture) {
      final path = "$_root/$relative";
      final result = parseString(
        content: source,
        path: path,
        throwIfDiagnostics: false,
      );
      for (final d in result.unit.directives.whereType<ExportDirective>()) {
        final uri = d.uri.stringValue;
        final names = [
          for (final c in d.combinators.whereType<ShowCombinator>())
            for (final id in c.shownNames) id.name,
        ];
        if (uri != null && names.isNotEmpty && !uri.contains(":")) {
          (shown[Uri.parse(relative).resolve(uri).path] ??= {}).addAll(names);
        }
      }
      final errors = [for (final e in result.errors) "$path: ${e.message}"];
      parsed.add((relative, source, fixture, result.unit, errors));
    }

    for (final file in Directory(_root).listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith(".dart")) continue;
      if (file.path.contains("/skirout/")) continue;
      final rel = file.path.substring(_root.length + 1);
      parse(rel, file.readAsStringSync(), false);
    }
    for (final MapEntry(:key, :value) in _fixtures.entries) {
      parse(key, value, true);
    }

    final symbols = _symbols = {};
    for (final (relative, source, fixture, unit, errors) in parsed) {
      final path = "$_root/$relative";
      final partOf = unit.directives
          .whereType<PartOfDirective>()
          .firstOrNull
          ?.uri
          ?.stringValue;
      final library = partOf == null
          ? relative
          : Uri.parse(relative).resolve(partOf).path;
      final module = tryModuleOf(library);
      if (module == null) continue;
      final sym = (
        module: module,
        library: library,
        isRoute: relative.endsWith(".gr.dart"),
      );
      for (final member in unit.declarations) {
        final names = member is TopLevelVariableDeclaration
            ? [for (final v in member.variables.variables) v.name.lexeme]
            : [?_declaredName(member)];
        for (final name in names) {
          if (name.startsWith("_")) continue;
          if (shown[library] case final only? when !only.contains(name)) {
            continue;
          }
          (symbols[name] ??= []).add(sym);
        }
      }
      if (!fixture && isGeneratedOrBarrel(path, source: source)) continue;
      (fixture ? _fixturesList : _panel).add((path, module, unit, errors));
    }
    return target;
  }

  ModuleScan _scan(List<_File> files) {
    final scan = ModuleScan();
    for (final file in files) {
      scan.unresolved.addAll(file.$4);
      _RefVisitor(file, _symbols!, scan).run();
    }
    return scan;
  }
}

String? _declaredName(AstNode node) => switch (node) {
  ClassDeclaration(:final namePart) ||
  EnumDeclaration(:final namePart) ||
  ExtensionTypeDeclaration(:final namePart) => namePart.typeName.lexeme,
  MixinDeclaration(:final name) ||
  TypeAlias(:final name) ||
  FunctionDeclaration(:final name) ||
  VariableDeclaration(:final name) ||
  MethodDeclaration(:final name) ||
  DeclaredIdentifier(:final name) ||
  DeclaredVariablePattern(:final name) ||
  TypeParameter(:final name) ||
  EnumConstantDeclaration(:final name) => name.lexeme,
  ExtensionDeclaration(:final name?) ||
  FormalParameter(:final name?) => name.lexeme,
  _ => null,
};

final class _RefVisitor extends GeneralizingAstVisitor<void> {
  _RefVisitor(this.file, this.symbols, this.scan);

  final _File file;
  final Map<String, List<_Sym>> symbols;
  final ModuleScan scan;
  final declared = <String>{};
  final panelPrefixes = <String>{};
  final externalPrefixes = <String>{};
  var _collecting = true;

  void run() {
    final unit = file.$3;
    var importsPanel = unit.directives.any((d) => d is PartOfDirective);
    for (final d in unit.directives.whereType<ImportDirective>()) {
      final uri = d.uri.stringValue ?? "";
      final isPanel =
          (uri.startsWith("package:typewriter_panel/") || !uri.contains(":")) &&
          !uri.contains("/protocols/skir/");
      if (isPanel) importsPanel = true;
      if (d.prefix?.name case final prefix?) {
        (isPanel ? panelPrefixes : externalPrefixes).add(prefix);
      }
    }
    if (!importsPanel) return;
    unit.accept(this);
    _collecting = false;
    unit.accept(this);
  }

  void _record(AstNode node, String name) {
    if (name.startsWith("_") || declared.contains(name)) return;
    final targets = symbols[name];
    if (targets == null) return;
    if (targets.length == 1 && targets.single.module != file.$2) {
      scan.observed.add((file.$2.path, targets.single.module.path));
    }
    bool allowed(_Sym t) =>
        t.module == file.$2 ||
        (t.isRoute && mayUseGeneratedRoutes(file.$2)) ||
        (file.$2.mayUse(t.module) && !forbidsLibrary(file.$2, t.library));
    if (targets.any(allowed)) return;
    final t = targets.first;
    final line = file.$3.lineInfo.getLocation(node.offset).lineNumber;
    scan.violations.add(
      ModuleReference(file.$1, line, name, file.$2, t.module, t.library),
    );
  }

  @override
  void visitNode(AstNode node) {
    if (_collecting) {
      if (_declaredName(node) case final name? when !name.startsWith("_")) {
        declared.add(name);
      }
    }
    super.visitNode(node);
  }

  @override
  void visitNamedType(NamedType node) {
    if (_collecting) return super.visitNamedType(node);
    final prefix = node.importPrefix?.name.lexeme;
    if (prefix == null || panelPrefixes.contains(prefix)) {
      _record(node, node.name.lexeme);
    } else if (!externalPrefixes.contains(prefix)) {
      _record(node, prefix);
    }
    node.typeArguments?.accept(this);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_collecting || node.inDeclarationContext()) return;
    final p = node.parent;
    if (p is Label || p is NamedType || p is ConstructorName) return;
    if (p is PropertyAccess && p.propertyName == node) return;
    if (p is MethodInvocation && p.methodName == node && p.target != null) {
      final target = p.target;
      if (target is! SimpleIdentifier || !panelPrefixes.contains(target.name)) {
        return;
      }
    }
    if (p is PrefixedIdentifier &&
        p.identifier == node &&
        !panelPrefixes.contains(p.prefix.name)) {
      return;
    }
    _record(node, node.name);
  }

  @override
  void visitDirective(Directive node) {}
  @override
  void visitComment(Comment node) {}
}
