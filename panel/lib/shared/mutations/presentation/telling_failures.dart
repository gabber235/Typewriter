import "package:typewriter_panel/typewriter_panel.dart";

/// Runs an [action] whose failure is told once, by [place]: the button or field
/// that started it. It does not come back in the unsaved work.
///
/// ```dart
/// onPressed: () => tellingFailures(
///   context,
///   (told) => organizations.createOrganization(name: name, told: told),
///   unsure: "It is not sure that $name was created.",
/// )
/// ```
///
/// The failure is thrown as a [ToldFailure], which a [Button] shows by itself.
/// When a person no longer sees [place] by then, a notice tells it instead.
/// [unsure] is for when no answer came: it says what may have happened, and how
/// to find out.
///
/// With [placeStays] false, [place] goes away before the answer comes, so a
/// notice always tells it.
Future<T> tellingFailures<T>(
  BuildContext place,
  Future<T> Function(ToldFailures told) action, {
  required String unsure,
  bool placeStays = true,
}) async {
  final notices = Notices.of(place);
  try {
    return await action(const ToldFailures());
  } on Exception catch (error, stackTrace) {
    final failure = error is ToldFailure ? error : ToldFailure(unsure);
    if (!placeStays || !place.mounted || !_inUse(place)) {
      notices.problem(failure.message);
    }
    Error.throwWithStackTrace(failure, stackTrace);
  }
}

/// Whether a person still has [place] in front of them: no other page lies over
/// its own, which would hold it still, and it is not on its way out.
bool _inUse(BuildContext place) {
  if (!TickerMode.getValuesNotifier(place).value.enabled) return false;
  var stays = true;
  place.visitAncestorElements((around) {
    if (around.widget case ExcludeInteraction(excluding: true)) stays = false;
    return stays;
  });
  return stays;
}
