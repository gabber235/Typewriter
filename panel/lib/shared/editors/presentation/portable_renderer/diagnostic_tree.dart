part of "../portable_presentation_renderer.dart";

enum PortableDiagnosticNodeKind { control, header, source }

@freezed
abstract class PortableDiagnosticObservation
    with _$PortableDiagnosticObservation {
  const factory PortableDiagnosticObservation({
    required PortableDiagnosticTarget target,
    required skir.DataValue? value,
  }) = _PortableDiagnosticObservation;
  const PortableDiagnosticObservation._();

  PortableDiagnosticObservation? resolve(PortableDiagnosticTarget descendant) {
    if (!descendant.isAtOrBelow(target)) return null;
    return PortableDiagnosticObservation(
      target: descendant,
      value: value?.editorValueAt(
        skir.ValuePath(
          segments: descendant.path.segments.skip(target.path.segments.length),
        ),
      ),
    );
  }
}

@freezed
abstract class PortableDiagnosticNode with _$PortableDiagnosticNode {
  const factory PortableDiagnosticNode({
    required PortableDiagnosticNodeKind kind,
    Object? parent,
    @Default([]) List<PortableDiagnosticObservation> observations,
    @Default([]) List<PortablePresentationDiagnostic> diagnostics,
    @Default(PortableDiagnosticFallback.presentation)
    PortableDiagnosticFallback diagnosticFallback,
  }) = _PortableDiagnosticNode;
  const PortableDiagnosticNode._();

  PortableDiagnosticTarget? get target => observations.firstOrNull?.target;
}

@freezed
abstract class PortableDiagnosticPresentation
    with _$PortableDiagnosticPresentation {
  const factory PortableDiagnosticPresentation({
    @Default({}) Map<Object, PortableDiagnosticNode> nodes,
  }) = _PortableDiagnosticPresentation;
  const PortableDiagnosticPresentation._();

  Iterable<Object> headerAncestors(Object id) sync* {
    var parent = nodes[id]?.parent;
    while (parent != null) {
      final node = nodes[parent];
      if (node == null) return;
      if (node.kind == PortableDiagnosticNodeKind.header) yield parent;
      parent = node.parent;
    }
  }

  PortableDiagnosticObservation? resolve(PortableDiagnosticTarget target) {
    final sources = [
      for (final node in nodes.values)
        if (node.kind == PortableDiagnosticNodeKind.source)
          ...node.observations,
    ];
    final controls = [
      for (final node in nodes.values)
        if (node.kind != PortableDiagnosticNodeKind.source)
          ...node.observations,
    ];
    return sources.resolveDiagnosticTarget(target) ??
        controls.resolveDiagnosticTarget(target);
  }
}

extension _PortableDiagnosticObservationLookup
    on List<PortableDiagnosticObservation> {
  PortableDiagnosticObservation? resolveDiagnosticTarget(
    PortableDiagnosticTarget target,
  ) {
    final candidates = where((item) => target.isAtOrBelow(item.target)).toList()
      ..sort(
        (a, b) => b.target.path.segments.length.compareTo(
          a.target.path.segments.length,
        ),
      );
    return candidates.firstOrNull?.resolve(target);
  }
}

extension _PortableDocumentDiagnosticObservations
    on PortablePresentationDocument {
  List<PortableDiagnosticObservation> get diagnosticObservations => [
    for (final entry in bindings.entries)
      PortableDiagnosticObservation(
        target: entry.value.location == null
            ? PortableDiagnosticTarget.binding(
                skir.BindingRef(bindingId: entry.key, path: editorRootPath),
              )
            : PortableDiagnosticTarget.value(entry.value.location!),
        value: entry.value.value,
      ),
  ];
}

/// Owns mounted diagnostic membership. Updates are visible in [snapshot]
/// immediately, while listener notifications coalesce after the current frame.
/// Operation and document state remain with their existing owners.
class PortableDiagnosticTree extends ChangeNotifier {
  final _nodes = <Object, PortableDiagnosticNode>{};
  bool _scheduled = false;
  bool _closed = false;
  PortableDiagnosticPresentation get snapshot =>
      PortableDiagnosticPresentation(nodes: Map.unmodifiable(_nodes));

  void update(Object id, PortableDiagnosticNode node) {
    if (_closed || _nodes[id] == node) return;
    _nodes[id] = node;
    _schedule();
  }

  void remove(Object id) {
    if (_closed || _nodes.remove(id) == null) return;
    _schedule();
  }

  void _schedule() {
    if (_closed || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_closed) notifyListeners();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _closed = true;
    _nodes.clear();
    super.dispose();
  }
}

/// Hands out where each diagnostic goes. Who shows a part of that hears only of
/// changes to that part, so a new problem draws nothing but its own place.
class PortableDiagnosticScope extends InheritedModel<Object> {
  const PortableDiagnosticScope({
    required this.tree,
    required this.placement,
    required super.child,
    super.key,
  });
  final PortableDiagnosticTree tree;
  final PortableDiagnosticPlacement placement;

  static bool isAround(BuildContext context) => _of(context, #tree) != null;

  static PortableDiagnosticTree treeOf(BuildContext context) =>
      _of(context, #tree)!.tree;

  /// What the anchor [owner] tells.
  static PortableDiagnosticSummary summaryOf(
    BuildContext context,
    Object owner,
  ) => _of(context, owner)!.placement.forAnchor(owner);

  /// What has no place of its own.
  static ({
    List<PortablePresentationDiagnostic> general,
    List<PortablePresentationDiagnostic> unplaced,
  })
  restOf(BuildContext context) {
    final placement = _of(context, #rest)!.placement;
    return (general: placement.general, unplaced: placement.unplaced);
  }

  static PortableDiagnosticScope? _of(BuildContext context, Object aspect) =>
      InheritedModel.inheritFrom<PortableDiagnosticScope>(
        context,
        aspect: aspect,
      );

  @override
  bool updateShouldNotify(PortableDiagnosticScope old) =>
      !identical(tree, old.tree) || placement != old.placement;

  @override
  bool updateShouldNotifyDependent(
    PortableDiagnosticScope old,
    Set<Object> dependencies,
  ) =>
      !identical(tree, old.tree) ||
      dependencies.any(
        (aspect) => switch (aspect) {
          #tree => false,
          #rest =>
            !listEquals(placement.general, old.placement.general) ||
                !listEquals(placement.unplaced, old.placement.unplaced),
          _ => placement.forAnchor(aspect) != old.placement.forAnchor(aspect),
        },
      );
}

class PortableDiagnosticSource extends StatelessWidget {
  const PortableDiagnosticSource({
    required this.diagnostics,
    required this.observations,
    required this.child,
    this.diagnosticFallback = PortableDiagnosticFallback.presentation,
    super.key,
  });
  final List<PortablePresentationDiagnostic> diagnostics;
  final PortableDiagnosticFallback diagnosticFallback;
  final List<PortableDiagnosticObservation> observations;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PortableDiagnosticAnchor(
      node: PortableDiagnosticNode(
        kind: PortableDiagnosticNodeKind.source,
        diagnostics: diagnostics,
        diagnosticFallback: diagnosticFallback,
        observations: observations,
      ),
      builder: (context, summary, owner) => child,
    );
  }
}

/// Owns diagnostic anchors for a passive copy rendered outside its editor.
/// Observes existing operation results without retiring or disposing them.
class PortableDiagnosticPreview extends HookWidget {
  const PortableDiagnosticPreview({
    required this.operations,
    required this.child,
    super.key,
  });

  final ValueListenable<PortableOperationState> operations;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tree = useMemoized(PortableDiagnosticTree.new);
    useEffect(() => tree.dispose, [tree]);
    useListenable(tree);
    useListenable(operations);
    return PortableDiagnosticScope(
      tree: tree,
      placement: PortableDiagnosticPlacement.route(
        diagnostics: const [],
        outcomes: operations.value.outcomes.values,
        presentation: tree.snapshot,
      ),
      child: child,
    );
  }
}

/// Owns presentation membership for either public renderer entry point.
/// Operation results stay with the caller and are never recreated by scope copies.
class _PortableDiagnosticBoundary extends HookWidget {
  const _PortableDiagnosticBoundary({
    required this.operations,
    required this.observations,
    required this.child,
    this.diagnostics = const [],
    this.diagnosticFallback = PortableDiagnosticFallback.presentation,
    super.key,
  });

  final PortableOperationResults operations;
  final List<PortableDiagnosticObservation> observations;
  final List<PortablePresentationDiagnostic> diagnostics;
  final PortableDiagnosticFallback diagnosticFallback;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tree = useMemoized(PortableDiagnosticTree.new);
    useEffect(() => tree.dispose, [tree]);
    final actions = useMemoized(_FieldActions.new);
    useEffect(() => actions.dispose, [actions]);
    useListenable(operations);
    useListenable(tree);
    final presentation = tree.snapshot;
    final obsolete = useMemoized(
      () => operations.value.obsoleteRequests(
        (target) =>
            observations.resolveDiagnosticTarget(target) ??
            presentation.resolve(target),
      ),
      [observations, operations.value, presentation],
    );
    useEffect(() {
      var active = true;
      if (obsolete.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (active) operations.retire(obsolete);
        });
      }
      return () {
        active = false;
      };
    }, [operations, obsolete]);
    final placement = useMemoized(
      () => PortableDiagnosticPlacement.route(
        diagnostics: diagnostics,
        diagnosticFallback: diagnosticFallback,
        outcomes: operations.value.outcomes.values.where(
          (outcome) => !obsolete.contains(outcome.request),
        ),
        presentation: presentation,
      ),
      [
        diagnostics,
        diagnosticFallback,
        operations.value,
        presentation,
        obsolete,
      ],
    );
    return PortableDiagnosticScope(
      tree: tree,
      placement: placement,
      child: _FieldActionsScope(actions: actions, child: child),
    );
  }
}
