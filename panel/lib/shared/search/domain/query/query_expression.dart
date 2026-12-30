import "package:typewriter_panel/typewriter_panel.dart";

extension SearchQueryContextProjection on SearchQueryContext {
  /// Returns the query this selector owner can evaluate, or null when its
  /// result domain cannot satisfy the expression.
  SearchQueryContext? projectFor(Set<String> selectorIds) {
    final expression = selectorExpression;
    if (expression == null) return this;

    final projection = _project(expression, selectorIds);
    if (projection.constant == false) return null;
    final projectedExpression = projection.expression;

    return copyWith(
      selectorExpression: projectedExpression,
      selectors: projectedExpression?.selectors ?? const [],
    );
  }
}

extension SearchSelectorCompletionRequestProjection
    on SearchSelectorCompletionRequest {
  SearchSelectorCompletionRequest? projectFor(Set<String> selectorIds) {
    if (!selectorIds.contains(selectorId)) return null;
    final expression = scope;
    if (expression == null) return this;

    final projection = _project(expression, selectorIds);
    if (projection.constant == false) return null;

    return SearchSelectorCompletionRequest(
      selectorId: selectorId,
      partial: partial,
      scope: projection.expression,
    );
  }
}

extension SearchSelectorExpressionValues on SearchSelectorExpression {
  List<SearchParsedSelector> get selectors => switch (this) {
    SearchSelectorLeafExpression(:final selector) => [selector],
    SearchSelectorBinaryExpression(:final left, :final right) => [
      ...left.selectors,
      ...right.selectors,
    ],
    SearchSelectorNotExpression(:final expression) => expression.selectors,
  };

  /// Whether every selector has to match, without "or" and "not".
  bool get joinedByAnd => switch (this) {
    SearchSelectorLeafExpression() => true,
    SearchSelectorNotExpression() => false,
    SearchSelectorBinaryExpression(
      :final operator,
      :final left,
      :final right,
    ) =>
      operator == SearchSelectorOperator.and &&
          left.joinedByAnd &&
          right.joinedByAnd,
  };

  /// The parts this joins with its own operator, however they are nested: the
  /// three filters of `a AND b AND c`.
  List<SearchSelectorExpression> get operands => switch (this) {
    SearchSelectorBinaryExpression(
      :final operator,
      :final left,
      :final right,
    ) =>
      [
        for (final side in [left, right])
          if (side is SearchSelectorBinaryExpression &&
              side.operator == operator)
            ...side.operands
          else
            side,
      ],
    _ => [this],
  };
}

class _Projection {
  const _Projection.expression(this.expression) : constant = null;
  const _Projection.constant(this.constant) : expression = null;

  final bool? constant;
  final SearchSelectorExpression? expression;
}

_Projection _project(
  SearchSelectorExpression expression,
  Set<String> selectorIds,
) {
  return switch (expression) {
    SearchSelectorLeafExpression(:final selector) =>
      selectorIds.contains(selector.selectorId)
          ? _Projection.expression(expression)
          : const _Projection.constant(false),
    SearchSelectorNotExpression(:final expression) => _not(
      _project(expression, selectorIds),
    ),
    SearchSelectorBinaryExpression(
      :final operator,
      :final left,
      :final right,
    ) =>
      _binary(
        operator,
        _project(left, selectorIds),
        _project(right, selectorIds),
      ),
  };
}

_Projection _not(_Projection value) {
  final constant = value.constant;
  if (constant != null) return _Projection.constant(!constant);
  return _Projection.expression(
    SearchSelectorExpression.not(value.expression!),
  );
}

_Projection _binary(
  SearchSelectorOperator operator,
  _Projection left,
  _Projection right,
) {
  return switch (operator) {
    SearchSelectorOperator.and => _andProjection(left, right),
    SearchSelectorOperator.or => _orProjection(left, right),
  };
}

_Projection _andProjection(_Projection left, _Projection right) {
  if (left.constant == false || right.constant == false) {
    return const _Projection.constant(false);
  }
  if (left.constant == true) return right;
  if (right.constant == true) return left;
  return _Projection.expression(
    SearchSelectorExpression.binary(
      operator: SearchSelectorOperator.and,
      left: left.expression!,
      right: right.expression!,
    ),
  );
}

_Projection _orProjection(_Projection left, _Projection right) {
  if (left.constant == true || right.constant == true) {
    return const _Projection.constant(true);
  }
  if (left.constant == false) return right;
  if (right.constant == false) return left;
  return _Projection.expression(
    SearchSelectorExpression.binary(
      operator: SearchSelectorOperator.or,
      left: left.expression!,
      right: right.expression!,
    ),
  );
}
