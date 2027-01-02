part of "../portable_presentation_renderer.dart";

extension _PortableUndecidedRendering on PortablePresentationNodeRenderer {
  /// What stands at [control] while nobody can tell what goes there, or while
  /// what is saved there no longer fits. Null when the field is as any other.
  _CollectionEditorContinuation? undecidedContinuation(
    PreparedNode prepared,
    skir.BoundControl control, {
    required AuthoredBindingAddress owner,
  }) {
    final scope = prepared.scope;
    final why = scope.undecidedAt(control.binding);
    if (why == null) return _misfitContinuation(prepared, control, owner);
    final words = switch (scope.host) {
      final PortableUndecidedValuesHost host => scope.answer(
        (#wordsFor, why),
        () => host.wordsFor(why),
      ),
      _ => null,
    };
    final stored = scope.read(control.binding);
    return _CollectionEditorContinuation(
      owner: owner,
      scope: scope,
      layout: CollectionEntryLayout.inline,
      render: (context, _) => _controlFrame(
        control,
        scope._named(control),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: context.spacing.space1,
          children: [
            if (why is TypeAsked)
              const _FieldShape()
            else
              ?_storedWords(scope.wordsOf(stored)),
            if (words != null)
              if (why is TypeUnavailable)
                _attention(context, words)
              else
                Text(
                  words,
                  style: context.theme.textTheme.bodySmall?.copyWith(
                    color: context.colors.contentSecondary,
                  ),
                ),
          ],
        ),
      ),
    );
  }

  /// What is saved at [control] when it is not what the field takes now. It
  /// stays until someone replaces it.
  _CollectionEditorContinuation? _misfitContinuation(
    PreparedNode prepared,
    skir.BoundControl control,
    AuthoredBindingAddress owner,
  ) {
    final scope = prepared.scope;
    final stored = scope.misfitAt(control.binding);
    if (stored == null) return null;
    final expected = scope.expectedType(control.binding)!;
    // A person fills in the value, not that it could be a formula too.
    final takes =
        expected.varUse?.arguments.first ?? expected.withoutNullableWrappers!;
    final now = scope.catalog!.typeUseName(
      scope.catalog!.content!.follow(takes),
    );
    return _CollectionEditorContinuation(
      owner: owner,
      scope: scope,
      layout: CollectionEntryLayout.inline,
      render: (context, _) => _controlFrame(
        control,
        scope._named(control),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.spacing.space2,
          children: [
            ?_storedWords(scope.wordsOf(stored)),
            _attention(
              context,
              "This is saved here, but the field now takes $now.",
            ),
            if (scope.canExecuteAction)
              Button(
                label: "Replace",
                size: ButtonSize.small,
                onPressed: () =>
                    scope.write(control.binding, scope.startOf(expected)),
              ),
          ],
        ),
      ),
    );
  }
}

Widget _attention(BuildContext context, String words) => ProblemLine(
  words,
  severe: false,
  style: context.theme.textTheme.bodySmall?.copyWith(
    color: skir.DiagnosticSeverity.warning.messageColor(context),
  ),
);

/// What is saved in a field that has no editor now.
Widget? _storedWords(String? words) => words == null ? null : Text(words);

/// The shape of a field whose type is on its way.
class _FieldShape extends StatelessWidget {
  const _FieldShape();

  @override
  Widget build(BuildContext context) => Shimmer(
    label: "field",
    child: Bone(
      radius: 10,
      child: SizedBox(height: context.spacing.space10, width: double.infinity),
    ),
  );
}

extension on PortablePresentationScope {
  /// This scope, in which [control] is called what its field is called when it
  /// says nothing itself.
  PortablePresentationScope _named(skir.BoundControl control) => copyWith(
    associatedControl: control,
    fieldAssociation: associationFor(control)
        .withFallbackLabel(recordOwning(control.binding)?.field.sentenceCase()),
  );

  /// What [stored] says, or null when there is nothing to say of it.
  String? wordsOf(skir.DataValue? stored) => switch (host) {
    final PortableUndecidedValuesHost host
        when stored != null && !stored.saysNothing =>
      answer((#describeValue, stored), () => host.describeValue(stored)),
    _ => null,
  };

  /// Why it is not known what goes at [reference], or null when its editor can
  /// be shown.
  UndecidedType? undecidedAt(skir.BindingRef reference) => answer((
    #undecided,
    bindings[reference.bindingId],
    reference,
  ), () => _undecidedAt(reference));

  UndecidedType? _undecidedAt(skir.BindingRef reference) {
    final checked = catalog;
    if (checked?.content == null) return null;
    if (expectedType(reference) case final type?) {
      final why = checked!.undecided(type);
      // While only a part of it is on its way, the field is already right.
      return why is TypeAsked && !checked.isOpen(type) ? null : why;
    }
    // What holds it is not known either, so neither is what is in it.
    final at = location(reference);
    if (at == null) return null;
    final segments = at.path.segments.toList();
    for (var length = segments.length - 1; length > 0; length--) {
      final above = _savedPosition(
        checked!,
        skir.ValueLocation(
          resource: at.resource,
          path: skir.ValuePath(segments: segments.take(length)),
        ),
      );
      if (above != null) return checked.undecided(above.declared);
    }
    return null;
  }

  /// What a value of [type] starts as once the one before it is gone.
  skir.DataValue startOf(skir.TypeUse type) {
    if (type is skir.TypeUse_nullableWrapper) return skir.DataValue.null_;
    final plain = catalog!.plainValue(type);
    return plain == skir.DataValue.unfilled
        ? host?.document.queries?.authored?.defaultValue(type) ?? plain
        : plain;
  }

  /// What is saved at [reference] when it is of a type the field does not take.
  skir.DataValue? misfitAt(skir.BindingRef reference) {
    final checked = catalog;
    if (checked?.content == null || location(reference) == null) return null;
    final stored = read(reference);
    final expected = expectedType(reference);
    if (stored == null || expected == null) return null;
    if (expected.withoutNullableWrappers case skir.TypeUse_scalarWrapper(
      value: final scalar,
    )) {
      final value = stored.authoredPayload;
      return value == skir.DataValue.unfilled ||
              value == skir.DataValue.null_ ||
              admitsPortableScalarValue(scalar, value)
          ? null
          : stored;
    }
    final actual = stored.authoredActualType;
    if (actual == null) return null;
    // The body of a function is saved as its source, whatever it takes.
    if (expected.holdsFunctionBody) return null;
    return checked!.isReadableAs(skir.TypeUse.wrapNamed(actual), expected)
        ? null
        : stored;
  }
}

extension on skir.DataValue {
  /// Whether nobody filled in anything here.
  bool get saysNothing {
    final payload = authoredPayload;
    if (payload == skir.DataValue.unfilled || payload == skir.DataValue.null_) {
      return true;
    }
    if (payload case skir.DataValue_stringValueWrapper(:final value)) {
      return value.isEmpty;
    }
    if (payload case skir.DataValue_mapValueWrapper(:final value)) {
      return value.rows.isEmpty;
    }
    if (authoredItems case final items?) return items.isEmpty;
    if (authoredRecord case final record?) {
      return record.fields.isNotEmpty &&
          record.fields.every((field) => field.value.saysNothing);
    }
    return false;
  }
}
