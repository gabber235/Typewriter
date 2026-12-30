import "package:typewriter_panel/typewriter_panel.dart";

/// Lets the carriers that would take in what a hand holds come up on [hold], and
/// go down again when the hand goes on. It returns how to say which ones do.
ValueSetter<Set<GraphIdentifier>> useGroundGlow(ValueNotifier<GraphHold> hold) {
  final still = useRef(false)
    ..value = MediaQuery.disableAnimationsOf(useContext());
  final clock = useAnimationController(
    duration: const Duration(milliseconds: 160),
    initialValue: 1,
  );
  final goal = useRef(const <GraphIdentifier>{});
  final before = useRef(const <GraphIdentifier, double>{});
  void show() {
    final t = Curves.easeOut.transform(clock.value);
    hold.value = hold.value.copyWith(
      grounds: {
        for (final id in {...before.value.keys, ...goal.value})
          if (lerpDouble(
                before.value[id] ?? 0,
                goal.value.contains(id) ? 1 : 0,
                t,
              )
              case final shown? when shown > 0)
            id: shown,
      },
    );
  }

  useEffect(() {
    clock.addListener(show);
    return () => clock.removeListener(show);
  }, [clock]);
  return (grounds) {
    if (setEquals(grounds, goal.value)) return;
    before.value = hold.value.grounds;
    goal.value = grounds;
    if (still.value) {
      clock.value = 1;
      return show();
    }
    unawaited(clock.forward(from: 0));
  };
}
