part of "../portable_presentation_renderer.dart";

const _noGame = "No game server can be reached from here";

extension _PortableLiveRendering on PortablePresentationNodeRenderer {
  /// Shows a live value only for the keys the scope has now. While one is
  /// missing nothing is asked, so no value of an earlier key can stay behind.
  Widget _renderLive(
    skir.LiveElement element,
    PortablePresentationScope childScope,
  ) {
    final live = childScope.host?.capabilities.live;
    if (live == null) return element._unavailable(childScope, _noGame);
    final bound = <skir.FieldValue>[];
    for (final key in element.keys) {
      switch (childScope.evaluate(key.value)) {
        case PortableExpressionAvailable(:final value)
            when value != skir.DataValue.unfilled:
          bound.add(skir.FieldValue(name: key.name, value: value));
        case PortableExpressionFailed(:final message):
          return element._unavailable(childScope, message);
        default:
          return element._unavailable(
            childScope,
            childScope._readsTarget(key.value)
                ? "Choose a player first"
                : "The value of ${key.name} is missing",
          );
      }
    }
    return live.watch(
      skir.WatchedValues(id: "live", type: element.type, bound: bound),
      (context, state) => element._render(childScope, state),
    );
  }

  Widget _renderPicks(
    skir.PicksElement element,
    PortablePresentationScope childScope,
  ) {
    final live = childScope.host?.capabilities.live;
    if (live == null) return const _LiveText(_noGame);
    return live.follow([
      for (final handler in element.handlers) handler.event,
    ], (event) => childScope._react(element, event));
  }
}

extension on skir.LiveElement {
  Widget _render(PortablePresentationScope scope, skir.WatchedState state) {
    switch (state) {
      case skir.WatchedState_unavailableWrapper(:final value):
        return _unavailable(scope, value.message);
      case skir.WatchedState_presentWrapper(value: final held):
        if (held.isEmpty) return _node(absent, scope);
        if (!held.every((it) => scope._admits(type, it.value))) {
          return _unavailable(
            scope,
            "The server sent a value this panel cannot read",
          );
        }
        return _node(present, scope.declare(valueBinding, _shown(held)));
      default:
        return switch (loading) {
          final node? => _node(node, scope),
          null => const _LiveText("Reading from the game"),
        };
    }
  }

  /// Two engines can both hold a value while a player moves between them. The
  /// newest one is theirs now.
  skir.DataValue _shown(Iterable<skir.WatchedValue> held) =>
      cardinality == skir.LiveCardinality.all
      ? skir.DataValue.createListValue(
          items: [
            for (final (index, it) in held.indexed)
              skir.ListItem(
                id: skir.ItemId(value: "$index"),
                value: it.value,
              ),
          ],
        )
      : held.reduce((a, b) => b.since.isAfter(a.since) ? b : a).value;

  Widget _unavailable(PortablePresentationScope scope, String reason) =>
      switch (unavailable) {
        final node? => _node(
          node,
          scope.declare(reasonBinding, skir.DataValue.wrapStringValue(reason)),
        ),
        null => _LiveText(reason),
      };

  Widget _node(skir.PresentationNode node, PortablePresentationScope scope) =>
      PortablePresentationNodeRenderer(node: node, scope: scope);
}

extension on PortablePresentationScope {
  bool _admits(skir.TypeDefinitionId type, skir.DataValue value) =>
      (queries?.catalog ?? catalog ?? host?.document.catalog)
          ?.admitsPortableValue(
            skir.TypeUse.createNamed(definition: type, arguments: const []),
            value,
          ) ??
      false;

  /// Does what the pane declared for [event], and nothing for any other.
  void _react(skir.PicksElement element, skir.DataValue event) {
    if (!enabled || event is! skir.DataValue_namedWrapper) return;
    final type = event.value.actualType.definition;
    final handler = element.handlers.firstWhereOrNull((it) => it.event == type);
    if (handler == null || !_admits(type, event)) return;
    final picked = declare(handler.eventBinding, event);
    switch (handler.reaction) {
      case skir.PickReaction_navigateWrapper(:final value):
        if (picked.evaluate(value.resource) is! PortableExpressionAvailable) {
          return;
        }
        unawaited(picked.executeAction(skir.EditorAction.wrapNavigate(value)));
      case skir.PickReaction_notifyWrapper(:final value):
        final message = _string(picked, value);
        if (message case _ResolvedValue(value: final text)) {
          operations.onStatus?.call(text);
        }
      default:
    }
  }
}

class _LiveText extends StatelessWidget {
  const _LiveText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Text(
    message,
    style: context.theme.textTheme.bodyMedium?.copyWith(
      color: context.colors.contentSecondary,
    ),
  );
}
