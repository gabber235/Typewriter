import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "portable_presentation_host.freezed.dart";

/// Owns one portable presentation document and its mutation boundary.
///
/// Implementations notify listeners after their document changes. Reads stay
/// synchronous so one render observes one coherent document. Writes and
/// actions may suspend while their owning persistence boundary prepares work.
abstract interface class PortablePresentationHost implements Listenable {
  PortablePresentationDocument get document;

  bool get enabled;

  bool get readOnly;

  PortablePresentationCapabilities get capabilities;

  EditControl? commitControl(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  });

  skir.DataValue? read(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  });

  skir.ValueLocation? location(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  });

  skir.TypeUse? expectedType(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  });

  Future<PortablePresentationWriteResult> write(
    skir.BindingRef reference,
    skir.DataValue value, {
    required PortableInvocationContext context,
  });

  Future<PortablePresentationWriteResult> execute(
    skir.EditorAction editorAction, {
    required PortableInvocationContext context,
  });

  void dispose();
}

abstract interface class PortableCollectionMutationHost {
  Future<PortablePresentationWriteResult> addCollectionItem(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  });

  Future<PortablePresentationWriteResult> addMapRow(
    skir.BindingRef reference, {
    required PortableInvocationContext context,
  });
}

@freezed
abstract class PortableCollectionRowProjection
    with _$PortableCollectionRowProjection {
  const factory PortableCollectionRowProjection({
    required skir.ResourceId resource,
    required skir.TypeSelection configuration,
    required String label,
    required skir.DataValue row,
    required skir.DataValue key,
    required String canonicalKey,
    required bool selectable,
  }) = _PortableCollectionRowProjection;
}

@Freezed(map: FreezedMapOptions.none, when: FreezedWhenOptions.none)
abstract class PortableCollectionProjection
    with _$PortableCollectionProjection {
  factory PortableCollectionProjection({
    required skir.PresentationCollectionDefinition? definition,
    required List<PortableCollectionRowProjection> rows,
    String? problem,
  }) => PortableCollectionProjection._value(
    definition: definition,
    rows: List.unmodifiable(rows),
    problem: problem,
  );

  const factory PortableCollectionProjection._value({
    required skir.PresentationCollectionDefinition? definition,
    required List<PortableCollectionRowProjection> rows,
    required String? problem,
  }) = _PortableCollectionProjection;
}

/// One resource as presentations see it: its configured value, its evaluated
/// display, and the diagnostics that belong to it.
@freezed
abstract class PortableResourceProjection with _$PortableResourceProjection {
  const factory PortableResourceProjection({
    required skir.ResourceId resource,
    required skir.TypeSelection configuration,
    required skir.ResourceAppearance appearance,
    required skir.DataValue value,
    @Default([]) List<PortablePresentationDiagnostic> diagnostics,
    @Default(PortableDiagnosticFallback.presentation)
    PortableDiagnosticFallback diagnosticFallback,
  }) = _PortableResourceProjection;
}

abstract interface class PortableCollectionProjectionHost {
  /// The rows of the collection [sourceId] that [material] declares; [among]
  /// keeps the rows of those resources, where null keeps every row.
  PortableCollectionProjection projectCollection(
    String sourceId, {
    required skir.PresentationMaterial material,
    required PortableInvocationContext context,
    Set<skir.ResourceId>? among,
  });

  PortableResourceProjection? projectResource(
    skir.ResourceId resource, {
    required PortableInvocationContext context,
  });
}

@freezed
sealed class PortableLinkCounterpartRequest
    with _$PortableLinkCounterpartRequest {
  const factory PortableLinkCounterpartRequest.automatic() =
      PortableAutomaticCounterpart;
  const factory PortableLinkCounterpartRequest.existing(
    skir.LinkOccurrence occurrence,
  ) = PortableExistingCounterpart;
  const factory PortableLinkCounterpartRequest.created(
    PortableNewCounterpartChoice slot,
  ) = PortableCreatedCounterpart;
  const factory PortableLinkCounterpartRequest.collection(
    skir.ValueLocation containing,
  ) = PortableCollectionCounterpart;
}

abstract interface class PortableLinkHost {
  bool get canPrepareCounterpart;

  /// The names a person finds [resource] under, outermost first, such as the
  /// book and the chapter of a page. Empty for what lies in nothing.
  List<String> placeOf(skir.ResourceId resource);

  /// Every resource that links through one of [ends] to [target] or to one
  /// below it. One is below another that it links to through one of [through].
  Set<skir.ResourceId> whatLinksTo(
    skir.ResourceId target, {
    required Iterable<skir.EndpointId> ends,
    required Iterable<skir.EndpointId> through,
  });

  /// Searches the resources the link at [source] can select, which may be an
  /// item not written yet. [collection] keeps what that collection lets a
  /// creator choose. Null when no Realm can be asked.
  PortableLinkTargets? openLinkTargets(
    skir.ValueLocation source, {
    required skir.PublishedCollection? collection,
  });

  /// How the link at [source] can be made to each of [targets], in their
  /// order.
  PortableLinkPlanResult planLink(
    skir.ValueLocation source, {
    required Iterable<skir.ResourceId> targets,
    required PortableInvocationContext context,
  });

  /// Creates something new and links it through a new item of [collection]. Null
  /// where nothing new can be linked.
  Future<void> Function()? creationInto(skir.ValueLocation collection);

  /// Writes a link at [plan]. An item around it that is not there yet is added
  /// first.
  Future<PortablePresentationWriteResult> connectLink({
    required PortableLinkPlan plan,
    required PortableLinkTargetChoice target,
    required PortableLinkCounterpartRequest counterpart,
    required PortableInvocationContext context,
  });

  PortablePresentationWriteResult disconnectLink(
    skir.LinkOccurrence occurrence, {
    required PortableInvocationContext context,
  });
}

@freezed
abstract class PortableGraphPlacement with _$PortableGraphPlacement {
  const factory PortableGraphPlacement({
    required int x,
    required int y,
    required int width,
    required int height,
  }) = _PortableGraphPlacement;

  const PortableGraphPlacement._();

  bool overlaps(PortableGraphPlacement other) =>
      x < other.x + other.width &&
      other.x < x + width &&
      y < other.y + other.height &&
      other.y < y + height;
}

/// The part a resource has in what happens on its graph.
enum ResourceFlow {
  /// A chain leaves from it and nothing on the graph leads to it.
  begins,
  goesOn,

  /// It leads on in one of several ways.
  chooses,
}

/// One resource laid out by a resources element: the target of one link of the
/// bound field, with the link value the layout binds while ordering members.
@freezed
abstract class PortableResourceMember with _$PortableResourceMember {
  const factory PortableResourceMember({
    required skir.ResourceId resource,
    required skir.LinkOccurrence occurrence,
    required skir.DataValue link,
    required PortableResourceProjection resourceProjection,
    PortableGraphPlacement? graph,

    /// Whether what lies on it on the graph goes along with it.
    @Default(false) bool carries,

    /// Whether it is only there for the people who author.
    @Default(false) bool authoringOnly,
    @Default(ResourceFlow.goesOn) ResourceFlow flow,

    /// The fields through which it leads on, first the one it takes when all
    /// is well.
    @Default(<String>[]) List<String> exits,

    /// Whether this resource has its place somewhere else and is only shown
    /// here, because a link joins it to a member.
    @Default(false) bool visiting,
  }) = _PortableResourceMember;

  const PortableResourceMember._();

  skir.ResourceAppearance get appearance => resourceProjection.appearance;
}

/// A link from [source] to [target]. Several links can connect the same two
/// resources, so what tells them apart is [link], where each is stored.
@freezed
abstract class PortableResourceEdge with _$PortableResourceEdge {
  const factory PortableResourceEdge({
    required skir.ResourceId source,
    required skir.ResourceId target,
    required skir.ValueLocation link,

    /// The field of [source] that holds the link, and where in it the link is.
    /// Null when the link belongs to [target] or cannot be changed from here.
    String? outlet,
    skir.LinkOccurrence? at,

    /// How likely this one is among the others of its field, from 0 to 1.
    double? share,
  }) = _PortableResourceEdge;

  const PortableResourceEdge._();

  /// The same text for the same [link], and another for every other.
  String get id =>
      canonicalAuthoredValue(skir.DataValue.wrapValueLocation(link));
}

@freezed
sealed class PortableTimelinePlacement with _$PortableTimelinePlacement {
  const factory PortableTimelinePlacement.keyframe(int frame) =
      PortableTimelineKeyframe;
  const factory PortableTimelinePlacement.segment(
    int startFrame,
    int endFrame,
  ) = PortableTimelineSegment;
}

@Freezed(map: FreezedMapOptions.none, when: FreezedWhenOptions.none)
abstract class PortableTimelineCueProjection
    with _$PortableTimelineCueProjection {
  factory PortableTimelineCueProjection({
    required PortableResourceProjection resourceProjection,
    required PortableTimelinePlacement placement,
    required List<PortableTimelineCueProjection> children,
  }) => PortableTimelineCueProjection._value(
    resourceProjection: resourceProjection,
    placement: placement,
    children: List.unmodifiable(children),
  );

  const factory PortableTimelineCueProjection._value({
    required PortableResourceProjection resourceProjection,
    required PortableTimelinePlacement placement,
    required List<PortableTimelineCueProjection> children,
  }) = _PortableTimelineCueProjection;

  const PortableTimelineCueProjection._();

  skir.ResourceId get resource => resourceProjection.resource;
  skir.ResourceAppearance get appearance => resourceProjection.appearance;
}

/// The members of a resources binding in link order, the edges among them,
/// and for each member the owned resources it places on a timeline.
@Freezed(map: FreezedMapOptions.none, when: FreezedWhenOptions.none)
abstract class PortableResourcesProjection with _$PortableResourcesProjection {
  factory PortableResourcesProjection({
    required List<PortableResourceMember> members,
    required List<PortableResourceEdge> edges,
    required Map<skir.ResourceId, List<PortableTimelineCueProjection>> timeline,
    String? problem,
  }) => PortableResourcesProjection._value(
    members: List.unmodifiable(members),
    edges: List.unmodifiable(edges),
    timeline: {
      for (final entry in timeline.entries)
        entry.key: List.unmodifiable(entry.value),
    },
    problem: problem,
  );

  const factory PortableResourcesProjection._value({
    required List<PortableResourceMember> members,
    required List<PortableResourceEdge> edges,
    required Map<skir.ResourceId, List<PortableTimelineCueProjection>> timeline,
    required String? problem,
  }) = _PortableResourcesProjection;
}

final class PortableGraphPositionChange {
  const PortableGraphPositionChange(this.resource, this.x, this.y);

  final skir.ResourceId resource;
  final int x;
  final int y;
}

final class PortableGraphSizeChange {
  const PortableGraphSizeChange(this.resource, this.width, this.height);

  final skir.ResourceId resource;
  final int width;
  final int height;
}

final class PortableTimelineChange {
  const PortableTimelineChange(
    this.resource,
    this.startFrame,
    this.endFrame, {
    this.owner,
  });

  final skir.ResourceId resource;
  final int startFrame;
  final int endFrame;

  /// The resource it goes to, or null when it stays with its owner.
  final skir.ResourceId? owner;
}

/// Lays out the resources of a bound link field for every resources layout.
/// Members are the link targets of the bound field; geometry writes go to each
/// member's published placement field.
abstract interface class PortableResourcesHost {
  /// The members of [source], with [arrivals] after them as if they were linked
  /// there already.
  PortableResourcesProjection projectResources(
    skir.BindingRef source, {
    required PortableInvocationContext context,
    List<skir.ResourceId> arrivals = const [],
  });

  /// Where [resource] stands on its graph, whichever that is, or null when it
  /// stands on none.
  PortableGraphPlacement? graphPlacementOf(skir.ResourceId resource);

  PortablePresentationWriteResult moveGraphNodes(
    List<PortableGraphPositionChange> changes, {
    required PortableInvocationContext context,
  });

  PortablePresentationWriteResult resizeGraphNodes(
    List<PortableGraphSizeChange> changes, {
    required PortableInvocationContext context,
  });

  PortablePresentationWriteResult moveTimelineElements(
    List<PortableTimelineChange> changes, {
    required PortableInvocationContext context,
  });

  /// Whether [owner] has a field that can hold [resource] as its own.
  bool canOwn(skir.ResourceId owner, skir.ResourceId resource);
}
