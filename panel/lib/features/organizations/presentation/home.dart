part of "route.dart";

/// The typewriter as host, beside what a person does. In a narrow window it
/// stands above that.
class _Beside extends StatelessWidget {
  const _Beside({required this.host, required this.child});

  final Widget host;
  final Widget child;

  static const _narrow = 900.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) {
      final spacing = context.spacing;
      if (place.maxWidth < _narrow) {
        return Column(
          children: [
            SizedBox(height: place.maxHeight * 0.32, child: host),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: spacing.space4),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: child,
                ),
              ),
            ),
          ],
        );
      }
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1180),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: spacing.space8),
            child: Row(
              spacing: spacing.space12,
              children: [
                Expanded(flex: 5, child: host),
                Expanded(flex: 6, child: child),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The typewriter with what it says below it. [page] comes out of its roller.
class _Host extends StatelessWidget {
  const _Host({
    required this.says,
    this.doing = TypewriterAct.idle,
    this.page,
    this.more,
  });

  final Widget says;
  final TypewriterAct doing;
  final Widget? page;

  /// Explains what it [says].
  final String? more;

  /// What the words need.
  static const _words = 150.0;
  static const _title = 56.0;
  static const _smallest = 72.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) {
      final small = place.maxHeight < 420;
      // What is on the page tells more than the words where only one fits.
      final quiet = small && page != null;
      final more = quiet ? null : this.more;
      final words = switch (small) {
        false => _words,
        true when quiet => 0.0,
        true => more == null ? _title : _title * 2,
      };
      final figure = TypewriterCharacter.within(
        Size(place.maxWidth, place.maxHeight - words),
        most: 480,
      );
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (figure.height >= _smallest)
            AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 320),
              curve: Curves.easeInOutCubic,
              width: figure.width,
              height: figure.height,
              child: TypewriterCharacter(
                doing: doing,
                page: page == null ? null : _Paper(child: page!),
              ),
            ),
          if (!quiet) ...[
            SizedBox(height: context.spacing.space4),
            Semantics(
              header: true,
              child: DefaultTextStyle.merge(
                textAlign: TextAlign.center,
                style: small
                    ? Theme.of(context).textTheme.titleLarge
                    : Theme.of(context).textTheme.headlineLarge,
                child: says,
              ),
            ),
          ],
          if (more != null) ...[
            SizedBox(height: context.spacing.space2),
            Arriving(
              order: 1,
              child: Text(
                more,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(color: context.colors.contentSecondary),
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// The page in the roller of the typewriter, with something on it. All of it
/// is as large as the typewriter is.
class _Paper extends StatelessWidget {
  const _Paper({required this.child, super.key});

  final Widget child;

  static const _width = 200.0;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.fitWidth,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: _PaperColors.page,
        borderRadius: BorderRadius.vertical(top: context.shapes.mediumRadius),
      ),
      child: SizedBox(
        width: _width,
        child: Padding(
          // The roller and its grips lie over the end of it.
          padding: EdgeInsets.all(context.spacing.space3).copyWith(bottom: 30),
          child: child,
        ),
      ),
    ),
  );
}

/// Types [text] in the style around it.
class _Says extends StatelessWidget {
  const _Says(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      TypedText.told(text, style: DefaultTextStyle.of(context).style);
}

/// The page of a person with a few organizations, or none yet. Everything
/// happens on it: a new organization is made beside its card, which comes out
/// of the typewriter.
class _Home extends HookWidget {
  const _Home({
    required this.places,
    required this.onOpen,
    required this.creating,
    required this.mayCreate,
    required this.waiting,
    required this.onCreated,
  });

  final List<OrganizationPlace> places;
  final ValueChanged<skir.Organization> onOpen;

  /// Whether a person makes a new organization now.
  final ValueNotifier<bool> creating;
  final bool mayCreate;

  /// How many answers they wait for.
  final int waiting;
  final ValueChanged<skir.RecordId> onCreated;

  /// How long the typewriter is glad.
  static const _glad = Duration(seconds: 3);

  @override
  Widget build(BuildContext context) {
    // Noon does not type the page anew.
    final greeting = useMemoized(() => greetingAt(clock.now()));
    final draft = _useDraft();
    final made = useRef(false);
    final act = useState(
      places.isEmpty ? TypewriterAct.greeting : TypewriterAct.idle,
    );
    final joined = places.whereType<JoinedPlace>().length;
    final before = usePrevious(joined);
    useEffect(() {
      if (before == null || joined <= before) return null;
      act.value = TypewriterAct.succeeded;
      final calm = Timer(_glad, () => act.value = TypewriterAct.idle);
      return calm.cancel;
    }, [joined]);
    useEffect(() {
      if (creating.value && made.value) {
        // Changing it now would build the page while it builds.
        scheduleMicrotask(draft.restart);
        made.value = false;
      }
      return null;
    }, [creating.value]);

    final placing = creating.value ? draft.placing.value : null;
    final (step, depth, page) = switch ((creating.value, placing)) {
      (_, final picture?) => (
        picture,
        2,
        _Step(
          title: "Place your picture",
          text: context.isMobile
              ? "Drag it, and pinch to zoom."
              : "Drag it, or use the arrow keys. Scroll to zoom.",
          onBack: draft.stopPlacing,
          child: _PlacePicture(draft: draft, picture: picture),
        ),
      ),
      (true, _) => (
        "create",
        1,
        _Step(
          title: "New organization",
          text: "You own it. You decide who joins and what they may do.",
          onBack: () => creating.value = false,
          child: _DraftForm(
            draft: draft,
            onCreated: (id) {
              made.value = true;
              onCreated(id);
            },
          ),
        ),
      ),
      _ => (
        "list",
        0,
        _HomeList(
          places: places,
          onOpen: onOpen,
          waiting: waiting,
          onCreate: mayCreate ? () => creating.value = true : null,
        ),
      ),
    };
    final (says, more) = switch ((creating.value, places.isEmpty)) {
      (true, _) => ("What will you call it?", null),
      (_, true) => (
        "Where do you belong?",
        "An organization brings your servers and your team together.",
      ),
      _ => (greeting, null),
    };
    return _Beside(
      host: _Host(
        says: _Says(says),
        more: more,
        doing: act.value,
        page: creating.value
            ? SizedBox(height: _standingHeight, child: _DraftCard(draft))
            : null,
      ),
      child: DrillIn(page: step, depth: depth, child: page),
    );
  }
}

/// One step of making an organization, with the way back out of it.
class _Step extends StatelessWidget {
  const _Step({
    required this.title,
    required this.text,
    required this.onBack,
    required this.child,
  });

  final String title;
  final String text;
  final VoidCallback onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: NavigationCommands.dismiss,
          label: "Back",
          priority: 1,
          onInvoke: (_) => onBack(),
        ),
      ],
      child: _Middle(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: context.spacing.space2,
              children: [
                Button.icon(
                  label: "Back",
                  icon: const Icon(Icons.arrow_back_rounded),
                  command: NavigationCommands.dismiss,
                  onPressed: onBack,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: context.spacing.space1,
                    children: [
                      Text(title, style: texts.headlineSmall),
                      Text(
                        text,
                        style: texts.bodyMedium!.copyWith(
                          color: context.colors.contentSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: context.spacing.space5),
            child,
          ],
        ),
      ),
    );
  }
}

/// Puts [child] in the middle, and lets it scroll when it is higher than that.
class _Middle extends StatelessWidget {
  const _Middle({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      primary: false,
      // Cards that lie crooked and focus rings reach past the edge.
      padding: EdgeInsets.all(context.spacing.space3),
      child: child,
    ),
  );
}

/// The organizations below each other, then the ways into another one.
class _HomeList extends HookWidget {
  const _HomeList({
    required this.places,
    required this.onOpen,
    required this.waiting,
    required this.onCreate,
  });

  final List<OrganizationPlace> places;
  final ValueChanged<skir.Organization> onOpen;
  final int waiting;

  /// Begins a new organization, or null for somebody who may not make one.
  final VoidCallback? onCreate;

  static const _gap = 14.0;

  @override
  Widget build(BuildContext context) {
    final start = useFocusNode(debugLabel: "Start of the organizations");
    return LayoutBuilder(
      builder: (context, place) {
        final small = context.isMobile;
        // All of it stands in the middle, so one more moves the others up by half.
        Offset at(double index) =>
            Offset(0, (index - places.length / 2) * (_lyingHeight + _gap));
        final numbers = {
          for (final (index, place) in places.whereType<JoinedPlace>().indexed)
            place.id: index + 1,
        };
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ReadingStart(focusNode: start),
            if (places.isNotEmpty)
              Flexible(
                child: SingleChildScrollView(
                  primary: true,
                  padding: EdgeInsets.all(context.spacing.space2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: _gap,
                    children: [
                      for (final (index, it) in places.indexed)
                        SizedBox(
                          key: ValueKey(it.id),
                          height: _lyingHeight,
                          child: _Place(
                            motion: it.motion,
                            page: place.maxHeight,
                            at: at(index.toDouble()),
                            child: _PlaceCard(
                              place: it,
                              number: small ? null : numbers[it.id],
                              onOpen: onOpen,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.all(context.spacing.space2),
              child: _Place(
                page: place.maxHeight,
                at: at(places.length.toDouble()),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: context.spacing.space4,
                  children: [
                    if (onCreate case final onCreate?)
                      _NewPlace(onPressed: onCreate)
                    else
                      const _CreatingNotOpen(),
                    _Invited(
                      explained: places.isEmpty,
                      child: _JoinField(
                        waiting: waiting,
                        // The number keys open organizations again.
                        onUsed: start.requestFocus,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Begins a new organization.
class _NewPlace extends StatelessWidget {
  const _NewPlace({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    label: "New organization",
    radius: _TiltedCard.radius,
    fill: context.colors.surfaceRaised,
    onPressed: onPressed,
    child: _WayIn(
      icon: Icons.add_rounded,
      title: "New organization",
      text: "Start your own and bring your team.",
      end: context.isMobile
          ? null
          : const CommandKeysDisplay(ItemCommands.create),
    ),
  );
}

/// The field for an invite. It is [explained] to somebody who has not joined
/// anything yet.
class _Invited extends StatelessWidget {
  const _Invited({required this.explained, required this.child});

  final bool explained;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260),
    curve: Curves.easeInOutCubic,
    padding: explained
        ? EdgeInsets.fromLTRB(
            context.spacing.space4,
            0,
            context.spacing.space4,
            context.spacing.space3,
          )
        : EdgeInsets.zero,
    decoration: BoxDecoration(
      color: context.colors.surfaceRaised.withValues(alpha: explained ? 1 : 0),
      borderRadius: BorderRadius.circular(_TiltedCard.radius),
    ),
    child: AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.bottomCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (explained)
            const _WayIn(
              icon: Icons.mail_outline_rounded,
              title: "Join a team",
              text: "Ask somebody in it for an invite link, and paste it here.",
              // In line with the choice above it.
              inset: EdgeInsets.fromLTRB(6, 14, 0, 14),
            ),
          KeyedSubtree(key: const ValueKey("field"), child: child),
        ],
      ),
    ),
  );
}

/// An icon with what it is for beside it.
class _WayIn extends StatelessWidget {
  const _WayIn({
    required this.icon,
    required this.title,
    required this.text,
    this.inset = const EdgeInsets.fromLTRB(22, 14, 18, 14),
    this.end,
  });

  final IconData icon;
  final String title;
  final String text;
  final EdgeInsets inset;
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    final brand = context.colors.contentBrand;
    return Padding(
      padding: inset,
      child: Row(
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: brand.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: SizedBox.square(
              dimension: 44,
              child: Icon(icon, color: brand),
            ),
          ),
          SizedBox(width: context.spacing.space5),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: texts.titleMedium),
                Text(
                  text,
                  style: texts.bodySmall!.copyWith(
                    color: context.colors.contentSecondary,
                  ),
                ),
              ],
            ),
          ),
          ?end,
        ],
      ),
    );
  }
}
