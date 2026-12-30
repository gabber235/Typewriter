import "package:typewriter_panel/typewriter_panel.dart";

/// Runs [onChange] whenever a key goes down or comes up, for a gesture that a
/// [HeldCommand] changes while the pointer stands still.
void useHeldChange(VoidCallback onChange) {
  final latest = useRef(onChange)..value = onChange;
  useEffect(() {
    bool follow(KeyEvent _) {
      latest.value();
      return false;
    }

    HardwareKeyboard.instance.addHandler(follow);
    return () => HardwareKeyboard.instance.removeHandler(follow);
  }, const []);
}
