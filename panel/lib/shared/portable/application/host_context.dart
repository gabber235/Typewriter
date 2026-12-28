import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "host_context.freezed.dart";

/// The values an editor host supplies for the [skir.HostContextInput]s that
/// presentations declare. A missing value leaves the input unfilled.
@freezed
abstract class HostContext with _$HostContext {
  const factory HostContext({
    /// The resource routed in the workspace.
    skir.ResourceId? activeResource,

    /// How many resources the current selection holds.
    int? selectionCount,

    /// The session of this tab.
    skir.Session? session,

    /// Who the user chose to act on.
    skir.PrincipalId? targetProtagonist,

    /// The name that player shows now.
    String? targetName,

    /// The field the place around the presentation already shows and edits, such
    /// as the name in the title of the inspector. The presentation leaves it out.
    skir.ValueLocation? titledField,

    /// Fields that make no sense where the presentation stands, such as the
    /// place on a page of several elements at once. It leaves them out too.
    @Default({}) Set<skir.ValueLocation> withheldFields,
  }) = _HostContext;

  const HostContext._();

  static const empty = HostContext();

  /// This context with the values it lacks taken from [outer], so a nested
  /// host adds to what an enclosing host supplies.
  HostContext within(HostContext outer) => HostContext(
    activeResource: activeResource ?? outer.activeResource,
    selectionCount: selectionCount ?? outer.selectionCount,
    session: session ?? outer.session,
    targetProtagonist: targetProtagonist ?? outer.targetProtagonist,
    targetName: targetName ?? outer.targetName,
    titledField: titledField ?? outer.titledField,
    withheldFields: {...withheldFields, ...outer.withheldFields},
  );

  /// The value type the host contract fixes for [input], or null for an
  /// input this panel does not know.
  static skir.TypeUse? valueType(
    skir.HostContextInput input,
  ) => switch (input.kind) {
    skir.HostContextInput_kind.activeResourceConst => skir.TypeUse.wrapNamed(
      skir.resourceIdType,
    ),
    skir.HostContextInput_kind.selectionCountConst => skir.TypeUse.wrapScalar(
      skir.ScalarKind.createInteger(width: skir.IntegerWidth.signedThirtyTwo),
    ),
    skir.HostContextInput_kind.sessionConst => skir.TypeUse.wrapNamed(
      EngineSessionValue.sessionType,
    ),
    skir.HostContextInput_kind.targetProtagonistConst => skir.TypeUse.wrapNamed(
      EnginePrincipalValue.protagonistType,
    ),
    skir.HostContextInput_kind.targetNameConst => skir.TypeUse.wrapScalar(
      skir.ScalarKind.text,
    ),
    skir.HostContextInput_kind.unknown => null,
  };

  /// The read only binding for [input], or null when this host has no value.
  PortableExpressionBinding? bindingFor(skir.HostContextInput input) =>
      switch (input.kind) {
        skir.HostContextInput_kind.activeResourceConst =>
          activeResource?.toExpressionBinding(),
        skir.HostContextInput_kind.selectionCountConst =>
          selectionCount == null
              ? null
              : _binding(
                  input,
                  skir.DataValue.wrapInteger(selectionCount.toString()),
                ),
        skir.HostContextInput_kind.sessionConst =>
          session == null ? null : _binding(input, session!.toSessionValue()),
        skir.HostContextInput_kind.targetProtagonistConst =>
          targetProtagonist == null
              ? null
              : _binding(input, targetProtagonist!.toProtagonistValue()),
        skir.HostContextInput_kind.targetNameConst =>
          targetName == null
              ? null
              : _binding(input, skir.DataValue.wrapStringValue(targetName!)),
        skir.HostContextInput_kind.unknown => null,
      };

  static PortableExpressionBinding _binding(
    skir.HostContextInput input,
    skir.DataValue value,
  ) => PortableExpressionBinding(
    value: value,
    schema: CompletePortablePresentationBinding(valueType(input)!),
  );
}
