import "package:typewriter_panel/typewriter_panel.dart";

part "file_drags.g.dart";

/// A file a person gave to the panel, by choosing it or by dropping it.
@immutable
final class PickedFile {
  const PickedFile({required this.name, required this.read});

  final String name;
  final Future<Uint8List> Function() read;
}

/// What happens to files that a person drags over the window from another
/// program.
sealed class FileDrag {
  const FileDrag();
}

/// They are over the window and not let go yet.
final class FilesOver extends FileDrag {
  const FilesOver();
}

/// They left the window again.
final class FilesGone extends FileDrag {
  const FilesGone();
}

/// The person let go of them.
final class FilesDropped extends FileDrag {
  const FilesDropped(this.files);

  final List<PickedFile> files;
}

/// Passes on what files do over the panel. [FileDragsRegion] tells it, and
/// [useFileDrop] hears it.
@Riverpod(keepAlive: true)
class FileDrags extends _$FileDrags {
  final _drags = StreamController<FileDrag>.broadcast(sync: true);

  @override
  Raw<Stream<FileDrag>> build() {
    ref.onDispose(() => unawaited(_drags.close()));
    return _drags.stream;
  }

  void tell(FileDrag drag) => _drags.add(drag);
}

/// Hears the files a person drags over [child] from another program, on macOS,
/// Windows, Linux and the web. The panel has one, around all of it.
class FileDragsRegion extends HookConsumerWidget {
  const FileDragsRegion({required this.child, super.key});

  final Widget child;

  /// A browser says that they left between any two parts of its page.
  static const _leaves = Duration(milliseconds: 100);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final leaving = useRef<Timer?>(null);
    useEffect(
      () =>
          () => leaving.value?.cancel(),
      const [],
    );
    void tell(FileDrag drag) {
      leaving.value?.cancel();
      ref.read(fileDragsProvider.notifier).tell(drag);
    }

    return DropTarget(
      onDragEntered: (_) => tell(const FilesOver()),
      onDragExited: (_) {
        leaving.value?.cancel();
        leaving.value = Timer(_leaves, () => tell(const FilesGone()));
      },
      onDragDone: (drop) =>
          tell(FilesDropped([for (final file in drop.files) _pickedOf(file)])),
      child: child,
    );
  }
}

PickedFile _pickedOf(DropItem file) => PickedFile(
  name: file.name,
  read: () async {
    // Without this a sandboxed macOS app may not read a file it was given.
    final bookmark = file.extraAppleBookmark ?? Uint8List(0);
    final window = DesktopDrop.instance;
    final opened =
        bookmark.isNotEmpty &&
        await window.startAccessingSecurityScopedResource(bookmark: bookmark);
    try {
      return await file.readAsBytes();
    } finally {
      if (opened) {
        await window.stopAccessingSecurityScopedResource(bookmark: bookmark);
      }
    }
  },
);

/// Takes files that are dropped anywhere on the window for as long as this
/// page is on top, and gives whether some are over it now. Without [onDrop] it
/// takes none.
bool useFileDrop(WidgetRef ref, ValueChanged<List<PickedFile>>? onDrop) {
  final context = useContext();
  final over = useState(false);
  final receive = useRef(onDrop)..value = onDrop;
  final onTop = ModalRoute.isCurrentOf(context) ?? true;
  final takes = onDrop != null && onTop;
  useEffect(() {
    if (!takes) return null;
    final drags = ref.read(fileDragsProvider).listen((drag) {
      over.value = drag is FilesOver;
      if (drag case FilesDropped(:final files) when files.isNotEmpty) {
        receive.value?.call(files);
      }
    });
    return () => unawaited(drags.cancel());
  }, [takes]);
  return takes && over.value;
}
