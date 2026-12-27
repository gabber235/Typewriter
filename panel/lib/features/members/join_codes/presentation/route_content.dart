import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Coordinates join code generation, live projection display, selection, and
/// bulk revocation for the route. It keeps transient UI intent locally while
/// [OrganizationJoinCodes] remains the owner of server backed code state.
/// Bulk revocation submits captured visible ids sequentially and stops at the
/// first failed or uncertain reply. Local work owns each submission separately.
class JoinCodesTab extends HookConsumerWidget {
  const JoinCodesTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final codesAsync = ref.watch(visibleOrganizationJoinCodesProvider);
    final rolesAsync = ref.watch(organizationRolesProvider);
    final selectedCodes = useState<Set<skir.RecordId>>({});
    final joinCodeOptions = useState(const JoinCodeOptions());
    final liveCodes = useRef<List<skir.JoinCode>>([]);

    final revoking = useButtonController();

    // The card reveals the code it generated until the code leaves the
    // authoritative list, by revocation or by its single use; a new key then
    // resets the card so it never offers a code that no longer works.
    final generatedCode = useRef<String?>(null);
    final generatedCodeCard = useState(0);
    ref.listen(organizationJoinCodesProvider, (previous, next) {
      bool lists(AsyncValue<List<skir.JoinCode>>? codes) =>
          codes?.value?.any((code) => code.code.id == generatedCode.value) ??
          false;
      if (generatedCode.value == null || !lists(previous) || lists(next)) {
        return;
      }
      generatedCode.value = null;
      generatedCodeCard.value++;
    });

    useEffect(() {
      final codeIds = liveCodes.value.map((code) => code.code).toSet();
      final validSelection = selectedCodes.value.intersection(codeIds);
      if (validSelection.length == selectedCodes.value.length) return null;

      selectedCodes.value = selectedCodes.value.intersection(codeIds);
      return null;
    }, [liveCodes.value, selectedCodes.value]);

    Future<void> revokeSelection() async {
      final codeIds = liveCodes.value.map((code) => code.code).toSet();
      final codesToRevoke = selectedCodes.value.intersection(codeIds);
      if (codesToRevoke.isEmpty) {
        selectedCodes.value = {};
        return;
      }

      for (final code in codesToRevoke) {
        await ref.executeMembership(
          ref.membershipCommands.revoke(code),
          (response) => response.requireAccepted(),
        );
      }
      selectedCodes.value = {};
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Card(
            margin: EdgeInsets.only(bottom: context.spacing.space4),
            child: Padding(
              padding: EdgeInsets.all(context.spacing.space4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SecretField(
                    key: ValueKey(generatedCodeCard.value),
                    title: "Join Code",
                    description: "Generate a unique join code to invite new members to your organization.",
                    prefix: joinCodeUrlPrefix,
                    onGenerate: () async {
                      final revealed = await ref.executeMembership(
                        ref.membershipCommands.generate(
                          options: joinCodeOptions.value,
                        ),
                        (response) => response.requireAccepted(),
                      );
                      generatedCode.value = revealed.value;
                      return revealed;
                    },
                    generateButtonText: "Generate Join Code",
                    regenerateButtonText: "New Join Code",
                    copyButtonText: "Copy Join Code",
                  ),
                  SizedBox(height: context.spacing.space2),
                  rolesAsync.when(
                    data: (roles) => JoinCodeSettings(
                      initialOptions: joinCodeOptions.value,
                      availableRoles: roles,
                      onOptionsChanged: (options) =>
                          joinCodeOptions.value = options,
                    ),
                    loading: () => Shimmer(
                      label: "options",
                      child: JoinCodeSettings(
                        initialOptions: joinCodeOptions.value,
                        availableRoles: const [],
                        onOptionsChanged: (_) {},
                      ),
                    ),
                    error: (error, stack) => const Admonition.danger(
                      child: Text("The advanced options did not load"),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsetsGeometry.symmetric(vertical: 12),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Text(
                  "Active Join Codes",
                  style: theme.textTheme.titleMedium,
                ),
              ),
              PinnedHeaderSliver(
                child: AnimatedSize(
                  duration: 800.ms,
                  alignment: Alignment.topLeft,
                  curve: ElasticOutCurve(0.9),
                  child: AnimatedSwitcher(
                    duration: 400.ms,
                    child: selectedCodes.value.isEmpty
                        ? const SizedBox.shrink()
                        : BulkJoinCodeActions(
                            selectedCount: selectedCodes.value.length,
                            revoking: revoking,
                            onRevoke: revokeSelection,
                            onClearSelection: () => selectedCodes.value = {},
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
        codesAsync(
          name: "Join Codes",
          builder: (codes) {
            liveCodes.value = codes;
            return SliverStaggerScope(
              sliver: context.isDesktop
                  ? JoinCodesTable(
                      codes: codes,
                      selectedCodes: selectedCodes,
                      onRevokeSelection: revoking.press,
                    )
                  : JoinCodesCardList(
                      codes: codes,
                      selectedCodes: selectedCodes,
                      onRevokeSelection: revoking.press,
                    ),
            );
          },
          loading: const SliverFillRemaining(
            child: Shimmer(
              label: "join codes",
              fades: true,
              child: JoinCodesSample(),
            ),
          ),
          error: (title, details) => SliverFillRemaining(
            hasScrollBody: false,
            child: ErrorScreen(
              title: title,
              details: details,
              behind: const JoinCodesSample(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Made up join codes, for the shapes of [Shimmer] and [Ghost].
class JoinCodesSample extends HookWidget {
  const JoinCodesSample({super.key});

  static const _made = [
    ("KQ7P2MXWVN", 20),
    ("H3RT9BZC", null),
    ("W8LNDG4JYEKQ", 3),
    ("P5XVM2SA", 90),
    ("C9QKHTRW7B", null),
    ("J4ZNYPLD", 46),
  ];

  static List<skir.JoinCode> _codes(DateTime now, int rows) => [
    for (var index = 0; index < rows; index++)
      if (_made[index % _made.length] case (final code, final hours))
        skir.JoinCode(
          code: skir.recordId("join_code:$code$index"),
          createdAt: now,
          expiresAt: hours == null ? null : now.add(Duration(hours: hours)),
          singleUse: index.isEven,
          autoAccept: skir.JoinCode_AutoAccept(roleIds: const []),
        ),
  ];

  @override
  Widget build(BuildContext context) {
    final now = useMemoized(() => clock.now().toUtc());
    final selectedCodes = useState<Set<skir.RecordId>>({});
    return SampleSliver(
      rowHeight: 56,
      builder: (context, rows) {
        final codes = _codes(now, rows);
        return context.isDesktop
            ? JoinCodesTable(
                codes: codes,
                selectedCodes: selectedCodes,
                onRevokeSelection: () {},
              )
            : JoinCodesCardList(
                codes: codes,
                selectedCodes: selectedCodes,
                onRevokeSelection: () {},
              );
      },
    );
  }
}
