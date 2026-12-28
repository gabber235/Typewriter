import "package:file_selector/file_selector.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Pictures from the computer Widgetbook runs on. Storing one [takes] a moment
/// and keeps it in its own address, or [fails].
final class ComputerPictures implements OwnPictures {
  const ComputerPictures({required this.takes, this.fails = false});

  final Duration takes;
  final bool fails;

  @override
  Future<PictureFile?> choose() async {
    // Every kind can be chosen, so the story also shows a file that is none.
    final file = await openFile();
    if (file == null) return null;
    return PictureFile(name: file.name, bytes: await file.readAsBytes());
  }

  @override
  Future<String> store(Uint8List png) async {
    await Future<void>.delayed(takes);
    if (fails) throw StateError("The story stores nothing");
    return Uri.dataFromBytes(png, mimeType: "image/png").toString();
  }
}
