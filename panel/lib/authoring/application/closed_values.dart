part of "realm_edit_model.dart";

/// Lets go of values that the book of a use no longer lets it fill in, as after
/// the change that asked for them was discarded. No field is left that shows
/// such a value or could let go of it, so it goes with its field.
extension on RealmPreparedEdit {
  /// This edit without such values and what they relied on, or null when it has
  /// none. [conflicts] is what this edit relied on that is not so in [onto].
  RealmPreparedEdit? withoutClosedValues(
    List<skir.ExpectationConflict> conflicts,
    AuthoringDocument onto,
  ) {
    final checked = onto.catalog;
    final setting = skir.PathSegment.createField(
      name: checked.snapshot.reuse.setting.field,
    );
    // The books that had let something in which they do not now.
    final books = {
      for (final conflict in conflicts)
        if (conflict.expected
            case skir.EditExpectation_existsWrapper(:final value)
            when value.expected &&
                value.at.path.segments.firstOrNull == setting)
          value.at.resource,
    };
    if (books.isEmpty) return null;

    bool closed(skir.ValueLocation at) =>
        onto.filledEntryAt(at, checked) != null &&
        books.contains(onto.bookOfUse(at.resource, checked)) &&
        onto.letInAt(at, checked) == null;
    final gone = [
      for (final intent in request.intents)
        if (intent.place case final at? when closed(at)) at,
    ];
    if (gone.isEmpty) return null;

    final values = editorRootPath.field("values");
    bool fillsIn(skir.EditIntent intent, skir.ResourceId use) =>
        switch (intent.place) {
          final at? =>
            at.resource == use &&
                at.path != values &&
                at.path.isAtOrBelow(values) &&
                !closed(at),
          null => false,
        };
    // A use that held nothing yet got an empty start only to put the value in.
    bool startsForNothing(skir.ValueLocation at) =>
        at.path == values &&
        gone.any((it) => it.resource == at.resource) &&
        !request.intents.any((it) => fillsIn(it, at.resource));
    final intents = [
      for (final intent in request.intents)
        if (intent.place case final at? when closed(at) || startsForNothing(at))
          ...const <skir.EditIntent>[]
        else
          intent,
    ];

    final lets = [
      for (final intent in intents)
        if (intent.place case final at?) ?onto.letInAt(at, checked),
    ];
    bool reliedOnlyForGone(skir.ValueLocation at) {
      if (gone.any(
        (it) => it.resource == at.resource && at.path.isAtOrBelow(it.path),
      )) {
        return true;
      }
      return books.contains(at.resource) &&
          at.path.segments.firstOrNull == setting &&
          !intents.any((it) => it.place?.resource == at.resource) &&
          !lets.any(
            (it) =>
                it.resource == at.resource &&
                (it.path.isAtOrBelow(at.path) || at.path.isAtOrBelow(it.path)),
          );
    }

    return copyWith(
      request: skir.PreparedEdit(
        catalog: request.catalog,
        expectations: [
          for (final expected in request.expectations)
            if (expected.place case final at? when reliedOnlyForGone(at))
              ...const <skir.EditExpectation>[]
            else
              expected,
        ],
        intents: intents,
      ),
      findings: [
        for (final finding in findings)
          if (!reliedOnlyForGone(finding.location)) finding,
      ],
    );
  }
}

extension on skir.EditIntent {
  /// The value this writes, or null when it is about a resource as a whole.
  skir.ValueLocation? get place => switch (this) {
    skir.EditIntent_setValueWrapper(:final value) => value.at,
    skir.EditIntent_unsetFieldWrapper(:final value) => value,
    skir.EditIntent_insertWrapper(:final value) => value.at,
    skir.EditIntent_removeWrapper(:final value) => value.at,
    skir.EditIntent_moveWrapper(:final value) => value.at,
    skir.EditIntent_retagWrapper(:final value) => value.at,
    skir.EditIntent_connectRelationWrapper(:final value) =>
      value.source.id.location,
    skir.EditIntent_disconnectRelationWrapper(:final value) => value.location,
    _ => null,
  };
}

extension on skir.EditExpectation {
  /// The value this is about, or null when it is about a resource as a whole.
  skir.ValueLocation? get place => switch (this) {
    skir.EditExpectation_valueWrapper(:final value) => value.at,
    skir.EditExpectation_existsWrapper(:final value) => value.at,
    skir.EditExpectation_configurationWrapper(:final value) => value.at,
    _ => null,
  };
}
