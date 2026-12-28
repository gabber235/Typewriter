import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "apply_bar.dart";
part "delete_organization.dart";
part "facts.dart";
part "hand_over.dart";
part "identity.dart";

/// Where the founder of the open organization changes it, hands it over or
/// deletes it. Nobody else gets in.
@RoutePage()
class OrganizationSettingsPage extends HookConsumerWidget {
  const OrganizationSettingsPage({super.key});

  /// Leaves the last row free of the bar that floats over the page.
  static const _belowPage = 96.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final founds = ref.watch(foundsOrganizationProvider);
    final organization = ref.watch(organizationProvider);
    // Somebody who hands it over sees here how it went. Whoever never was the
    // founder has nothing to see.
    final stayed = useRef(false);
    if (founds ?? false) stayed.value = true;
    final strayed = founds == false && !stayed.value;
    useEffect(() {
      if (!strayed) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        Notices.of(context).problem(
          "Only the founder can open the settings of this organization.",
        );
        unawaited(_toPeople(context));
      });
      return null;
    }, [strayed]);

    final side = context.responsive(mobile: 16.0, tablet: 24.0, desktop: 32.0);
    return PagePane(
      id: "organization-settings",
      child: Section(
        margin: EdgeInsets.zero,
        child: organization(
          name: "organization",
          loading: Shimmer(
            label: "settings",
            child: _Settings(organization: _sample, side: side),
          ),
          empty: (organization) => switch (organization) {
            final organization? when stayed.value && founds == false =>
              _HandedOver(organization),
            _? when founds ?? false => null,
            _ => Shimmer(
              label: "settings",
              child: _Settings(organization: _sample, side: side),
            ),
          },
          builder: (organization) =>
              _Settings(organization: organization!, side: side, live: true),
        ),
      ),
    );
  }

  static final _sample = organizationToShow(
    organizationId: skir.recordId("organization:sample"),
    name: "your_organization",
    logoUrl: "",
  );
}

/// Runs what a person asked for with a button. It fails at that button, or in a
/// notice once a person no longer sees the button, and nowhere else.
///
/// [action] returns what a person must still hear, if it already stands on the
/// page. The choice for the same at any action replaces this once it is there.
Future<void> _tellingHere(
  BuildContext context,
  Future<String?> Function() action,
) async {
  final teller = Notices.of(context);
  // Another page lies over this one, which stays as it was below.
  final route = ModalRoute.of(context);
  bool seen() => context.mounted && (route?.isCurrent ?? true);
  try {
    final refusal = await action();
    if (refusal != null && !seen()) teller.problem(refusal);
  } on Exception catch (error) {
    if (seen()) rethrow;
    teller.problem(ButtonFault(error).message);
  }
}

Future<void> _toPeople(BuildContext context) =>
    context.router.navigate(const PeopleRoute());

/// Everything on the page. Without [live] it is only there for its shapes.
class _Settings extends HookConsumerWidget {
  const _Settings({
    required this.organization,
    required this.side,
    this.live = false,
  });

  final skir.Organization organization;
  final double side;
  final bool live;

  /// From here on the card has room beside the fields.
  static const _twoColumns = 720.0;
  static const _stageWidth = 384.0;
  static const _widest = 1080.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = live
        ? ref.watch(organizationDraftingProvider)
        : const OrganizationDraft();
    final drafting = ref.read(organizationDraftingProvider.notifier);
    final applying = useButtonController();
    useListenable(applying);
    final spacing = context.spacing;
    final name = draft.nameOf(organization);
    final picture = draft.pictureOf(organization);
    final editable = live && !applying.running;

    final look = _LookStage(
      child: OrganizationLook(
        identity: organization.organizationId.id,
        name: name.isEmpty ? "Your organization" : name.formatted,
        picture: picture,
        onPicture: editable ? drafting.choosePicture : null,
      ),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NameField(name: name, enabled: editable, onApply: applying.press),
        SizedBox(height: spacing.space4),
        _Facts(organization),
      ],
    );

    return ManagedActionSet(
      shortcuts: [
        if (draft.changes(organization))
          ActionShortcut(
            command: ItemCommands.mainAction,
            label: "Apply",
            description: "Apply the new name and picture",
            priority: 10,
            onInvoke: (_) => applying.press(),
          ),
      ],
      child: Stack(
        children: [
          Positioned.fill(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PageHeading(
                    title: "Settings",
                    subtext: "Only you can see this page, as the founder.",
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: _widest),
                        child: LayoutBuilder(
                          builder: (context, place) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (place.maxWidth >= _twoColumns)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: spacing.space8,
                                  children: [
                                    SizedBox(
                                      width: _stageWidth,
                                      child: Rises(child: look),
                                    ),
                                    Expanded(child: Rises(child: words)),
                                  ],
                                )
                              else ...[
                                Rises(child: look),
                                SizedBox(height: spacing.space6),
                                Rises(child: words),
                              ],
                              SizedBox(height: spacing.space8),
                              Rises(child: _LastingThings(organization)),
                              const SizedBox(
                                height: OrganizationSettingsPage._belowPage,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (live)
            Positioned(
              left: spacing.space4,
              right: spacing.space4,
              bottom: spacing.space4,
              child: _ApplyBar(organization: organization, applying: applying),
            ),
        ],
      ),
    );
  }
}

/// What stands on the page for somebody who just was the founder.
class _HandedOver extends ConsumerWidget {
  const _HandedOver(this.organization);

  final skir.Organization organization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final founder = ref
        .watch(organizationMembersProvider)
        .value
        ?.firstWhereOrNull((it) => it.userId == organization.founderId);
    return StandIn(
      act: TypewriterAct.sayingGoodbye,
      title: "${founder?.shownName ?? "Someone else"} is the founder now",
      text:
          "You are still a member of ${organization.name.formatted}, without "
          "its settings.",
      actions: [
        Button(
          label: "Go to People",
          strength: ButtonStrength.solid,
          onPressed: () => _toPeople(context),
        ),
      ],
    );
  }
}

/// What stays that way: handing the organization over and deleting it.
class _LastingThings extends StatelessWidget {
  const _LastingThings(this.organization);

  final skir.Organization organization;

  /// From here on both lie beside each other.
  static const _beside = 640.0;

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    final handOver = HandOverRow(organization);
    final delete = DeleteOrganizationRow(organization);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: "Lasting changes"),
        SizedBox(height: spacing.space2),
        LayoutBuilder(
          builder: (context, place) => place.maxWidth < _beside
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: spacing.space3,
                  children: [handOver, delete],
                )
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: spacing.space4,
                    children: [
                      Expanded(child: handOver),
                      Expanded(child: delete),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// One lasting thing, what it does, and the button to it.
class _LastingThing extends StatelessWidget {
  const _LastingThing({
    required this.icon,
    required this.title,
    required this.text,
    required this.button,
  });

  final IconData icon;
  final String title;
  final String text;
  final Widget button;

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    final texts = context.theme.textTheme;
    final quiet = context.colors.contentSecondary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.canvas,
        borderRadius: context.shapes.largeBorderRadius,
      ),
      child: Padding(
        padding: EdgeInsets.all(spacing.space5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              spacing: spacing.space2,
              children: [
                Icon(icon, size: 20, color: quiet),
                Expanded(child: Text(title, style: texts.titleMedium)),
              ],
            ),
            SizedBox(height: spacing.space2),
            Text(text, style: texts.bodyMedium?.copyWith(color: quiet)),
            SizedBox(height: spacing.space4),
            button,
          ],
        ),
      ),
    );
  }
}
