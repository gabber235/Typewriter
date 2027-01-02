part of "resource_tree.dart";

/// What a line tells about the members in it.
@immutable
class _OutlineMark {
  const _OutlineMark({
    this.problems = 0,
    this.severe = false,
    this.unsaved = false,
  });

  static const none = _OutlineMark();

  final int problems;

  /// Whether one of the problems is an error.
  final bool severe;
  final bool unsaved;

  String? get spoken {
    final told = [
      if (problems == 1) "1 problem",
      if (problems > 1) "$problems problems",
      if (unsaved) "not saved yet",
    ];
    return told.isEmpty ? null : told.join(", ");
  }
}

/// The problems and unsaved changes of the members of a tree by resource, so
/// that a line adds up its members without searching all findings for each.
/// What happens to other resources of the Realm leaves the tree alone.
@immutable
class _OutlineMarks {
  const _OutlineMarks({this.problems = const {}, this.unsaved = const {}});

  factory _OutlineMarks.of(
    WidgetRef ref,
    AuthoringScope scope,
    ResourceOutline outline,
  ) {
    final issues = ref.watch(
      resourceIssuesProvider(scope).select(
        (issues) => _OutlineMarks(
          problems: _problemsOf(outline, issues.value?.findings ?? const []),
        ),
      ),
    );
    final work = ref.watch(
      resourcesWithWorkProvider(scope).select(
        (work) => _OutlineMarks(
          unsaved: work.where(outline.byId.containsKey).toSet(),
        ),
      ),
    );
    return _OutlineMarks(problems: issues.problems, unsaved: work.unsaved);
  }

  static Map<skir.ResourceId, ({int count, bool severe})> _problemsOf(
    ResourceOutline outline,
    Iterable<ResourceIssue> issues,
  ) {
    final problems = <skir.ResourceId, ({int count, bool severe})>{};
    for (final issue in issues) {
      final severe = issue.diagnostic.severity == skir.DiagnosticSeverity.error;
      for (final id in {for (final at in issue.locations) at.resource}) {
        if (!outline.byId.containsKey(id)) continue;
        final known = problems[id];
        problems[id] = (
          count: (known?.count ?? 0) + 1,
          severe: severe || (known?.severe ?? false),
        );
      }
    }
    return problems;
  }

  final Map<skir.ResourceId, ({int count, bool severe})> problems;
  final Set<skir.ResourceId> unsaved;

  @override
  bool operator ==(Object other) =>
      other is _OutlineMarks &&
      mapEquals(other.problems, problems) &&
      setEquals(other.unsaved, unsaved);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(problems.keys),
    Object.hashAllUnordered(unsaved),
  );

  _OutlineMark of(Iterable<OutlineMember> members) {
    var count = 0;
    var severe = false;
    var waits = false;
    for (final member in members) {
      if (problems[member.id] case final known?) {
        count += known.count;
        severe = severe || known.severe;
      }
      waits = waits || unsaved.contains(member.id);
    }
    return _OutlineMark(problems: count, severe: severe, unsaved: waits);
  }
}

/// How a line stands out from the others.
@immutable
class _LineLook {
  const _LineLook({
    required this.open,
    required this.routed,
    required this.selected,
    required this.cursor,
    required this.takes,
    required this.mark,
  });

  /// Whether the lines in it show.
  final bool open;

  /// Whether the member is open beside the tree.
  final bool routed;
  final bool selected;

  /// Whether the keyboard is here.
  final bool cursor;

  /// Whether a drag would land in this folder.
  final bool takes;
  final _OutlineMark mark;
}

/// What a person does with a line.
class _LineActions {
  const _LineActions({
    required this.onPressed,
    required this.onMenu,
    required this.onCreate,
    required this.onNamed,
  });

  final VoidCallback onPressed;

  /// Opens the menu at a global position.
  final ValueChanged<Offset> onMenu;
  final VoidCallback? onCreate;
  final ValueChanged<String> onNamed;
}

/// What a line takes with it, and what lands in it instead of beside it.
class _LineDrag {
  const _LineDrag({
    required this.scope,
    required this.folderField,
    required this.accepts,
    this.takes,
  });

  final AuthoringScope scope;

  /// The field that holds the folder of a member.
  final skir.ValuePath folderField;
  final bool Function(ResourceDrag drag) accepts;
  final ResourceDrag? takes;
}

/// One line of the tree.
class _OutlineLine extends HookWidget {
  const _OutlineLine({
    required this.item,
    required this.measures,
    required this.words,
    required this.look,
    required this.actions,
    required this.drag,
    required this.naming,
    super.key,
  });

  final OutlineItem item;
  final OutlineMeasures measures;

  /// The words of the filter, which stand out in the name.
  final List<String> words;
  final _LineLook look;
  final _LineActions actions;
  final _LineDrag drag;
  final bool naming;

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final corners = context.shapes.mediumBorderRadius;
    final folder = item is OutlineFolder;
    final color = look.routed
        ? context.colors.contentPrimary
        : context.colors.contentSecondary;
    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
      color: color,
      // A shortened name is cut at its own line, which has to hold the tail of
      // a letter.
      height: 1.4,
      fontVariations: [.weight(look.routed || folder ? 600 : 450)],
    );
    final sign = measures.line >= 40 ? 20.0 : 16.0;

    final content = Padding(
      padding: EdgeInsetsDirectional.only(
        start: measures.indent(item.depth),
        end: context.spacing.space1,
      ),
      child: Row(
        children: [
          SizedBox.square(
            dimension: sign,
            child: switch (item) {
              OutlineFolder() => AnimatedRotation(
                turns: look.open ? 0.25 : 0,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: sign,
                  color: context.colors.contentSecondary,
                ),
              ),
              OutlineMember(look: final face) => ResourceIcon(
                icon: face.icon,
                color: face.accentColor,
                size: sign - 2,
              ),
            },
          ),
          const SizedBox(width: 6),
          Expanded(
            child: naming
                ? _OutlineNameField(
                    name: item.written,
                    folder: folder,
                    style: style,
                    onDone: actions.onNamed,
                  )
                : Text.rich(
                    _found(context, item.name, words, style),
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
          ),
          if (!naming) ...[
            _MarkSign(mark: look.mark),
            if (hovered.value && actions.onCreate != null)
              _LineButton(
                label: "New page in ${item.name}",
                icon: Icons.add_rounded,
                size: sign,
                onPressed: (_) => actions.onCreate!(),
              ),
            if (hovered.value)
              _LineButton(
                label: "More for ${item.name}",
                icon: Icons.more_horiz_rounded,
                size: sign,
                onPressed: actions.onMenu,
              ),
          ],
        ],
      ),
    );

    final Widget face = CustomPaint(
      painter: _GuidesPainter(
        depth: item.depth,
        measures: measures,
        color: context.colors.contentPrimary.withValues(alpha: 0.09),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: look.takes
              ? context.colors.contentBrand.withValues(alpha: 0.16)
              : look.selected
              ? context.colors.contentBrand.withValues(alpha: 0.10)
              : null,
          borderRadius: corners,
        ),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: corners,
            border: look.cursor
                ? Border.all(color: context.colors.focusRing, width: 2)
                : null,
          ),
          child: Shine(borderRadius: corners, child: content),
        ),
      ),
    );

    final said = look.mark.spoken;
    final line = Semantics(
      container: true,
      button: true,
      selected: look.routed || look.selected,
      expanded: folder ? look.open : null,
      label: item.name,
      value: said,
      onTap: actions.onPressed,
      excludeSemantics: !naming,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        // Buttons would shorten the name that something is dragged over.
        onEnter: (event) => hovered.value = !event.down,
        onHover: (_) => hovered.value = true,
        onExit: (_) => hovered.value = false,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: naming
              ? null
              : (details) => isControlClick
                    ? actions.onMenu(details.globalPosition)
                    : actions.onPressed(),
          onSecondaryTapUp: (details) => actions.onMenu(details.globalPosition),
          child: face,
        ),
      ),
    );
    final target = ResourceDropTarget.at(
      scope: drag.scope,
      destination: switch (item) {
        OutlineMember(:final id) => DropDestination.resource(id),
        OutlineFolder(:final path) => DropDestination.regroup(
          drag.folderField,
          path,
        ),
      },
      accepts: drag.accepts,
      builder: (context, hover) =>
          ResourceDropHighlight(hover: hover, child: line),
    );
    return switch (drag.takes) {
      final takes? => ResourceDragSource(
        drag: takes,
        enabled: true,
        child: target,
      ),
      null => target,
    };
  }
}

/// [name] with the [words] of the filter in it standing out.
TextSpan _found(
  BuildContext context,
  String name,
  List<String> words,
  TextStyle style,
) {
  if (words.isEmpty) return TextSpan(text: name);
  final lower = name.toLowerCase();
  final hits = List.filled(name.length, false);
  // Some letters change length in lower case, and then the places differ.
  if (lower.length == name.length) {
    for (final word in words) {
      for (final match in word.allMatches(lower)) {
        hits.fillRange(match.start, match.end, true);
      }
    }
  }
  final spans = <TextSpan>[];
  for (var start = 0; start < name.length;) {
    var end = start + 1;
    while (end < name.length && hits[end] == hits[start]) {
      end++;
    }
    spans.add(
      TextSpan(
        text: name.substring(start, end),
        style: hits[start]
            ? style.copyWith(
                color: context.colors.contentBrand,
                fontVariations: const [.weight(700)],
              )
            : null,
      ),
    );
    start = end;
  }
  return TextSpan(children: spans);
}

/// The problems and unsaved changes behind a line, as small as they can be.
class _MarkSign extends StatelessWidget {
  const _MarkSign({required this.mark});

  final _OutlineMark mark;

  @override
  Widget build(BuildContext context) {
    if (mark.spoken == null) return const SizedBox.shrink();
    final color = mark.severe
        ? Theme.of(context).colorScheme.error
        : context.colors.contentWarning;
    return Tooltip(
      message: mark.spoken!,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space1,
        children: [
          const SizedBox(width: 2),
          if (mark.unsaved)
            // Most changes are saved before anybody could wonder.
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1200),
              curve: const Interval(0.8, 1),
              builder: (context, shown, dot) =>
                  Opacity(opacity: shown, child: dot),
              child: SizedBox.square(
                dimension: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.colors.contentSecondary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          if (mark.problems > 0)
            Text(
              "${mark.problems}",
              style: Theme.of(context).textTheme.labelSmall!
                  .copyWith(color: color, fontVariations: const [.weight(700)]),
            ),
          const SizedBox(width: 2),
        ],
      ),
    );
  }
}

/// A button on a line, which stands there while the pointer is on the line.
/// The keyboard reaches the same through the commands of the tree.
class _LineButton extends StatelessWidget {
  const _LineButton({
    required this.label,
    required this.icon,
    required this.size,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final double size;

  /// Told the global position below the button.
  final ValueChanged<Offset> onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: ExcludeFocus(
      child: Pressable(
        label: label,
        radius: context.shapes.small,
        onPressed: () {
          final box = context.findRenderObject()! as RenderBox;
          onPressed(box.localToGlobal(box.size.bottomLeft(Offset.zero)));
        },
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(icon, size: size, color: context.colors.contentSecondary),
        ),
      ),
    ),
  );
}

/// Writes a name on the line it belongs to.
class _OutlineNameField extends HookWidget {
  const _OutlineNameField({
    required this.name,
    required this.folder,
    required this.style,
    required this.onDone,
  });

  final String name;
  final bool folder;
  final TextStyle style;
  final ValueChanged<String> onDone;

  @override
  Widget build(BuildContext context) {
    final text = useTextEditingController(text: name);
    // Chosen from the first frame on, so that no cursor blinks at the end.
    useMemoized(
      () => text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: name.length,
      ),
    );
    final field = useMemoized(InputFieldController.new);
    useEffect(() => field.dispose, [field]);
    // The tree around it has the keyboard, so it does not get it by itself.
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) field.beginInteraction();
      });
      return null;
    }, [field]);
    final dropped = useRef(false);
    return EditorTextField(
      controller: text,
      inputFieldController: field,
      semanticLabel: "Name",
      entry: TextEntry(
        selectsAll: true,
        // A dot would start another chapter in this one.
        formatters: [if (folder) FilteringTextInputFormatter.deny(".")],
      ),
      look: FieldLook(
        shape: FieldShape(
          bare: true,
          compact: true,
          padding: EdgeInsets.zero,
          text: style,
        ),
      ),
      events: FieldEvents(onDismiss: () => dropped.value = true),
      onDone: (value) => onDone(dropped.value ? name : value),
    );
  }
}

/// Shows only the lines with what a person types.
class _OutlineFilter extends StatelessWidget {
  const _OutlineFilter({
    required this.query,
    required this.field,
    required this.onLeave,
  });

  final TextEditingController query;
  final InputFieldController field;

  /// Goes from the field to the first line it left.
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: query,
    builder: (context, _) => EditorTextField(
      controller: query,
      inputFieldController: field,
      semanticLabel: "Find a page",
      look: FieldLook(
        hint: "Find a page",
        leading: const Icon(Icons.search_rounded, size: 16),
        shape: const FieldShape(compact: true),
        trailing: [
          if (query.text.isNotEmpty)
            Button.icon(
              label: "Show all pages",
              icon: const Icon(Icons.close_rounded),
              size: ButtonSize.small,
              onPressed: query.clear,
            ),
        ],
      ),
      keys: FieldKeys(
        typing: [
          ActionShortcut.direction(
            command: SearchCommands.highlightResult,
            priority: 100,
            show: false,
            onDirection: (_, direction) {
              if (direction == TraversalDirection.down) onLeave();
            },
          ),
        ],
      ),
      onSubmitted: (_) => onLeave(),
    ),
  );
}

/// Tells why there are no lines.
class _OutlineNothing extends StatelessWidget {
  const _OutlineNothing({required this.query, required this.onClear});

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.all(context.spacing.space3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space2,
        children: [
          Text(
            query.isEmpty ? "No pages yet" : "No page is called “$query”",
            style: text.labelLarge,
          ),
          Text(
            query.isEmpty
                ? "A page holds one part of the story, such as a quest or a "
                      "conversation. Chapters keep pages together."
                : "The filter looks at the names of pages and chapters.",
            style: text.bodySmall!.copyWith(
              color: context.colors.contentSecondary,
            ),
          ),
          if (query.isNotEmpty)
            Button(label: "Show all pages", onPressed: onClear),
        ],
      ),
    );
  }
}

/// The folders around what is in sight, above the list that scrolls by.
class _KeptFolders extends StatelessWidget {
  const _KeptFolders({
    required this.folders,
    required this.line,
    required this.builder,
  });

  final List<({OutlineFolder folder, double at})> folders;
  final double line;
  final Widget Function(OutlineFolder folder) builder;

  @override
  Widget build(BuildContext context) {
    if (folders.isEmpty) return const SizedBox.shrink();
    final ground = Surface.colorOf(context);
    return Stack(
      children: [
        // The innermost one goes below the others while it is pushed out.
        for (final (:folder, :at) in folders.reversed)
          Positioned(
            key: ValueKey(folder.path),
            top: at * line,
            left: 0,
            right: 0,
            height: line,
            child: ColoredBox(color: ground, child: builder(folder)),
          ),
        Positioned(
          top: (folders.last.at + 1) * line,
          left: 0,
          right: 0,
          height: 16,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [ground, ground.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The thin lines that lead from a folder down to what is in it.
class _GuidesPainter extends CustomPainter {
  const _GuidesPainter({
    required this.depth,
    required this.measures,
    required this.color,
  });

  final int depth;
  final OutlineMeasures measures;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    final middle = measures.line >= 40 ? 10.0 : 8.0;
    for (var level = 0; level < depth; level++) {
      final x = (measures.indent(level) + middle).floorToDouble() + 0.5;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_GuidesPainter old) =>
      old.depth != depth ||
      old.color != color ||
      old.measures.line != measures.line ||
      old.measures.step != measures.step;
}

/// A line that is drawn away from its place, or not completely yet, while the
/// tree changes. It is pressed where it will be.
class _LineOnItsWay extends SingleChildRenderObjectWidget {
  const _LineOnItsWay({
    required this.progress,
    required this.place,
    required super.child,
  });

  final Animation<double> progress;
  final ({double shift, double opacity}) Function(double progress)? place;

  @override
  _RenderLineOnItsWay createRenderObject(BuildContext context) =>
      _RenderLineOnItsWay(progress, place);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLineOnItsWay renderObject,
  ) => renderObject.show(progress, place);
}

class _RenderLineOnItsWay extends RenderProxyBox {
  _RenderLineOnItsWay(this._progress, this._place);

  Animation<double> _progress;
  ({double shift, double opacity}) Function(double progress)? _place;

  void show(
    Animation<double> progress,
    ({double shift, double opacity}) Function(double progress)? place,
  ) {
    if (!identical(progress, _progress)) {
      if (attached) {
        _progress.removeListener(markNeedsPaint);
        progress.addListener(markNeedsPaint);
      }
      _progress = progress;
    } else if (place == null && _place == null) {
      return;
    }
    _place = place;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _progress.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final now = _place?.call(_progress.value);
    if (now == null) return super.paint(context, offset);
    if (now.opacity <= 0) return;
    final at = offset + Offset(0, now.shift);
    if (now.opacity >= 1) return super.paint(context, at);
    context.pushOpacity(at, (now.opacity * 255).round(), super.paint);
  }
}

/// The highlight behind the open member, which glides to the next one. It
/// follows from the place of the line, also when that line is out of sight.
class _OutlinePainter extends CustomPainter {
  _OutlinePainter({
    required this.scroll,
    required this.glide,
    required this.shifted,
    required this.from,
    required this.to,
    required this.line,
    required this.color,
    required this.radius,
  }) : super(repaint: Listenable.merge([scroll, glide, shifted]));

  final ScrollController scroll;
  final Animation<double> glide;
  final Animation<double> shifted;
  final ({double at, double opacity})? Function() from;
  final ({double at, double opacity})? Function() to;
  final double line;
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final to = this.to();
    if (to == null || to.opacity <= 0) return;
    final from = (glide.isCompleted ? null : this.from()) ?? to;
    // The side that leads stretches the highlight, the other one follows.
    final leads = Curves.easeOutQuint.transform(glide.value);
    final trails = Curves.easeInOutCubic.transform(glide.value);
    final down = to.at > from.at;
    double at(double progress) => from.at + (to.at - from.at) * progress;
    // On a long way it stays short, or half of the tree would light up.
    final first = at(leads);
    final last = at(trails).clamp(first - 1, first + 1);
    final offset = scroll.hasClients ? scroll.offset : 0.0;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRRect(
        RRect.fromLTRBR(
          0,
          (down ? last : first) * line - offset,
          size.width,
          ((down ? first : last) + 1) * line - offset,
          Radius.circular(radius),
        ),
        Paint()..color = color.withValues(alpha: color.a * to.opacity),
      )
      ..restore();
  }

  /// Another list of lines can put the open member elsewhere.
  @override
  bool shouldRepaint(_OutlinePainter old) => true;
}

/// Shows where a drag would land and glides along with it.
class _LandingLine extends HookWidget {
  const _LandingLine({
    required this.scroll,
    required this.landing,
    required this.measures,
  });

  final ScrollController scroll;
  final OutlineLanding? landing;
  final OutlineMeasures measures;

  @override
  Widget build(BuildContext context) {
    final gap = landing?.gap;
    final last = useRef<Offset?>(null);
    final shown = useRef(false);
    final times = useRef(0);
    if (gap != null) {
      last.value = Offset(measures.indent(landing!.depth) + 4, gap.toDouble());
      // It comes up where it is, instead of gliding from where it once was.
      if (!shown.value) times.value++;
    }
    shown.value = gap != null;
    final place = last.value;
    if (place == null) return const SizedBox.shrink();
    final still = MediaQuery.disableAnimationsOf(context);
    return AnimatedOpacity(
      opacity: gap == null ? 0 : 1,
      duration: still ? Duration.zero : const Duration(milliseconds: 110),
      child: TweenAnimationBuilder<Offset>(
        key: ValueKey(times.value),
        tween: Tween(end: place),
        duration: still ? Duration.zero : const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        builder: (context, at, _) => CustomPaint(
          size: Size.infinite,
          painter: _LandingPainter(
            scroll: scroll,
            at: at,
            line: measures.line,
            color: context.colors.contentBrand,
          ),
        ),
      ),
    );
  }
}

/// The line between two others where a drag would land, starting at the level
/// it would have.
class _LandingPainter extends CustomPainter {
  _LandingPainter({
    required this.scroll,
    required this.at,
    required this.line,
    required this.color,
  }) : super(repaint: scroll);

  final ScrollController scroll;

  /// Where it starts from the side, and how many lines are above it.
  final Offset at;
  final double line;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final offset = scroll.hasClients ? scroll.offset : 0.0;
    final y = (at.dy * line - offset)
        .clamp(4, max(4, size.height - 4))
        .toDouble();
    final x = at.dx;
    canvas
      ..drawCircle(
        Offset(x, y),
        3,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      )
      ..drawLine(
        Offset(x + 3, y),
        Offset(size.width - 4, y),
        Paint()
          ..color = color
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_LandingPainter old) =>
      old.at != at || old.line != line || old.color != color;
}

/// Asks at the global position [at] which folder takes in [moving]. Returns
/// its path, which is empty outside every folder, or null when dismissed.
Future<String?> showFolderChooser(
  BuildContext context,
  Offset at, {
  required ResourceOutline outline,
  required List<OutlineItem> moving,
}) => showMenuAt(
  context,
  at,
  label: "Keep it where it is",
  builder: (context) => ChoiceMenu(
    searchHint: "Find a chapter",
    emptyMessage: "No chapter is called that",
    sections: [
      ChoiceMenuSection(
        entries: [
          for (final folder in [
            outline.root,
            ...outline.lines((_) => true).whereType<OutlineFolder>(),
          ])
            if (outline.move(moving, OutlineSpot(folder.path)) != null)
              ChoiceMenuEntry(
                label: folder.path.isEmpty
                    ? "Outside every chapter"
                    : folder.name,
                detail: switch (folder.parent) {
                  final parent? when parent.path.isNotEmpty => Text(
                    parent.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall!
                        .copyWith(color: context.colors.contentSecondary),
                  ),
                  _ => null,
                },
                onSelected: () => Navigator.of(context).pop(folder.path),
              ),
        ],
      ),
    ],
  ),
);
