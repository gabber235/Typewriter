part of "../portable_presentation_renderer.dart";

/// Brings the actions of a value to the line with the name of its field,
/// wherever in the presentation they are written.
///
/// A type says what can be done with its values without knowing what the field
/// around one is called, so neither of the two can place the other.
class _FieldActions extends ChangeNotifier {
  final _lines = <PortableDiagnosticTarget, int>{};
  final _offers = <PortableDiagnosticTarget, Map<Object, Widget>>{};
  bool _disposed = false;

  static _FieldActions? _maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_FieldActionsScope>()?.actions;

  bool hasLineFor(PortableDiagnosticTarget target) =>
      _lines.containsKey(target);

  Map<Object, Widget>? offeredFor(PortableDiagnosticTarget target) =>
      _offers[target];

  void addLine(PortableDiagnosticTarget target) {
    _lines.update(target, (count) => count + 1, ifAbsent: () => 1);
    _told();
  }

  void removeLine(PortableDiagnosticTarget target) {
    final left = (_lines[target] ?? 1) - 1;
    left > 0 ? _lines[target] = left : _lines.remove(target);
    _told();
  }

  void offer(PortableDiagnosticTarget target, Object by, Widget actions) {
    _offers[target] = {...?_offers[target], by: actions};
    _told();
  }

  void withdraw(PortableDiagnosticTarget target, Object by) {
    final left = {...?_offers[target]}..remove(by);
    left.isEmpty ? _offers.remove(target) : _offers[target] = left;
    _told();
  }

  /// Fields and actions come and go while the tree is built.
  void _told() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_disposed) notifyListeners();
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _FieldActionsScope extends InheritedWidget {
  const _FieldActionsScope({required this.actions, required super.child});

  final _FieldActions actions;

  @override
  bool updateShouldNotify(_FieldActionsScope old) => actions != old.actions;
}

/// The actions of the value at [target], at the end of the line with its name.
class _ActionsOfField extends HookWidget {
  const _ActionsOfField(this.target);

  final PortableDiagnosticTarget target;

  @override
  Widget build(BuildContext context) {
    final actions = _FieldActions._maybeOf(context);
    useEffect(() {
      actions?.addLine(target);
      return () => actions?.removeLine(target);
    }, [actions, target]);
    final offered = useListenableSelector(
      actions,
      () => actions?.offeredFor(target),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final MapEntry(:key, :value) in {...?offered}.entries)
          Padding(
            key: ObjectKey(key),
            padding: EdgeInsetsDirectional.only(start: context.spacing.space1),
            child: value,
          ),
      ],
    );
  }
}

/// Offers [child] to the line with the name of the value at [target], and shows
/// it right here when nothing names that.
class _OfferedActions extends HookWidget {
  const _OfferedActions({required this.target, required this.child});

  final PortableDiagnosticTarget target;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final actions = _FieldActions._maybeOf(context);
    final by = useMemoized(Object.new);
    useEffect(() {
      actions?.offer(target, by, child);
      return null;
    }, [actions, target, child]);
    useEffect(
      () =>
          () => actions?.withdraw(target, by),
      [actions, target],
    );
    // Only after the first frame it is known which fields there are.
    final settled = useState(actions == null);
    final placed = useListenableSelector(
      actions,
      () => actions?.hasLineFor(target) ?? false,
    );
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) settled.value = true;
      });
      return null;
    }, const []);
    if (placed || !settled.value) return const SizedBox.shrink();
    return Align(alignment: AlignmentDirectional.centerEnd, child: child);
  }
}

extension _PortableFieldActionsRendering on PortablePresentationNodeRenderer {
  Widget _renderFieldActions(
    skir.ActionsElement element,
    PortablePresentationScope childScope,
  ) => _EventAvailability(
    actions: [for (final item in element.items) item.action],
    scope: childScope,
    builder: (scope) => Builder(
      builder: (context) => _OfferedActions(
        target: scope.diagnosticTarget(_shownAt(element.binding, scope)),
        child: UnfoldingActions(
          label: element.binding.path.said.nullIfEmpty,
          actions: [
            for (final item in element.items)
              _unfoldingAction(context, item, scope),
          ],
        ),
      ),
    ),
  );

  UnfoldingAction _unfoldingAction(
    BuildContext context,
    skir.SecondaryAction item,
    PortablePresentationScope scope,
  ) {
    final label = _actionText(scope, item.label)!;
    final consequence = scope.consequenceOf(item.consequence);
    return UnfoldingAction(
      label: label,
      icon: Icones(_actionText(scope, item.icon)),
      reason: scope.unavailableReasonOf(item.action),
      color: _consequenceColor(context, consequence),
      hold: consequence?.pressHold(),
      onPressed: scope.canExecuteActionFor(item.action)
          ? (context) => scope.press(
              context,
              item.action,
              label: label,
              consequence: consequence,
            )
          : null,
    );
  }

  /// Where the value at [reference] is edited: a variable with a plain value
  /// shows as just that value.
  skir.BindingRef _shownAt(
    skir.BindingRef reference,
    PortablePresentationScope scope,
  ) => switch (scope.position(reference)) {
    final position?
        when position.schema.varUse != null && !position.holdsFormula =>
      reference._field("value"),
    _ => reference,
  };
}
