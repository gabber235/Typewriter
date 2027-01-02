import "package:typewriter_panel/typewriter_panel.dart";

/// What the inspector is about: its picture, its name, and one line below.
class InspectionTitle extends StatelessWidget {
  InspectionTitle({
    required this.picture,
    required String title,
    this.below,
    this.end,
    super.key,
  }) : title = InspectionName(title);

  /// Shows a [title] of its own, such as a [NameField].
  const InspectionTitle.custom({
    required this.picture,
    required this.title,
    this.below,
    this.end,
    super.key,
  });

  final Widget picture;
  final Widget title;
  final Widget? below;

  /// What stands at the end of the line of the [title].
  final Widget? end;

  @override
  Widget build(BuildContext context) => Row(
    spacing: context.spacing.space3,
    children: [
      picture,
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            // As tall as with a button in it, so nothing moves when what the
            // inspector is about changes.
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: ButtonSize.small.height),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: switch (end) {
                  null => title,
                  final end => Row(
                    spacing: context.spacing.space1,
                    children: [
                      Expanded(child: title),
                      end,
                    ],
                  ),
                },
              ),
            ),
            if (below case final below?)
              DefaultTextStyle.merge(
                style: context.theme.textTheme.bodySmall?.copyWith(
                  color: Surface.secondaryForegroundOf(context),
                ),
                child: below,
              ),
          ],
        ),
      ),
    ],
  );
}

/// The top of an inspector: its [title] on a plate in the [accent] of what the
/// inspector is about, with the tabs of the page below it.
///
/// It stays in place while the rest scrolls.
class InspectionTop extends StatelessWidget {
  const InspectionTop({required this.accent, required this.title, super.key});

  final Color accent;
  final InspectionTitle title;

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    return AccentPlate(
      accent: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              spacing.space4,
              spacing.space3,
              spacing.space3,
              spacing.space2,
            ),
            child: title,
          ),
          PlacedTabStrip(
            page: Surface.colorOf(context),
            without: SizedBox(height: spacing.space1),
          ),
        ],
      ),
    );
  }
}

/// The name of what the inspector is about.
class InspectionName extends StatelessWidget {
  const InspectionName(this.name, {super.key});

  final String name;

  static TextStyle? styleOf(BuildContext context) =>
      context.theme.textTheme.titleMedium;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: WholeWords(
      text: name,
      style: styleOf(context),
      builder: (context, style) => Text(name, style: style),
    ),
  );
}

/// The square with the icon of what the inspector is about, in its own color.
class InspectionPicture extends StatelessWidget {
  const InspectionPicture({required this.icon, required this.color, super.key});

  final Widget icon;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: context.motion(const Duration(milliseconds: 200)),
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      // On a plate in its own color only a lighter square stands out.
      color: OutsidePlate.isOnPlate(context)
          ? Surface.foregroundOf(context).withValues(alpha: 0.18)
          : color,
      borderRadius: context.shapes.mediumBorderRadius,
    ),
    child: IconTheme.merge(
      data: IconThemeData(
        color: OutsidePlate.isOnPlate(context)
            ? Surface.foregroundOf(context)
            : color.on(context),
        size: 22,
      ),
      child: icon,
    ),
  );
}

/// The name as the title itself, which a person changes where it stands.
///
/// It looks like a title until someone points at it or is in it. Typing changes
/// nothing yet: the new name counts once typing ends, so it is one step to
/// undo. Escape brings the old one back.
class NameField extends HookWidget {
  const NameField({
    required this.name,
    required this.onRenamed,
    this.onTyping,
    this.mark,
    super.key,
  });

  final String name;

  /// The color of the line around it that says something is wrong with the name.
  final Color? mark;

  /// Null while the name cannot change.
  final ValueChanged<String>? onRenamed;

  /// Tells what is typed so far, and null once typing ends.
  final ValueChanged<String?>? onTyping;

  @override
  Widget build(BuildContext context) {
    final text = useTextEditingController(text: name);
    final hovered = useState(false);
    final typing = useState(false);
    // Somebody else may give it a name while a person is in it. That one counts
    // unless they typed another than what stood there before.
    final before = useRef(name);
    final latest = useRef(name)..value = name;
    useEffect(() {
      if (!typing.value) text.text = name;
      return null;
    }, [name]);
    void done(String typed) {
      typing.value = false;
      onTyping?.call(null);
      final next = typed.trim();
      final changed = next != before.value.trim();
      text.text = changed ? next : latest.value;
      if (changed && next != latest.value) onRenamed?.call(next);
    }

    final typed = useValueListenable(text).text;
    const hint = "Add a name";
    const inset = 6.0;
    // The letters stand where those of a title without a field would.
    return Transform.translate(
      offset: const Offset(-inset, 0),
      child: MouseRegion(
        onEnter: (_) => hovered.value = true,
        onExit: (_) => hovered.value = false,
        child: AnimatedContainer(
          duration: context.motion(const Duration(milliseconds: 140)),
          decoration: BoxDecoration(
            color: typing.value || (hovered.value && onRenamed != null)
                ? WellColors.of(context).fill
                : null,
            borderRadius: context.shapes.mediumBorderRadius,
          ),
          child: WholeWords(
            text: typed.isEmpty ? hint : typed,
            style: InspectionName.styleOf(context),
            // The cursor stands after the last letter.
            beside: 2 * inset + 3,
            builder: (context, style) => EditorTextField(
              controller: text,
              readOnly: onRenamed == null,
              semanticLabel: "Name",
              entry: const TextEntry(wraps: true),
              look: FieldLook(
                hint: hint,
                mark: mark,
                shape: FieldShape(
                  compact: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: inset,
                    vertical: 3,
                  ),
                  fill: typing.value || (hovered.value && onRenamed != null)
                      ? null
                      : Surface.colorOf(context),
                  text: style,
                ),
              ),
              events: FieldEvents(
                onEnter: () {
                  before.value = text.text;
                  typing.value = true;
                },
                onDismiss: () => text.text = name,
              ),
              onChanged: onTyping,
              onDone: done,
            ),
          ),
        ),
      ),
    );
  }
}

/// Names a part of the inspector or of a card, right above it.
class LabelledPart extends StatelessWidget {
  const LabelledPart({required this.label, required this.child, super.key});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space2,
    children: [
      Text(
        label,
        style: context.theme.textTheme.labelMedium?.copyWith(
          color: Surface.secondaryForegroundOf(context),
        ),
      ),
      child,
    ],
  );
}
