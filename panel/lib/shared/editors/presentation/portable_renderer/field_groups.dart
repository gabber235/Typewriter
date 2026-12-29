part of "../portable_presentation_renderer.dart";

/// Numbers that follow each other stand side by side, such as the three of a
/// place or the two of a range, as many beside each other as stay readable.
class _NumbersBeside extends StatelessWidget {
  const _NumbersBeside({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final gap = context.spacing.space2;
      final least = MediaQuery.textScalerOf(context).scale(104);
      final fitting = ((constraints.maxWidth + gap) / (least + gap)).floor();
      // An odd one out joins the first row, so a place reads x, y and z.
      final first = children.length.isOdd && fitting >= 3 ? 3 : 0;
      final rows = [
        if (first > 0) children.sublist(0, first),
        ...children.skip(first).slices(min(2, max(1, fitting))),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: context.spacing.space4,
        children: [
          for (final row in rows)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: gap,
              children: [for (final child in row) Expanded(child: child)],
            ),
        ],
      );
    },
  );
}

/// The fields of a value inside another one. A quiet line beside them says
/// what they belong to, without a box in a box.
class _NestedFields extends StatelessWidget {
  const _NestedFields({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: BorderDirectional(
        start: BorderSide(color: context.colors.borderSubtle, width: 2),
      ),
    ),
    child: Padding(
      padding: EdgeInsetsDirectional.only(start: context.spacing.space3),
      child: child,
    ),
  );
}

extension on PortablePresentationScope {
  /// Whether a plain number stands at [reference], one that needs little room.
  bool isPlainNumber(skir.BindingRef reference) {
    if (this.position(reference)?.holdsFormula ?? false) return false;
    return switch (expectedType(reference).withoutNullableWrappers) {
      skir.TypeUse_scalarWrapper(:final value) => switch (value) {
        skir.ScalarKind_integerWrapper() ||
        skir.ScalarKind_floatWrapper() ||
        skir.ScalarKind.decimal => true,
        _ => false,
      },
      _ => false,
    };
  }

  /// The name of the kind [definition] is, when a value of it could also have
  /// been of another kind. A value and a formula are two ways to give the same
  /// thing, not two kinds of thing.
  String? kindNameOf(skir.TypeDefinitionId definition) {
    final catalog = this.catalog;
    final kinds =
        catalog
            ?.published(definition)
            ?.ancestorTemplates
            .any(
              (ancestor) =>
                  ancestor.definition != skir.varDefinition &&
                  catalog.hasKinds(ancestor.definition),
            ) ??
        false;
    return kinds ? catalog!.typeDefinitionName(definition) : null;
  }
}
