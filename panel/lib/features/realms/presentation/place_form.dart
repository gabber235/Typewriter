import "package:typewriter_panel/typewriter_panel.dart";

part "place_form.g.dart";

/// The ways to keep places at hand that can be tried. One of them stays: the
/// others go with their file, their value here and their case in [PlaceBar],
/// [PlacePath] and [PlaceShortcuts].
enum PlaceForm {
  /// A row of pinned places above the page, each with its own key.
  tray(PlaceShelf.pinned),

  /// Everything that was opened, as tabs above the page.
  tabs(PlaceShelf.tabs),

  /// The same pins as [tray], out of sight until a person asks for them.
  board(PlaceShelf.pinned);

  const PlaceForm(this.shelf);

  final PlaceShelf shelf;
}

@riverpod
PlaceForm placeForm(Ref ref) => PlaceForm.tray;
