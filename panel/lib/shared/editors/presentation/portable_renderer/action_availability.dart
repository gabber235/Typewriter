part of "../portable_presentation_renderer.dart";

/// Builds a control with a scope that knows whether the events [actions] would
/// send can be sent now.
///
/// It asks only while it is mounted, and only about events whose values are all
/// there. Other actions need no question and leave [scope] as it is.
final class _EventAvailability extends HookWidget {
  const _EventAvailability({
    required this.actions,
    required this.scope,
    required this.builder,
  });

  final Iterable<skir.EditorAction> actions;
  final PortablePresentationScope scope;
  final Widget Function(PortablePresentationScope scope) builder;

  @override
  Widget build(BuildContext context) {
    final watch = scope.host?.capabilities.watchEvent;
    final events = <skir.DataValue>{
      if (scope.enabled)
        for (final action in actions)
          if (action case skir.EditorAction_emitWrapper(:final value))
            if (value.read(scope.evaluate) case PortableEventReady(
              :final event,
            ))
              event,
    };
    // An answer is about one event, so other events start without any.
    final known = useMemoized(
      () => ValueNotifier(const <skir.DataValue, ActionAvailability>{}),
      [watch, ...events],
    );
    useListenable(known);
    useEffect(() {
      final asking = [
        if (watch != null)
          for (final event in events)
            watch(
              event,
            ).listen((answer) => known.value = {...known.value, event: answer}),
      ];
      return () {
        for (final question in asking) {
          unawaited(question.cancel());
        }
        known.dispose();
      };
    }, [known]);
    return builder(
      events.isEmpty ? scope : scope.copyWith(eventAvailability: known.value),
    );
  }
}
