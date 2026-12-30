import "package:typewriter_panel/typewriter_panel.dart";

/// Whether [waiting] has lasted for [patience].
///
/// Most answers come sooner, so what was there before can stay until then
/// instead of making place for a message nobody can read in that time. The wait
/// starts anew when it is [about] something else.
bool useOverdue({
  required bool waiting,
  Object? about,
  Duration patience = const Duration(milliseconds: 400),
}) {
  final overdue = useState(false);
  useEffect(() {
    overdue.value = false;
    if (!waiting) return null;
    final timer = Timer(patience, () => overdue.value = true);
    return timer.cancel;
  }, [waiting, about, patience]);
  return waiting && overdue.value;
}
