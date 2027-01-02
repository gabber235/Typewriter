part of "../portable_presentation_renderer.dart";

/// A part of a presentation that is drawn again only when something it reads of
/// its scope is different, such as one card or one field.
///
/// It stands between a presentation that an edit draws again and what is inside
/// it. Everything read through the scope that [builder] gets is remembered, for
/// the parts around this one as well. What does not come from the scope, such as
/// [PortablePresentationHost.placeOf], is asked with
/// [PortablePresentationParts.answer].
final class PortablePart extends StatefulWidget {
  const PortablePart({
    required this.scope,
    required this.builder,
    this.shows = const [],
    super.key,
  });

  final PortablePresentationScope scope;

  /// What [builder] uses besides the scope.
  final List<Object?> shows;
  final Widget Function(BuildContext context, PortablePresentationScope scope)
  builder;

  @override
  State<PortablePart> createState() => _PortablePartState();
}

class _PortablePartState extends State<PortablePart> {
  RememberedReads<PortablePresentationScope>? _reads;
  Widget? _drawn;

  /// What the host could do when this was drawn.
  Object? _offers;

  @override
  void didUpdateWidget(PortablePart old) {
    super.didUpdateWidget(old);
    final reads = _reads;
    if (reads == null ||
        !const DeepCollectionEquality().equals(widget.shows, old.shows) ||
        widget.scope.host?.capabilities.offers != _offers ||
        !widget.scope.standsLike(reads.now) ||
        !reads.follow(widget.scope)) {
      _drawn = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drawn = null;
  }

  @override
  void reassemble() {
    super.reassemble();
    _drawn = null;
  }

  @override
  Widget build(BuildContext context) {
    if (_drawn case final drawn?) return drawn;
    final reads = _reads = RememberedReads(widget.scope);
    _offers = widget.scope.host?.capabilities.offers;
    return _drawn = widget.builder(context, widget.scope.rememberedBy(reads));
  }
}

extension PortablePresentationParts on PortablePresentationScope {
  /// How [resource] names and marks itself, or null where nobody knows it.
  skir.ResourceAppearance? shownAppearanceOf(skir.ResourceId resource) =>
      answer((
        #shownAppearance,
        resource,
      ), () => _projected(resource)?.appearance);

  /// The type of [resource] with its arguments, or null where nobody knows it.
  skir.TypeSelection? shownTypeOf(skir.ResourceId resource) =>
      answer((#shownType, resource), () => _projected(resource)?.configuration);

  /// All that is shown of [resource], or null where nobody knows it.
  PortableResourceProjection? projectionOf(skir.ResourceId resource) =>
      answer((#projection, resource), () => _projected(resource));

  PortableResourceProjection? _projected(skir.ResourceId resource) =>
      switch (host) {
        final PortableCollectionProjectionHost host => host.projectResource(
          resource,
          context: invocation,
        ),
        _ => null,
      };

  /// Works [read] out as one answer, known by [key], for what is not read
  /// through the scope or for what only the outcome matters of.
  T answer<T>(Object key, T Function() read) => switch (reads) {
    final reads? => reads.note((
      #answer,
      key,
    ), () => reads.now.answer(key, read)),
    null => readAsOne(read),
  };

  /// This scope with everything that is read through it noted in [reads], of
  /// which it is the source now.
  PortablePresentationScope rememberedBy(
    RememberedReads<PortablePresentationScope> reads,
  ) => copyWith(
    reads: reads,
    bindings: bindings._rememberedBy(reads, #scope, () => reads.now.bindings),
    appearanceLayers: [
      for (final (index, layer) in appearanceLayers.indexed)
        layer.copyWith(
          bindings: layer.bindings._rememberedBy(
            reads,
            index,
            () => reads.now.appearanceLayers[index].bindings,
          ),
        ),
    ],
    queries: switch (queries) {
      PortableExpressionQueries(
        :final catalog,
        authored: final RememberedAuthoringView authored,
      ) =>
        PortableExpressionQueries(
          catalog: catalog,
          authored: authored.rememberedBy(
            reads,
            () => reads.now.queries!.authored!,
          ),
        ),
      final other => other,
    },
    resourceDiagnostics: (resource) => reads.note((
      #diagnostics,
      resource,
    ), () => reads.now.resourceDiagnostics(resource)),
    // What is done later is done by who stands around this now.
    projectedWriters: {
      for (final id in projectedWriters.keys)
        id: _laterWriter(() => reads.now.projectedWriters[id]!),
    },
    // What fills a slot brings along what nobody reads through this scope.
    slotBuilders: {
      for (final MapEntry(key: id, value: fill) in slotBuilders.entries)
        id: (scope) {
          reads.note((#slot, id), () => reads.now.slotBuilders[id]);
          return fill(scope);
        },
    },
    openResource: openResource == null
        ? null
        : (resource) => reads.now.openResource!(resource),
  );

  /// Whether everything that is not remembered one by one is as in [other].
  bool standsLike(PortablePresentationScope other) =>
      identical(this, other) ||
      const MapEquality<skir.ExpressionBindingId, PortableExpressionBinding>(
            values: _SameStanding(),
          ).equals(bindings, other.bindings) &&
          _standing == other._standing;

  /// The scope without what is remembered one by one and without what is called
  /// later, which the host and its capabilities answer for as they are then.
  PortablePresentationScope get _standing => copyWith(
    reads: null,
    bindings: const {},
    appearanceLayers: [
      for (final layer in appearanceLayers) layer.copyWith(bindings: const {}),
    ],
    queries: switch (queries?.authored) {
      RememberedAuthoringView() => null,
      _ => queries,
    },
    resourceDiagnostics: noResourceDiagnostics,
    projectedWriters: {for (final id in projectedWriters.keys) id: _noWriter},
    slotBuilders: {for (final id in slotBuilders.keys) id: _noSlot},
    watchSearch: null,
    reportStatus: null,
    openResource: openResource == null ? null : _noOpening,
  );
}

PortableBindingSetter _laterWriter(PortableBindingSetter Function() now) =>
    (reference, value, {reads = const []}) =>
        now()(reference, value, reads: reads);

FutureOr<PortablePresentationWriteResult> _noWriter(
  skir.BindingRef reference,
  skir.DataValue value, {
  Iterable<skir.ValueLocation> reads = const [],
}) => const PortablePresentationWriteApplied();

Widget _noSlot(PortablePresentationScope scope) => const SizedBox.shrink();

void _noOpening(skir.ResourceId resource) {}

extension on Map<skir.ExpressionBindingId, PortableExpressionBinding> {
  Map<skir.ExpressionBindingId, PortableExpressionBinding> _rememberedBy(
    RememberedReads<PortablePresentationScope> reads,
    Object source,
    Map<skir.ExpressionBindingId, PortableExpressionBinding> Function() now,
  ) => {
    for (final MapEntry(key: id, value: binding) in entries)
      id: binding.rememberedBy(reads, (source, id), () => now()[id]!),
  };
}

final class _SameStanding implements Equality<PortableExpressionBinding> {
  const _SameStanding();

  @override
  bool equals(
    PortableExpressionBinding left,
    PortableExpressionBinding right,
  ) => left.standsLike(right);

  @override
  int hash(PortableExpressionBinding binding) =>
      Object.hash(binding.location, binding.savedAt);

  @override
  bool isValidKey(Object? object) => object is PortableExpressionBinding;
}
