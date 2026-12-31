import "dart:io";

import "package:analyzer/dart/analysis/utilities.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/visitor.dart";
import "package:analyzer/source/line_info.dart";
import "package:typewriter_testkit/src/support/architecture/module_graph.dart";
import "package:typewriter_testkit/src/support/architecture/module_scan.dart";

/// One public top level symbol declared by a panel library or one of its parts.
final class _DeclaredSymbol {
  const _DeclaredSymbol({
    required this.library,
    required this.module,
    required this.isGeneratedRoute,
  });

  /// The declaring library's path below lib/.
  final String library;
  final PanelModule module;
  final bool isGeneratedRoute;
}

final class _ParsedFile {
  const _ParsedFile(this.path, this.source, this.unit, this.lineInfo);

  /// Path below lib/, such as `shared/ui/components/button/button.dart`.
  final String path;
  final String source;
  final CompilationUnit unit;
  final LineInfo lineInfo;
}

/// Scans panel libraries for cross module references by parsing ASTs alone,
/// without running Dart's full semantic analyzer.
///
/// Catches direct imports, named types and unqualified or prefixed references
/// to public top level declarations (classes, mixins, enums, typedefs,
/// extensions, functions, variables and generated providers or routes). Type
/// driven references (operators, indexers, pattern fields, implicit calls and
/// unnamed extension members) need full analysis and run via [ModuleScanner].
final class ParseModuleScanner {
  factory ParseModuleScanner({
    Map<String, String> fixtures = const {},
    Directory? lib,
  }) {
    final root = (lib ?? Directory("lib")).absolute.uri
        .normalizePath()
        .toFilePath();
    final trimmedRoot = root.endsWith("/")
        ? root.substring(0, root.length - 1)
        : root;
    for (final path in fixtures.keys) {
      if (File("$trimmedRoot/$path").existsSync()) {
        throw ArgumentError("The fixture $path would hide a panel library");
      }
    }
    return ParseModuleScanner._(trimmedRoot, fixtures);
  }

  ParseModuleScanner._(this._root, this._fixtures);

  final String _root;
  final Map<String, String> _fixtures;

  late final _ParseIndex _index = _ParseIndex.build(_root, _fixtures);

  /// Checks every handwritten non barrel library of the panel.
  ModuleScan scanPanel() => _scan(
    _index.files.values.where(
      (file) =>
          !_fixtures.containsKey(file.path) &&
          !_index.parts.containsKey(file.path) &&
          !isGeneratedOrBarrel("$_root/${file.path}", source: file.source),
    ),
  );

  /// Checks only the fixtures overlaid on the panel.
  ModuleScan scanFixtures() => _scan([
    for (final path in _fixtures.keys)
      if (_index.files[path] case final file?) file,
  ]);

  ModuleScan _scan(Iterable<_ParsedFile> libraries) {
    final scan = ModuleScan();
    scan.unresolved.addAll(_index.parseErrors);
    for (final library in libraries) {
      final from = moduleOf(library.path);
      final units = [
        library,
        for (final partPath in _index.partsOf[library.path] ?? const <String>[])
          if (_index.files[partPath] case final partFile?) partFile,
      ];
      final imports = _resolveImports(library);
      for (final direct in imports.directLibraries) {
        final to = moduleOf(direct);
        if (to == from) continue;
        scan.observed.add((from.path, to.path));
        final reference = ModuleReference(
          "$_root/${library.path}",
          1,
          direct,
          from,
          to,
          direct,
        );
        if (reference.isViolation) scan.violations.add(reference);
      }
      for (final unit in units) {
        if (isGeneratedOrBarrel("$_root/${unit.path}", source: unit.source)) {
          continue;
        }
        final collector = _ParseReferenceCollector(
          filePath: "$_root/${unit.path}",
          lineInfo: unit.lineInfo,
          from: from,
          unprefixed: imports.unprefixed,
          prefixed: imports.prefixed,
        );
        unit.unit.accept(collector);
        scan.observed.addAll(
          collector.references.map(
            (reference) => (reference.from.path, reference.to.path),
          ),
        );
        scan.violations.addAll(
          collector.references.where((reference) => reference.isViolation),
        );
      }
    }
    return scan;
  }

  _ResolvedImports _resolveImports(_ParsedFile library) {
    final unprefixed = <String, List<_DeclaredSymbol>>{};
    final prefixed = <String, Map<String, List<_DeclaredSymbol>>>{};
    final directLibraries = <String>{};

    void addAll(
      Map<String, List<_DeclaredSymbol>> target,
      Map<String, List<_DeclaredSymbol>> symbols,
      ImportDirective directive,
    ) {
      for (final MapEntry(key: name, value: declarations) in symbols.entries) {
        if (!_passesCombinators(name, directive.combinators)) continue;
        (target[name] ??= []).addAll(declarations);
      }
    }

    for (final directive
        in library.unit.directives.whereType<ImportDirective>()) {
      final uri = directive.uri.stringValue;
      if (uri == null) continue;
      final targetPath = _resolvePanelUri(library.path, uri);
      if (targetPath == null) continue;
      final exported = _index.exportedBy(targetPath);
      if (targetPath != "typewriter_panel.dart" &&
          targetPath != "infrastructure/protocols/skir/skir.dart" &&
          !isGeneratedOrBarrel(
            "$_root/$targetPath",
            source: _index.files[targetPath]?.source ?? "",
          )) {
        directLibraries.add(targetPath);
      }
      final prefix = directive.prefix?.name;
      if (prefix == null) {
        addAll(unprefixed, exported, directive);
      } else {
        addAll(prefixed[prefix] ??= {}, exported, directive);
      }
    }
    return _ResolvedImports(unprefixed, prefixed, directLibraries);
  }
}

final class _ResolvedImports {
  const _ResolvedImports(this.unprefixed, this.prefixed, this.directLibraries);

  final Map<String, List<_DeclaredSymbol>> unprefixed;
  final Map<String, Map<String, List<_DeclaredSymbol>>> prefixed;
  final Set<String> directLibraries;
}

final class _ParseIndex {
  _ParseIndex._(
    this.files,
    this.parts,
    this.partsOf,
    this.declaredIn,
    this.parseErrors,
  );

  final Map<String, _ParsedFile> files;

  /// Maps each part file path to its owning library path.
  final Map<String, String> parts;

  /// Maps each library path to its part file paths.
  final Map<String, List<String>> partsOf;

  /// Public top level declarations directly owned by each library path.
  final Map<String, Map<String, List<_DeclaredSymbol>>> declaredIn;

  final List<String> parseErrors;
  final _exportCache = <String, Map<String, List<_DeclaredSymbol>>>{};

  static _ParseIndex build(String root, Map<String, String> fixtures) {
    final files = <String, _ParsedFile>{};
    final parseErrors = <String>[];

    void parseOne(String relativePath, String source) {
      final result = parseString(content: source, throwIfDiagnostics: false);
      for (final error in result.errors) {
        final line = result.lineInfo.getLocation(error.offset).lineNumber;
        parseErrors.add("$root/$relativePath:$line: ${error.message}");
      }
      files[relativePath] = _ParsedFile(
        relativePath,
        source,
        result.unit,
        result.lineInfo,
      );
    }

    for (final entity in Directory(root).listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith(".dart")) continue;
      if (entity.path.contains("/skirout/")) continue;
      final relative = entity.path.substring(root.length + 1);
      parseOne(relative, entity.readAsStringSync());
    }
    for (final MapEntry(key: path, value: source) in fixtures.entries) {
      parseOne(path, source);
    }

    final parts = <String, String>{};
    final partsOf = <String, List<String>>{};
    for (final file in files.values) {
      for (final directive in file.unit.directives.whereType<PartDirective>()) {
        final uri = directive.uri.stringValue;
        if (uri == null) continue;
        final partPath = _resolvePanelUri(file.path, uri);
        if (partPath == null || !files.containsKey(partPath)) continue;
        parts[partPath] = file.path;
        (partsOf[file.path] ??= []).add(partPath);
      }
    }

    final declaredIn = <String, Map<String, List<_DeclaredSymbol>>>{};
    for (final file in files.values) {
      final owner = parts[file.path] ?? file.path;
      final module = tryModuleOf(owner);
      if (module == null) continue;
      final isRoute = file.path.endsWith(".gr.dart");
      final map = declaredIn[owner] ??= {};
      for (final name in _publicTopLevelNames(file.unit)) {
        (map[name] ??= []).add(
          _DeclaredSymbol(
            library: owner,
            module: module,
            isGeneratedRoute: isRoute,
          ),
        );
      }
    }

    return _ParseIndex._(files, parts, partsOf, declaredIn, parseErrors);
  }

  /// Every panel symbol exported by [libraryPath], following export directives
  /// with show and hide combinators.
  Map<String, List<_DeclaredSymbol>> exportedBy(
    String libraryPath, [
    Set<String>? visiting,
  ]) {
    if (_exportCache[libraryPath] case final cached?) return cached;
    final seen = visiting ?? <String>{};
    if (!seen.add(libraryPath)) return const {};

    final result = <String, List<_DeclaredSymbol>>{};
    void merge(Map<String, List<_DeclaredSymbol>> source) {
      for (final MapEntry(key: name, value: symbols) in source.entries) {
        (result[name] ??= []).addAll(symbols);
      }
    }

    if (declaredIn[libraryPath] case final own?) merge(own);
    if (files[libraryPath] case final file?) {
      for (final directive
          in file.unit.directives.whereType<ExportDirective>()) {
        final targets = [
          ?directive.uri.stringValue,
          for (final config in directive.configurations)
            ?config.uri.stringValue,
        ];
        for (final uri in targets) {
          final target = _resolvePanelUri(libraryPath, uri);
          if (target == null) continue;
          final child = exportedBy(target, seen);
          for (final MapEntry(key: name, value: symbols) in child.entries) {
            if (!_passesCombinators(name, directive.combinators)) continue;
            (result[name] ??= []).addAll(symbols);
          }
        }
      }
    }
    seen.remove(libraryPath);
    if (visiting == null) _exportCache[libraryPath] = result;
    return result;
  }
}

Iterable<String> _publicTopLevelNames(CompilationUnit unit) sync* {
  for (final declaration in unit.declarations) {
    switch (declaration) {
      case ClassDeclaration(:final namePart):
        final name = namePart.typeName.lexeme;
        if (!name.startsWith("_")) yield name;
      case EnumDeclaration(:final namePart):
        final name = namePart.typeName.lexeme;
        if (!name.startsWith("_")) yield name;
      case MixinDeclaration(:final name):
        if (!name.lexeme.startsWith("_")) yield name.lexeme;
      case ExtensionDeclaration(:final name?):
        if (!name.lexeme.startsWith("_")) yield name.lexeme;
      case GenericTypeAlias(:final name):
        if (!name.lexeme.startsWith("_")) yield name.lexeme;
      case FunctionTypeAlias(:final name):
        if (!name.lexeme.startsWith("_")) yield name.lexeme;
      case FunctionDeclaration(:final name):
        if (!name.lexeme.startsWith("_")) yield name.lexeme;
      case TopLevelVariableDeclaration(:final variables):
        for (final variable in variables.variables) {
          if (!variable.name.lexeme.startsWith("_")) yield variable.name.lexeme;
        }
      default:
        break;
    }
  }
}

bool _passesCombinators(String name, NodeList<Combinator> combinators) {
  for (final combinator in combinators) {
    switch (combinator) {
      case ShowCombinator(:final shownNames):
        if (!shownNames.any((id) => id.name == name)) return false;
      case HideCombinator(:final hiddenNames):
        if (hiddenNames.any((id) => id.name == name)) return false;
    }
  }
  return true;
}

String? _resolvePanelUri(String fromPath, String uri) {
  final parsed = Uri.parse(uri);
  if (parsed.scheme == "package") {
    if (parsed.pathSegments.isEmpty ||
        parsed.pathSegments.first != "typewriter_panel") {
      return null;
    }
    return parsed.pathSegments.skip(1).join("/");
  }
  if (parsed.scheme.isNotEmpty) return null;
  final resolved = Uri.parse(fromPath).resolveUri(parsed).path;
  return resolved.startsWith("/") ? resolved.substring(1) : resolved;
}

final class _ParseReferenceCollector extends RecursiveAstVisitor<void> {
  _ParseReferenceCollector({
    required this.filePath,
    required this.lineInfo,
    required this.from,
    required this.unprefixed,
    required this.prefixed,
  });

  final String filePath;
  final LineInfo lineInfo;
  final PanelModule from;
  final Map<String, List<_DeclaredSymbol>> unprefixed;
  final Map<String, Map<String, List<_DeclaredSymbol>>> prefixed;

  final references = <ModuleReference>[];
  final _valueScopes = <Set<String>>[];
  final _typeScopes = <Set<String>>[];

  bool _isValueShadowed(String name) =>
      _valueScopes.any((scope) => scope.contains(name));

  bool _isTypeShadowed(String name) =>
      _typeScopes.any((scope) => scope.contains(name));

  void _record(AstNode node, String symbol, List<_DeclaredSymbol>? candidates) {
    if (candidates == null || candidates.isEmpty) return;
    // Ignore symbols declared in the same module.
    if (candidates.any((symbol) => symbol.module == from)) return;
    // If multiple declarations exist (for example conditional targets) and any
    // of them is allowed here, keep the allowed edge without raising a false
    // violation.
    final allowed = candidates.where(
      (candidate) =>
          (candidate.isGeneratedRoute && mayUseGeneratedRoutes(from)) ||
          (from.mayUse(candidate.module) &&
              !forbidsLibrary(from, candidate.library)),
    );
    final chosen = allowed.isNotEmpty ? allowed.first : candidates.first;
    if (chosen.isGeneratedRoute && mayUseGeneratedRoutes(from)) return;
    references.add(
      ModuleReference(
        filePath,
        lineInfo.getLocation(node.offset).lineNumber,
        symbol,
        from,
        chosen.module,
        chosen.library,
      ),
    );
  }

  /// Ignore documentation comments when parsing without types.
  @override
  void visitComment(Comment node) {}

  @override
  void visitImportDirective(ImportDirective node) {}

  @override
  void visitExportDirective(ExportDirective node) {}

  @override
  void visitPartDirective(PartDirective node) {}

  @override
  void visitPartOfDirective(PartOfDirective node) {}

  @override
  void visitLibraryDirective(LibraryDirective node) {}

  @override
  void visitCompilationUnit(CompilationUnit node) {
    final topValues = <String>{};
    final topTypes = <String>{};
    for (final declaration in node.declarations) {
      switch (declaration) {
        case ClassDeclaration(:final namePart):
          topTypes.add(namePart.typeName.lexeme);
          topValues.add(namePart.typeName.lexeme);
        case EnumDeclaration(:final namePart):
          topTypes.add(namePart.typeName.lexeme);
          topValues.add(namePart.typeName.lexeme);
        case MixinDeclaration(:final name):
          topTypes.add(name.lexeme);
          topValues.add(name.lexeme);
        case ExtensionDeclaration(:final name?):
          topValues.add(name.lexeme);
        case GenericTypeAlias(:final name):
          topTypes.add(name.lexeme);
          topValues.add(name.lexeme);
        case FunctionTypeAlias(:final name):
          topTypes.add(name.lexeme);
          topValues.add(name.lexeme);
        case FunctionDeclaration(:final name):
          topValues.add(name.lexeme);
        case TopLevelVariableDeclaration(:final variables):
          for (final variable in variables.variables) {
            topValues.add(variable.name.lexeme);
          }
        default:
          break;
      }
    }
    _valueScopes.add(topValues);
    _typeScopes.add(topTypes);
    super.visitCompilationUnit(node);
    _valueScopes.removeLast();
    _typeScopes.removeLast();
  }

  void _withTypeParams(TypeParameterList? list, void Function() body) {
    if (list == null) {
      body();
      return;
    }
    final names = {for (final param in list.typeParameters) param.name.lexeme};
    _typeScopes.add(names);
    _valueScopes.add(names);
    body();
    _typeScopes.removeLast();
    _valueScopes.removeLast();
  }

  Set<String> _memberNames(Iterable<ClassMember> members) => {
    for (final member in members)
      if (member is MethodDeclaration)
        member.name.lexeme
      else if (member is FieldDeclaration)
        for (final variable in member.fields.variables) variable.name.lexeme,
  };

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final typeParams = switch (node.namePart) {
      NameWithTypeParameters(:final typeParameters) => typeParameters,
      PrimaryConstructorDeclaration(:final typeParameters) => typeParameters,
    };
    final bodyMembers = switch (node.body) {
      BlockClassBody(:final members) => _memberNames(members),
      _ => const <String>{},
    };
    _valueScopes.add(bodyMembers);
    _withTypeParams(typeParams, () => super.visitClassDeclaration(node));
    _valueScopes.removeLast();
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    final bodyMembers = switch (node.body) {
      BlockClassBody(:final members) => _memberNames(members),
      _ => const <String>{},
    };
    _valueScopes.add(bodyMembers);
    _withTypeParams(
      node.typeParameters,
      () => super.visitMixinDeclaration(node),
    );
    _valueScopes.removeLast();
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) {
    final typeParams = switch (node.namePart) {
      NameWithTypeParameters(:final typeParameters) => typeParameters,
      PrimaryConstructorDeclaration(:final typeParameters) => typeParameters,
    };
    final members = {
      for (final constant in node.body.constants) constant.name.lexeme,
      ..._memberNames(node.body.members),
    };
    _valueScopes.add(members);
    _withTypeParams(typeParams, () => super.visitEnumDeclaration(node));
    _valueScopes.removeLast();
  }

  @override
  void visitExtensionDeclaration(ExtensionDeclaration node) {
    final bodyMembers = switch (node.body) {
      BlockClassBody(:final members) => _memberNames(members),
      _ => const <String>{},
    };
    _valueScopes.add(bodyMembers);
    _withTypeParams(
      node.typeParameters,
      () => super.visitExtensionDeclaration(node),
    );
    _valueScopes.removeLast();
  }

  Set<String> _parameterNames(FormalParameterList? params) => {
    if (params != null)
      for (final param in params.parameters) ?param.name?.lexeme,
  };

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _valueScopes.add(_parameterNames(node.parameters));
    _withTypeParams(
      node.typeParameters,
      () => super.visitMethodDeclaration(node),
    );
    _valueScopes.removeLast();
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    _valueScopes.add(_parameterNames(node.parameters));
    super.visitConstructorDeclaration(node);
    _valueScopes.removeLast();
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    _valueScopes.add(_parameterNames(node.parameters));
    _withTypeParams(
      node.typeParameters,
      () => super.visitFunctionExpression(node),
    );
    _valueScopes.removeLast();
  }

  @override
  void visitBlock(Block node) {
    final locals = <String>{};
    for (final statement in node.statements) {
      if (statement is VariableDeclarationStatement) {
        for (final v in statement.variables.variables) {
          locals.add(v.name.lexeme);
        }
      } else if (statement is FunctionDeclarationStatement) {
        locals.add(statement.functionDeclaration.name.lexeme);
      } else if (statement is PatternVariableDeclarationStatement) {
        _collectPatternNames(statement.declaration.pattern, locals);
      }
    }
    _valueScopes.add(locals);
    super.visitBlock(node);
    _valueScopes.removeLast();
  }

  @override
  void visitForPartsWithDeclarations(ForPartsWithDeclarations node) {
    _valueScopes.add({for (final v in node.variables.variables) v.name.lexeme});
    super.visitForPartsWithDeclarations(node);
    _valueScopes.removeLast();
  }

  @override
  void visitForEachPartsWithDeclaration(ForEachPartsWithDeclaration node) {
    _valueScopes.add({node.loopVariable.name.lexeme});
    super.visitForEachPartsWithDeclaration(node);
    _valueScopes.removeLast();
  }

  @override
  void visitForEachPartsWithPattern(ForEachPartsWithPattern node) {
    final names = <String>{};
    _collectPatternNames(node.pattern, names);
    _valueScopes.add(names);
    super.visitForEachPartsWithPattern(node);
    _valueScopes.removeLast();
  }

  @override
  void visitCatchClause(CatchClause node) {
    _valueScopes.add({
      ?node.exceptionParameter?.name.lexeme,
      ?node.stackTraceParameter?.name.lexeme,
    });
    super.visitCatchClause(node);
    _valueScopes.removeLast();
  }

  @override
  void visitSwitchPatternCase(SwitchPatternCase node) {
    final names = <String>{};
    _collectPatternNames(node.guardedPattern.pattern, names);
    _valueScopes.add(names);
    super.visitSwitchPatternCase(node);
    _valueScopes.removeLast();
  }

  @override
  void visitSwitchExpressionCase(SwitchExpressionCase node) {
    final names = <String>{};
    _collectPatternNames(node.guardedPattern.pattern, names);
    _valueScopes.add(names);
    super.visitSwitchExpressionCase(node);
    _valueScopes.removeLast();
  }

  @override
  void visitIfStatement(IfStatement node) {
    if (node.caseClause case final clause?) {
      final names = <String>{};
      _collectPatternNames(clause.guardedPattern.pattern, names);
      node.expression.accept(this);
      clause.accept(this);
      _valueScopes.add(names);
      node.thenStatement.accept(this);
      _valueScopes.removeLast();
      node.elseStatement?.accept(this);
      return;
    }
    super.visitIfStatement(node);
  }

  @override
  void visitIfElement(IfElement node) {
    if (node.caseClause case final clause?) {
      final names = <String>{};
      _collectPatternNames(clause.guardedPattern.pattern, names);
      node.expression.accept(this);
      clause.accept(this);
      _valueScopes.add(names);
      node.thenElement.accept(this);
      _valueScopes.removeLast();
      node.elseElement?.accept(this);
      return;
    }
    super.visitIfElement(node);
  }

  void _collectPatternNames(DartPattern pattern, Set<String> names) {
    pattern.accept(_PatternNameCollector(names));
  }

  @override
  void visitNamedType(NamedType node) {
    final prefix = node.importPrefix?.name.lexeme;
    final name = node.name.lexeme;
    if (prefix != null) {
      _record(node, name, prefixed[prefix]?[name]);
    } else if (!_isTypeShadowed(name)) {
      _record(node, name, unprefixed[name]);
    }
    node.typeArguments?.accept(this);
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    final prefix = node.prefix.name;
    final id = node.identifier.name;
    if (prefixed[prefix] case final scope?) {
      _record(node.identifier, id, scope[id]);
      return;
    }
    node.prefix.accept(this);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    node.target?.accept(this);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target case final target?) {
      if (target is SimpleIdentifier && prefixed.containsKey(target.name)) {
        _record(
          node.methodName,
          node.methodName.name,
          prefixed[target.name]![node.methodName.name],
        );
      } else {
        target.accept(this);
      }
      node.typeArguments?.accept(this);
      node.argumentList.accept(this);
      return;
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitNamedArgument(NamedArgument node) {
    node.argumentExpression.accept(this);
  }

  @override
  void visitLabel(Label node) {}

  @override
  void visitConstructorName(ConstructorName node) {
    node.type.accept(this);
  }

  @override
  void visitConstructorFieldInitializer(ConstructorFieldInitializer node) {
    node.expression.accept(this);
  }

  @override
  void visitPatternFieldName(PatternFieldName node) {}

  @override
  void visitDotShorthandPropertyAccess(DotShorthandPropertyAccess node) {}

  @override
  void visitDotShorthandInvocation(DotShorthandInvocation node) {
    node.typeArguments?.accept(this);
    node.argumentList.accept(this);
  }

  @override
  void visitDotShorthandConstructorInvocation(
    DotShorthandConstructorInvocation node,
  ) {
    node.typeArguments?.accept(this);
    node.argumentList.accept(this);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.inDeclarationContext()) return;
    final name = node.name;
    if (prefixed.containsKey(name)) return;
    if (_isValueShadowed(name)) return;
    _record(node, name, unprefixed[name]);
  }
}

final class _PatternNameCollector extends RecursiveAstVisitor<void> {
  _PatternNameCollector(this.names);

  final Set<String> names;

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    names.add(node.name.lexeme);
  }
}
