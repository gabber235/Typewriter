import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;

/// Portable values of the identities the SDK declares in Kotlin, so a host can
/// supply them to presentations and actions.
extension EnginePrincipalValue on skir.PrincipalId {
  static final _type = _declared("60a703e94ff44e5caf8fadef597476a1");

  /// The catalog type of the protagonist who acts for a principal.
  static final protagonistType = _declared("81f43d035dbf4f93b6f01d2e7148b692");

  skir.DataValue toProtagonistValue() => _record(protagonistType, {
    "principal": _record(_type, {
      "kind": skir.DataValue.wrapStringValue(kind),
      "id": skir.DataValue.wrapStringValue(id),
    }),
  });
}

extension EngineSessionValue on skir.Session {
  static final _idType = _declared("2e7e1e1e39a5446da1b54971bd5c8d12");

  /// The catalog type of a session.
  static final sessionType = _declared("201965904cb9466a86f62273c1113abe");

  skir.DataValue toSessionValue() => _record(sessionType, {
    "protagonist": protagonist.toProtagonistValue(),
    "id": skir.DataValue.wrapNamed(
      skir.NamedValue(
        actualType: _idType,
        payload: skir.DataValue.wrapStringValue(id.value),
      ),
    ),
  });
}

/// The catalog type of what a variable with fields keeps. Its argument is the
/// type of that variable, which is all a person has to know of it.
final thingDefinition = _declared("9d4e2a7b6c1f4830b5e7a9c0d3f16b58")
    .definition;

/// Reads the identities an engine sends in a value. Null for another shape.
extension EngineIdentityReading on skir.DataValue {
  /// The fields of a record, named or not.
  Map<String, skir.DataValue>? get recordFields => switch (this) {
    skir.DataValue_namedWrapper(:final value) => value.payload.recordFields,
    skir.DataValue_recordWrapper(:final value) => {
      for (final field in value.fields) field.name: field.value,
    },
    _ => null,
  };

  skir.Session? toEngineSession() {
    final fields = recordFields;
    final protagonist = fields?["protagonist"]?.toEnginePrincipal();
    final id = fields?["id"]?.text;
    if (protagonist == null || id == null) return null;
    return skir.Session(
      protagonist: protagonist,
      id: skir.SessionId(value: id),
    );
  }

  /// The principal a protagonist acts for.
  skir.PrincipalId? toEnginePrincipal() {
    final principal = recordFields?["principal"]?.recordFields;
    final kind = principal?["kind"]?.text;
    final id = principal?["id"]?.text;
    if (kind == null || id == null) return null;
    return skir.PrincipalId(kind: kind, id: id);
  }

  /// The text of a text value, named or not.
  String? get text => switch (this) {
    skir.DataValue_stringValueWrapper(:final value) => value,
    skir.DataValue_namedWrapper(:final value) => value.payload.text,
    _ => null,
  };
}

skir.NamedTypeUse _declared(String id) => skir.NamedTypeUse(
  definition: skir.TypeDefinitionId(
    typeId: skir.TypeId.createDeclared(value: id),
    revision: 1,
  ),
  arguments: const [],
);

skir.DataValue _record(
  skir.NamedTypeUse type,
  Map<String, skir.DataValue> fields,
) => skir.DataValue.wrapNamed(
  skir.NamedValue(
    actualType: type,
    payload: skir.DataValue.createRecord(
      fields: [
        for (final MapEntry(:key, :value) in fields.entries)
          skir.FieldValue(name: key, value: value),
      ],
    ),
  ),
);
