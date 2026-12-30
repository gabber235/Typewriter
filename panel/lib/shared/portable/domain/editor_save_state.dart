import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "editor_save_state.freezed.dart";

/// Preserves the three values needed to resolve a path conflict.
///
/// `base` is the common canonical value, `local` is the draft choice, and
/// `remote` is the newer canonical choice. Keeping all three lets a caller
/// choose deliberately instead of losing the evidence that caused the
/// conflict.
@freezed
abstract class EditorPathConflict with _$EditorPathConflict {
  const factory EditorPathConflict({
    required skir.DataValue base,
    required skir.DataValue local,
    required skir.DataValue remote,
  }) = _EditorPathConflict;
}

/// Owns one reversible local interaction before it becomes persistence work.
///
/// `commit` releases the interaction gate and leaves the resulting draft for
/// the editor owner's save policy. It does not itself guarantee persistence.
/// `cancel` restores the interaction's local boundary. Overlapping sessions
/// are resolved by the owner so only one session controls a path.
abstract interface class EditorInteractionSession {
  skir.ValuePath get path;

  bool get active;

  Future<void> commit();

  void cancel();
}
