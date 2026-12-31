import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "surface_sketch.freezed.dart";

/// One thing on a [SurfaceSketch].
@freezed
abstract class SketchMark with _$SketchMark {
  const factory SketchMark({
    /// The color it has on the surface, or null when it has none of its own.
    Color? color,

    /// Whether the sketch is about this one.
    @Default(false) bool chosen,
  }) = _SketchMark;
}

/// A card on a canvas, in the grid of that canvas.
@freezed
abstract class SketchCard with _$SketchCard {
  const factory SketchCard({required Rect at, required SketchMark mark}) =
      _SketchCard;
}

/// A block on a row, in frames. One that has no length is a moment.
@freezed
abstract class SketchBlock with _$SketchBlock {
  const factory SketchBlock({
    required int from,
    required int to,
    required SketchMark mark,
  }) = _SketchBlock;
}

/// A line of text. [name] and [value] tell how long they are, from 0 to 1.
@freezed
abstract class SketchLine with _$SketchLine {
  const factory SketchLine({
    required double name,
    required SketchMark mark,

    /// Null for a line that is only a name.
    double? value,
    @Default(0) int depth,
  }) = _SketchLine;
}

/// What a surface looks like from afar, which is how a person remembers it. The
/// layout a type declares for its surface decides which of these it is.
@freezed
sealed class SurfaceSketch with _$SurfaceSketch {
  const factory SurfaceSketch.canvas(List<SketchCard> cards) = CanvasSketch;
  const factory SurfaceSketch.timeline(List<List<SketchBlock>> rows) =
      TimelineSketch;
  const factory SurfaceSketch.grid(List<SketchMark> cards) = GridSketch;
  const factory SurfaceSketch.lines(List<SketchLine> lines) = LinesSketch;

  const SurfaceSketch._();

  /// More lines than this say nothing more from afar.
  static const _lines = 8;

  /// The surface of [resource] in [document] with [chosen] on it, or null when
  /// there is nothing on it to draw.
  static SurfaceSketch? of(
    AuthoringDocument document,
    skir.ResourceId resource, {
    Iterable<skir.ResourceId> chosen = const [],
  }) {
    final record = document.resource(resource);
    if (record == null) return null;
    final sketch = switch (document.shownOn(resource)) {
      final shown? => _membersOf(document, resource, shown, chosen.toSet()),
      null => _form(document, record),
    };
    return sketch.isEmpty ? null : sketch;
  }

  bool get isEmpty => switch (this) {
    CanvasSketch(:final cards) => cards.isEmpty,
    TimelineSketch(:final rows) => rows.isEmpty,
    GridSketch(:final cards) => cards.isEmpty,
    LinesSketch(:final lines) => lines.isEmpty,
  };

  static SurfaceSketch _membersOf(
    AuthoringDocument document,
    skir.ResourceId resource,
    skir.ResourcesElement shown,
    Set<skir.ResourceId> chosen,
  ) {
    final catalog = document.catalog;
    final members = [
      for (final id in document.linkedInOrder(
        skir.ValueLocation(
          resource: resource,
          path: shown.control.binding.path,
        ),
      ))
        if (document.resource(id) case final record?
            when catalog.shows(shown, record.configuration))
          (id: id, record: record),
    ];
    SketchMark markOf(skir.ResourceId id, skir.AuthoringRecord record) =>
        SketchMark(
          color: catalog.appearanceOf(record).accentColor,
          chosen: chosen.contains(id),
        );
    double lengthOf(skir.AuthoringRecord record) =>
        _long(catalog.appearanceOf(record).name.length, 32);

    switch (shown.layout) {
      case skir.ResourcesLayout_graphWrapper():
        return SurfaceSketch.canvas([
          for (final (:id, :record) in members)
            if (record.graphRect(catalog) case final at?)
              SketchCard(
                at: Rect.fromLTWH(
                  at.x.toDouble(),
                  at.y.toDouble(),
                  at.width.toDouble(),
                  at.height.toDouble(),
                ),
                mark: markOf(id, record),
              ),
        ]);
      case skir.ResourcesLayout_timelineWrapper():
        return SurfaceSketch.timeline([
          for (final (:id, record: _) in members)
            [
              for (final on in document.relations.ownedBy(id))
                if (document.resource(on) case final record?)
                  if (record.placement(catalog) case ReadyPlacement(
                    :final placement,
                  ))
                    if (switch (placement) {
                          TimelineSegmentPlacement(
                            :final startFrame,
                            :final endFrame,
                          ) =>
                            (startFrame, endFrame),
                          TimelineKeyframePlacement(:final frame) => (
                            frame,
                            frame,
                          ),
                          _ => null,
                        }
                        case (final from, final to))
                      SketchBlock(from: from, to: to, mark: markOf(on, record)),
            ],
        ]);
      case skir.ResourcesLayout_gridWrapper():
        return SurfaceSketch.grid([
          for (final (:id, :record) in members) markOf(id, record),
        ]);
      case skir.ResourcesLayout_treeWrapper(:final value):
        return SurfaceSketch.lines([
          for (final (:id, :record) in members.take(_lines))
            SketchLine(
              name: lengthOf(record),
              mark: markOf(id, record),
              depth: (document.textAt(id, value.path) ?? "")
                  .split(".")
                  .where((it) => it.isNotEmpty)
                  .length,
            ),
        ]);
      default:
        return SurfaceSketch.lines([
          for (final (:id, :record) in members.take(_lines))
            SketchLine(name: lengthOf(record), mark: markOf(id, record)),
        ]);
    }
  }

  static SurfaceSketch _form(
    AuthoringDocument document,
    skir.AuthoringRecord record,
  ) {
    final placement = switch (document.catalog
        .placementField(record.configuration)
        ?.segments
        .firstOrNull) {
      skir.PathSegment_fieldWrapper(:final value) => value.name,
      _ => null,
    };
    Color? colorOf(skir.DataValue value) => switch (value.authoredLink) {
      final link? => switch (document.resource(link.target.resource)) {
        final record? => document.catalog.appearanceOf(record).accentColor,
        null => null,
      },
      null => null,
    };
    final lines = <SketchLine>[];
    for (final field in record.fields) {
      if (field.name == placement) continue;
      final items = field.value.authoredItems?.toList();
      lines.add(
        SketchLine(
          name: _long(field.name.length, 20),
          value: items == null ? _long(_lengthOf(field.value), 60) : null,
          mark: SketchMark(color: colorOf(field.value)),
        ),
      );
      for (final item in items ?? const <skir.ListItem>[]) {
        lines.add(
          SketchLine(
            name: 0,
            value: _long(_lengthOf(item.value), 60),
            mark: SketchMark(color: colorOf(item.value)),
            depth: 1,
          ),
        );
      }
    }
    return SurfaceSketch.lines(lines.take(_lines).toList());
  }

  /// How much of a line [letters] take when [most] fill it.
  static double _long(int letters, int most) =>
      clampDouble(letters / most, 0.12, 1);

  static int _lengthOf(skir.DataValue value) {
    if (value.authoredString case final text?) return text.length;
    if (value.authoredInteger case final number?) return "$number".length;
    if (value.authoredLink != null) return 16;
    if (value.authoredItems case final items?) {
      return items.map((it) => _lengthOf(it.value)).sum;
    }
    if (value.authoredRecord case final record?) {
      return record.fields.map((it) => _lengthOf(it.value)).sum;
    }
    return 4;
  }
}

extension on skir.PresentationNode {
  /// The first collection of resources this shows, however deep it is.
  skir.ResourcesElement? get anyResources => switch (element) {
    skir.PresentationElement_resourcesWrapper(:final value) => value,
    _ =>
      presentationBodyNodes
          .map((node) => node.anyResources)
          .nonNulls
          .firstOrNull,
  };
}

extension SurfaceResources on AuthoringDocument {
  /// The resources that the workspace of [page] lays out, or null when it has
  /// none that does.
  skir.ResourcesElement? shownOn(skir.ResourceId page) =>
      switch (resource(page)) {
        final record? => switch (catalog.selectPresentation(
          record.configuration,
          skir.PresentationRole.workspace,
        )) {
          SelectedEditorPresentation(
            resolvedRole: skir.PresentationRole.workspace,
            :final material,
          ) =>
            material.layout.anyResources,
          _ => null,
        },
        null => null,
      };
}

extension on AuthoringDocument {
  /// What is linked at [location]: first in the order of its list, then what
  /// only the other end tells about.
  Set<skir.ResourceId> linkedInOrder(skir.ValueLocation location) {
    final items = switch (resource(location.resource)?.readAt(location.path)) {
      PortablePathValue(:final value) => value.authoredItems,
      _ => null,
    };
    return {
      for (final item in items ?? const <skir.ListItem>[])
        ?item.value.authoredLink?.target.resource,
      ...linkedAt(location),
    };
  }
}
