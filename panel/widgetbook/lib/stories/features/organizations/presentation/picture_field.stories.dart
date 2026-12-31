import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";
import "package:widgetbook/widgetbook.dart";
import "package:widgetbook_annotation/widgetbook_annotation.dart" as widgetbook;
import "package:widgetbook_workspace/support/computer_pictures.dart";
import "package:widgetbook_workspace/support/story.dart";
import "package:widgetbook_workspace/support/story_pictures.dart";
import "package:widgetbook_workspace/support/switchboard.dart";

/// Where an organization gets its picture. Drop a file on it, choose one, or
/// let it draw. Then drag the picture, scroll over it, or use the keys.
///
/// The buttons give it the kinds of file that people have. The small logos show
/// what the picture becomes in the app bar and in a list.
@widgetbook.UseCase(
  name: "Organization picture",
  type: PictureField,
  path: "Organization/Organizations",
)
Widget pictureFieldUseCase(BuildContext context) {
  final state = context.knobs.object.dropdown(
    label: "Picture",
    options: _Given.values,
    labelBuilder: (given) => given.label,
  );
  final narrow = context.knobs.boolean(label: "Narrow");
  return Story([
    ownPicturesFrom(const ComputerPictures(takes: Duration(seconds: 1))),
  ], at: PanelLocation.component(_Field(begin: state, narrow: narrow)));
}

enum _Given {
  drawn("Drawn"),
  held("File over it"),
  wordmark("Long logo"),
  landscape("High picture"),
  notes("Not a picture");

  const _Given(this.label);

  final String label;
}

class _Field extends HookConsumerWidget {
  const _Field({required this.begin, required this.narrow});

  final _Given begin;
  final bool narrow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = usePictureDraft();
    final given = useState(begin);
    useEffect(() {
      final drags = ref.read(fileDragsProvider.notifier);
      scheduleMicrotask(() {
        if (!context.mounted) return;
        drags.tell(
          given.value == _Given.held ? const FilesOver() : const FilesGone(),
        );
        switch (given.value) {
          case _Given.drawn:
            draft.removeOwn();
          case _Given.held:
            break;
          case _Given.wordmark:
            unawaited(draft.take(wordmarkPicture));
          case _Given.landscape:
            unawaited(draft.take(landscapePicture));
          case _Given.notes:
            unawaited(draft.take(notesFile));
        }
      });
      return null;
    }, [given.value]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space8,
      children: [
        SizedBox(width: narrow ? 308 : 520, child: PictureField(draft)),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: context.spacing.space4,
          children: [
            for (final size in const [72.0, 40.0, 20.0])
              DraftLogo(draft, size: size),
          ],
        ),
        Switchboard(
          states: [for (final given in _Given.values) given.label],
          state: given.value.index,
          onChanged: (next) => given.value = _Given.values[next],
        ),
      ],
    );
  }
}
