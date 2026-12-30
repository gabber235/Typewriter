import "package:typewriter_panel/typewriter_panel.dart";

/// The smallest picture there is.
final onePixelPng = base64Decode(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=",
);

/// A person who always chooses the same file, and a place that stores it under
/// one [address].
final class FakeOwnPictures implements OwnPictures {
  FakeOwnPictures(this.name, List<int> bytes)
    : bytes = Uint8List.fromList(bytes);

  final String name;
  final Uint8List bytes;
  final address = "https://api.dicebear.com/own";

  /// How many times storing fails before it works.
  int failures = 0;

  /// How many times a picture was stored.
  int stored = 0;

  @override
  Future<PickedFile?> choose() async =>
      PickedFile(name: name, read: () async => bytes);

  @override
  Future<String> store(Uint8List png) async {
    if (failures-- > 0) throw StateError("Nothing stores it");
    stored++;
    return address;
  }
}
