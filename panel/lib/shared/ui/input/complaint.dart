import "package:typewriter_panel/typewriter_panel.dart";

/// Decides when a field may tell what is wrong with it.
///
/// Nobody wants to be corrected halfway a word, so a new problem waits until a
/// person leaves the field, presses Enter or stops typing for a moment. A
/// problem that was told stays, follows what is typed, and goes the moment it
/// is solved. Coming back to the field changes nothing about it.
final class Complaint {
  Complaint._(this._told);

  final ValueNotifier<bool> _told;
  Timer? _pause;

  static const _patience = Duration(seconds: 1);

  /// The part of [problem] a person may see now.
  String? shown(String? problem) => _told.value ? problem : null;

  /// The person typed, which left the field [wrong] or not.
  void typed({required bool wrong}) {
    _pause?.cancel();
    if (!wrong) {
      _told.value = false;
    } else if (!_told.value) {
      _pause = Timer(_patience, tell);
    }
  }

  /// The person is done for now, so whatever is wrong shows.
  void tell() {
    _pause?.cancel();
    _told.value = true;
  }

  void forget() {
    _pause?.cancel();
    _told.value = false;
  }
}

Complaint useComplaint() {
  final told = useState(false);
  final complaint = useMemoized(() => Complaint._(told));
  useEffect(
    () =>
        () => complaint._pause?.cancel(),
    [complaint],
  );
  return complaint;
}
