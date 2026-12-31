import "dart:io";

import "package:analyzer/dart/analysis/utilities.dart";
import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/visitor.dart";

/// A function or constructor and how many parameters it takes.
final class ParameterCount {
  const ParameterCount(this.name, this.file, this.count);

  /// Such as "Button.icon" or "showAdvancedDialog".
  final String name;

  /// The declaring file's path below the scanned folder.
  final String file;
  final int count;

  @override
  String toString() => "$name takes $count, in $file";
}

/// The handwritten functions and constructors below [lib] with their number of
/// parameters. A `key` does not count, since every widget has one.
List<ParameterCount> parameterCountsIn(Directory lib) => [
  for (final file in lib.listSync(recursive: true).whereType<File>())
    if (file.path.endsWith(".dart") &&
        !file.path.endsWith(".g.dart") &&
        !file.path.endsWith(".freezed.dart") &&
        !file.path.contains("/skirout/"))
      ...parameterCountsOf(
        file.readAsStringSync(),
        file: file.path.substring(lib.path.length + 1),
      ),
];

/// The functions and constructors in [source].
List<ParameterCount> parameterCountsOf(String source, {required String file}) {
  final counter = _Counter(file);
  parseString(content: source).unit.accept(counter);
  return counter.found;
}

class _Counter extends RecursiveAstVisitor<void> {
  _Counter(this.file);

  final String file;
  final found = <ParameterCount>[];

  void _add(String name, FormalParameterList? parameters) {
    final counted = parameters?.parameters.where(
      (parameter) => parameter.name?.lexeme != "key",
    );
    if (counted != null) found.add(ParameterCount(name, file, counted.length));
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    final name = node.name?.lexeme;
    final type = _enclosing(node);
    _add(name == null ? type : "$type.$name", node.parameters);
    super.visitConstructorDeclaration(node);
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _add("${_enclosing(node)}.${node.name.lexeme}", node.parameters);
    super.visitMethodDeclaration(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    _add(node.name.lexeme, node.functionExpression.parameters);
    super.visitFunctionDeclaration(node);
  }
}

String _enclosing(AstNode node) => switch (node.thisOrAncestorMatching(
  (above) =>
      above is Declaration && above != node && above.parent is CompilationUnit,
)) {
  ClassDeclaration(:final namePart) => namePart.typeName.lexeme,
  MixinDeclaration(:final name) => name.lexeme,
  EnumDeclaration(:final namePart) => namePart.typeName.lexeme,
  ExtensionDeclaration(:final name) => name?.lexeme ?? "extension",
  _ => "",
};
