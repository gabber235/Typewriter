part of "route.dart";

/// How long a card takes to come or go before the others may close the gap.
const _moves = Duration(milliseconds: 300);

/// Keeps what a person saw in its place, see [arrangeOrganizations].
List<OrganizationPlace> _usePlaces(
  List<skir.Organization> organizations,
  List<skir.UserJoinRequest> requests,
) {
  final places = useRef<List<OrganizationPlace>?>(null);
  final settled = useState(0);
  useMemoized(
    () => places.value = arrangeOrganizations(
      organizations: organizations,
      requests: requests,
      before: places.value,
    ),
    [organizations, requests],
  );
  final moving = places.value!.any(
    (place) => place.motion != PlaceMotion.stands,
  );
  useEffect(() {
    if (!moving) return null;
    final still = Timer(_moves, () {
      places.value = settleOrganizations(places.value!);
      settled.value++;
    });
    return still.cancel;
  }, [organizations, requests, moving]);
  return places.value!;
}

/// The cards of a person's organizations, next to each other or, on a phone,
/// below each other.
class _OrganizationCards extends StatelessWidget {
  const _OrganizationCards({
    required this.places,
    required this.page,
    required this.onOpen,
  });

  final List<OrganizationPlace> places;

  /// How wide the page around them is.
  final double page;
  final ValueChanged<skir.Organization> onOpen;

  static const _gap = 20.0;
  static const _narrowest = 208.0;
  static const _usual = 225.0;

  /// How wide [count] cards next to each other like to be.
  static double widthOf(int count) => count * (_usual + _gap) - _gap;

  static int _columnsIn(double width, {required bool small}) =>
      small ? 1 : max(1, ((width + _gap) / (_narrowest + _gap)).floor());

  /// How high [count] cards are together when they stand next to each other in
  /// [width].
  static double heightOf(int count, double width) =>
      (count / _columnsIn(width, small: false)).ceil() *
      (_standingHeight + _gap);

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.crossAxisExtent;
      final small = context.isMobile;
      final columns = _columnsIn(width, small: small);
      final gap = small ? 12.0 : _gap;
      final height = small ? _lyingHeight : _standingHeight;
      final cell = Size((width - gap * (columns - 1)) / columns, height);
      final numbers = {
        for (final (index, place)
            in places.whereType<JoinedPlace>().take(9).indexed)
          place.id: index + 1,
      };
      return SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: height,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
        ),
        delegate: SliverChildBuilderDelegate(
          childCount: places.length,
          findChildIndexCallback: (key) {
            final index = places.indexWhere((it) => ValueKey(it.id) == key);
            return index < 0 ? null : index;
          },
          (context, index) {
            final place = places[index];
            return _Place(
              key: ValueKey(place.id),
              motion: place.motion,
              page: page,
              at: Offset(
                (page - width) / 2 + (index % columns) * (cell.width + gap),
                (index ~/ columns) * (cell.height + gap),
              ),
              child: _PlaceCard(
                place: place,
                number: small ? null : numbers[place.id],
                onOpen: onOpen,
              ),
            );
          },
        ),
      );
    },
  );
}

/// Brings a card, takes it away, and lets it glide when its place changes. What
/// stands below the cards glides with them.
class _Place extends HookWidget {
  const _Place({
    required this.page,
    required this.at,
    required this.child,
    this.motion = PlaceMotion.stands,
    super.key,
  });

  final PlaceMotion motion;

  /// How wide the page is. In another window every place is another one, so
  /// nothing glides then.
  final double page;

  /// Where it is on the page, from anywhere that stays the same.
  final Offset at;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final there = useSpringTo(
      motion == PlaceMotion.leaves ? 0 : 1,
      still: still,
      stiffness: 380,
      damping: 34,
    );
    final deals = useAnimationController(
      duration: const Duration(milliseconds: 520),
      initialValue: motion == PlaceMotion.comes && !still ? 0 : 1,
    );
    useEffect(() {
      if (deals.value < 1) unawaited(deals.forward());
      return null;
    }, const []);
    final glide = useAnimationController(
      duration: const Duration(milliseconds: 380),
      initialValue: 1,
    );
    final last = useRef((at: at, page: page));
    final from = useRef(Offset.zero);
    Offset shift() =>
        from.value * (1 - Curves.easeInOutCubic.transform(glide.value));
    if (last.value != (at: at, page: page)) {
      from.value = last.value.page == page && !still
          ? last.value.at + shift() - at
          : Offset.zero;
      last.value = (at: at, page: page);
    }
    useEffect(() {
      if (from.value != Offset.zero) unawaited(glide.forward(from: 0));
      return null;
    }, [at, page]);

    return AnimatedBuilder(
      animation: Listenable.merge([there.controller, deals, glide]),
      child: ExcludeInteraction(
        excluding: motion == PlaceMotion.leaves,
        child: Rises(child: child),
      ),
      builder: (context, child) {
        final dealt = Curves.easeOutBack.transform(deals.value);
        final present = clampDouble(there.value, 0, 1);
        final shown =
            present * Curves.easeOut.transform(min(1, deals.value * 2.5));
        final offset = shift() + Offset(-26 * (1 - dealt), 34 * (1 - dealt));
        final scale = (0.88 + 0.12 * present) * (0.94 + 0.06 * dealt);
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.translationValues(offset.dx, offset.dy, 0)
            ..rotateZ(-0.16 * (1 - dealt))
            ..scaleByDouble(scale, scale, 1, 1),
          child: Opacity(opacity: shown, child: child),
        );
      },
    );
  }
}

/// What the page says to a person who comes in at [time].
String greetingAt(DateTime time) => switch (time.hour) {
  < 5 => "Still up? Where to?",
  < 12 => "Good morning. Where to?",
  < 18 => "Good afternoon. Where to?",
  _ => "Good evening. Where to?",
};

/// The organizations of a person, with the two ways into another one below
/// them. With many they go beside the search field, and on a phone to the
/// bottom, where a thumb reaches.
///
/// Without [create] and [join] it only shows its shapes.
class _OrganizationDesk extends HookWidget {
  const _OrganizationDesk({
    required this.places,
    required this.onOpen,
    this.create,
    this.join,
  });

  final List<OrganizationPlace> places;
  final ValueChanged<skir.Organization> onOpen;
  final _Choice? create;
  final _Choice? join;

  /// More than fits next to a glance.
  static const _many = 8;

  /// The most next to each other.
  static const _aRow = 4;

  @override
  Widget build(BuildContext context) {
    final small = context.isMobile;
    final spacing = context.spacing;
    // Noon does not type the page anew.
    final greeting = useMemoized(() => greetingAt(clock.now()));
    final wanted = useTextEditingController();
    useListenable(wanted);
    final letters = wanted.text.trim().toLowerCase().replaceAll(" ", "_");
    final many = places.length > _many;
    final found = !many || letters.isEmpty
        ? places
        : [
            for (final place in places)
              if (place.name.toLowerCase().contains(letters)) place,
          ];
    final buttons = [
      _button(
        join,
        small ? "Join" : "Join with a link",
        Icons.link_rounded,
        small: small,
      ),
      _button(
        create,
        small ? "New" : "New organization",
        Icons.add_rounded,
        small: small,
        command: small ? null : ItemCommands.create,
      ),
    ];
    final heading = Semantics(
      header: true,
      child: DefaultTextStyle.merge(
        textAlign: small ? TextAlign.start : TextAlign.center,
        child: TypedText.told(
          greeting,
          style: small
              ? Theme.of(context).textTheme.headlineSmall
              : Theme.of(context).textTheme.displaySmall,
        ),
      ),
    );
    final field = EditorTextField(
      controller: wanted,
      semanticLabel: "Find an organization",
      look: const FieldLook(
        hint: "Find an organization",
        leading: Icon(Icons.search_rounded),
      ),
      onSubmitted: (_) {
        final first = found.whereType<JoinedPlace>().firstOrNull;
        if (first != null) onOpen(first.organization);
      },
    );

    final cards = LayoutBuilder(
      builder: (context, place) {
        // A few stand in the middle instead of hanging on the left.
        final wide = _OrganizationCards.widthOf(min(places.length, _aRow));
        final side = max(
          small ? spacing.space4 : spacing.space8,
          (place.maxWidth - wide) / 2,
        );
        return CustomScrollView(
          primary: true,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.only(
                top: small
                    ? spacing.space4
                    : many
                    ? spacing.space12
                    : max(spacing.space12, place.maxHeight * 0.22),
                bottom: small ? spacing.space4 : spacing.space12 * 2,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: spacing.space4),
                      child: Align(
                        alignment: small
                            ? Alignment.centerLeft
                            : Alignment.center,
                        child: heading,
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        if (many) ...[
                          SliverGap(small ? spacing.space5 : spacing.space8),
                          SliverToBoxAdapter(
                            child: Row(
                              spacing: spacing.space2,
                              children: [
                                Expanded(child: field),
                                if (!small) ...buttons,
                              ],
                            ),
                          ),
                        ],
                        SliverGap(
                          small || many ? spacing.space5 : spacing.space8,
                        ),
                        const SliverToBoxAdapter(child: _ReadingStart()),
                        if (found.isEmpty)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                vertical: spacing.space8,
                              ),
                              child: StandIn(
                                title: "None of yours is called that",
                                text: "Try fewer letters.",
                                actions: [
                                  Button(
                                    label: "Show all",
                                    onPressed: wanted.clear,
                                  ),
                                ],
                              ),
                            ),
                          )
                        else
                          _OrganizationCards(
                            places: found,
                            page: place.maxWidth,
                            onOpen: onOpen,
                          ),
                      ],
                    ),
                  ),
                  if (!small && !many)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.only(top: spacing.space8),
                        child: _Place(
                          page: place.maxWidth,
                          at: Offset(
                            0,
                            _OrganizationCards.heightOf(
                              places.length,
                              place.maxWidth - side * 2,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: spacing.space2,
                            children: buttons,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
    if (!small) return cards;
    return Column(
      children: [
        Expanded(child: cards),
        ColoredBox(
          color: context.colors.canvas,
          child: Padding(
            padding: EdgeInsets.all(spacing.space3),
            child: Row(
              spacing: spacing.space2,
              children: [for (final button in buttons) Expanded(child: button)],
            ),
          ),
        ),
      ],
    );
  }

  Widget _button(
    _Choice? choice,
    String label,
    IconData icon, {
    required bool small,
    Command? command,
  }) {
    final button = Button(
      label: label,
      icon: Icon(icon),
      size: small ? ButtonSize.large : ButtonSize.medium,
      command: command,
      onPressed: choice?.popup.openFocused ?? () {},
    );
    return choice == null
        ? button
        : _OpensCard(choice: choice, trigger: button);
  }
}
