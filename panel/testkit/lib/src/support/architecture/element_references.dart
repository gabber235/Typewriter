import "package:analyzer/dart/ast/ast.dart";
import "package:analyzer/dart/ast/visitor.dart";
import "package:analyzer/dart/element/element.dart";

/// Follows every identifier, type, operator, index, pattern field and implicit
/// `call` of the code it visits to the element it refers to.
abstract base class ElementReferences extends RecursiveAstVisitor<void> {
  /// Receives what [node] refers to, or null when the analyzer resolved
  /// nothing.
  void add(AstNode node, Element? element);

  /// A compound assignment, `++` or `--` reads and writes through its target
  /// in addition to calling its operator.
  void _addCompound(CompoundAssignmentExpression node) {
    add(node, node.readElement);
    add(node, node.writeElement);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    add(node, node.element);
    super.visitSimpleIdentifier(node);
  }

  @override
  void visitNamedType(NamedType node) {
    add(node, node.element);
    super.visitNamedType(node);
  }

  @override
  void visitBinaryExpression(BinaryExpression node) {
    add(node, node.element);
    super.visitBinaryExpression(node);
  }

  @override
  void visitPrefixExpression(PrefixExpression node) {
    add(node, node.element);
    _addCompound(node);
    super.visitPrefixExpression(node);
  }

  @override
  void visitPostfixExpression(PostfixExpression node) {
    add(node, node.element);
    _addCompound(node);
    super.visitPostfixExpression(node);
  }

  @override
  void visitIndexExpression(IndexExpression node) {
    add(node, node.element);
    super.visitIndexExpression(node);
  }

  @override
  void visitAssignmentExpression(AssignmentExpression node) {
    add(node, node.element);
    _addCompound(node);
    super.visitAssignmentExpression(node);
  }

  @override
  void visitPatternField(PatternField node) {
    add(node, node.element);
    super.visitPatternField(node);
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    add(node, node.element);
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitImplicitCallReference(ImplicitCallReference node) {
    add(node, node.element);
    super.visitImplicitCallReference(node);
  }
}
