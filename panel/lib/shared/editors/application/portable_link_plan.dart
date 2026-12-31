import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "portable_link_plan.freezed.dart";

/// The link targets a [PortableLinkHost] offers for one link occurrence, or
/// why it cannot offer any.
@freezed
sealed class PortableLinkPlanResult with _$PortableLinkPlanResult {
  const factory PortableLinkPlanResult.ready(List<PortableLinkPlan> plans) =
      PortableLinkPlanReady;
  const factory PortableLinkPlanResult.unavailable(String message) =
      PortableLinkPlanUnavailable;
}

@freezed
abstract class PortableLinkPlan with _$PortableLinkPlan {
  const factory PortableLinkPlan({
    required skir.LinkOccurrence source,
    required skir.RelationContract relation,
    required skir.EndpointDefinition opposite,
    required skir.ResourceMatch targetMatch,
    required List<PortableLinkTargetChoice> targets,
  }) = _PortableLinkPlan;
}

@freezed
abstract class PortableLinkTargetChoice with _$PortableLinkTargetChoice {
  const factory PortableLinkTargetChoice({
    required skir.ResourceId resource,
    required bool automaticCounterpart,
    required List<skir.LinkOccurrence> existing,
    required List<PortableNewCounterpartChoice> creatable,
    @Default([]) List<skir.ValueLocation> collections,
    String? disabledReason,

    /// The inlet of the book that [resource] is a use of, which the link goes
    /// through. It then fits what is behind that inlet.
    skir.ResourceId? inlet,
  }) = _PortableLinkTargetChoice;
}

@freezed
abstract class PortableNewCounterpartChoice
    with _$PortableNewCounterpartChoice {
  const factory PortableNewCounterpartChoice({
    required skir.ValueLocation containing,
    required skir.TypeSelection selection,
  }) = _PortableNewCounterpartChoice;
}

/// How the other end of a link can be written, in the fewest ways a person can
/// tell apart.
extension PortableLinkWays on PortableLinkPlan {
  /// Whether [occurrence] holds no link to anything but the source of this plan.
  bool isFree(skir.LinkOccurrence occurrence) =>
      occurrence.target.resource == source.source &&
      (occurrence.target.opposite == null ||
          occurrence.target.opposite == source.id.location.path);

  /// The ways to link [target], those that take the place of another link last.
  /// None is left when it cannot be linked.
  List<PortableLinkCounterpartRequest> waysTo(PortableLinkTargetChoice target) {
    // An item of a list is no way of its own: the list takes one more.
    final places = target.existing.where(
      (occurrence) => !target.collections.any(
        (list) => occurrence.id.location.path.isItemOf(list.path),
      ),
    );
    final free = places.where(isFree).toList();
    if (target.automaticCounterpart &&
        (target.collections.length == 1 ||
            target.collections.isEmpty &&
                (target.existing.isEmpty ||
                    target.existing.length == 1 && free.length == 1))) {
      return const [PortableAutomaticCounterpart()];
    }
    return [
      for (final list in target.collections)
        PortableCollectionCounterpart(list),
      // Empty places a person reads the same words for are one place to them.
      for (final same
          in free.groupListsBy((it) => it.id.location.path.said).values)
        PortableExistingCounterpart(same.first),
      for (final slot in target.creatable) PortableCreatedCounterpart(slot),
      for (final occurrence in places)
        if (!isFree(occurrence)) PortableExistingCounterpart(occurrence),
    ];
  }
}
