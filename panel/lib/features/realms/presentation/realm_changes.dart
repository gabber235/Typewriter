import "package:typewriter_panel/typewriter_panel.dart";

part "realm_changes.g.dart";

@riverpod
AnchoredPopupController realmChangesPopup(Ref ref, AuthoringScope scope) {
  final controller = AnchoredPopupController();
  ref.onDispose(() {
    controller
      ..close(reason: PopupCloseReason.scopeChanged)
      ..dispose();
  });
  return controller;
}

/// The shortcut belongs to the active realm, independently of popup focus.
class RealmChangesShortcut extends HookConsumerWidget {
  const RealmChangesShortcut({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(selectedAuthoringScopeProvider);
    final popup = scope == null
        ? null
        : ref.watch(realmChangesPopupProvider(scope));
    final router = ref.watch(navigationRouterProvider);
    useEffect(() {
      var path = router.currentPath;
      void changed() {
        if (path == router.currentPath) return;
        path = router.currentPath;
        popup?.close(reason: PopupCloseReason.navigated);
      }

      router.addListener(changed);
      return () {
        router.removeListener(changed);
        popup?.close(reason: PopupCloseReason.scopeChanged);
      };
    }, [router, popup]);
    final enabled =
        popup != null &&
        ref.watch(currentInteractionModeProvider) is NormalMode &&
        !ref.watch(realmInteractionProvider).suspended;
    final actions = <ActionShortcut>[
      if (enabled)
        ActionShortcut(
          command: GeneralCommands.realmChanges,
          priority: 20,
          show: false,
          onInvoke: (_) => popup.openFocused(),
        ),
    ];
    return RegisteredActionShortcuts(
      shortcuts: actions,
      child: ActionSet(shortcuts: actions, child: child),
    );
  }
}

/// What of the work of a person needs them now: the changes of the realm they
/// are in, or elsewhere what did not get saved.
class WorkspaceActivityButton extends ConsumerWidget {
  const WorkspaceActivityButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(selectedAuthoringScopeProvider);
    return scope == null
        ? const UnsavedWorkButton()
        : RealmChangesButton(key: ValueKey(scope), scope: scope);
  }
}

/// Opens the changes of a realm, and says in a word what they ask for. With
/// everything published there is nothing to see.
class RealmChangesButton extends HookConsumerWidget {
  const RealmChangesButton({required this.scope, super.key});
  final AuthoringScope scope;

  /// How long it says that everything went out.
  static const publishedFor = Duration(milliseconds: 2500);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final popup = ref.watch(realmChangesPopupProvider(scope));
    final open =
        useListenableSelector(popup, () => popup.presentation) !=
        PopupPresentation.closed;
    final now = _useLastStatus(ref.watch(realmChangesProvider(scope)));
    // From every status, since a quick publish is over before it would show.
    final published = _useJustPublished(now.status);
    final (:status, :working) = useDeferredValue(now);
    final quiet = status is QuietRealmChanges && !published && !open;

    // It is open before the realm compared for the first time.
    final comparing = working && status is QuietRealmChanges;
    Widget trigger() => ElasticSwitcher(
      child: quiet
          ? null
          : StatusButton(
              key: const ValueKey("changes"),
              icon: comparing ? Icons.arrow_upward_rounded : status.icon,
              label: comparing ? "Checking" : status.label,
              color: comparing
                  ? context.colors.contentSecondary
                  : status.color(context),
              working: working,
              tooltip: "See what changed",
              command: GeneralCommands.realmChanges,
              onPressed: popup.openFocused,
            ),
    );
    Widget card(BuildContext context, VoidCallback close) =>
        RealmChangesContent(scope: scope, onClose: close);
    return SheetOnPhone(
      controller: popup,
      content: card,
      trigger: trigger(),
      popup: AnchoredPopup(
        controller: popup,
        previews: false,
        targetAnchor: Alignment.bottomRight,
        popupAnchor: Alignment.topRight,
        offset: Offset(0, context.spacing.space2),
        // The review takes what it needs.
        maxWidth: double.infinity,
        maxHeight: MediaQuery.sizeOf(context).height * .88,
        builder: (context, _) => trigger(),
        popupBuilder: card,
      ),
    );
  }

  /// A realm checks after every save. What it said before stays meanwhile.
  static ({RealmChangesStatus status, bool working}) _useLastStatus(
    RealmChangesState state,
  ) {
    final last = useRef<RealmChangesStatus>(const RealmChangesStatus.quiet());
    final now = state.status;
    if (now != null) last.value = now;
    return (
      status: last.value,
      working:
          now == null ||
          now is PublishingRealmChanges ||
          now is UnansweredRealmChanges,
    );
  }

  static bool _useJustPublished(RealmChangesStatus status) {
    final before = usePrevious(status);
    final published = useState(false);
    useEffect(() {
      if (before is! PublishingRealmChanges || status is! QuietRealmChanges) {
        published.value = false;
        return null;
      }
      published.value = true;
      return Timer(publishedFor, () => published.value = false).cancel;
    }, [status]);
    return published.value;
  }
}

/// Provider boundary for the same live content on desktop and mobile.
class RealmChangesContent extends HookConsumerWidget {
  const RealmChangesContent({
    required this.scope,
    required this.onClose,
    super.key,
  });
  final AuthoringScope scope;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    final state = ref.watch(realmChangesProvider(scope));
    final look = realmReviewViewProvider(scope);
    return RealmChangesView(
      state: state,
      review: useMemoized(
        () => RealmReview(resources: state.resources, document: document),
        [state, document],
      ),
      view: ref.watch(look),
      look: ref.read(look.notifier),
      work: ref.read(localWorkControllerProvider),
      onClose: onClose,
      editingPaused: ref.watch(realmInteractionProvider).suspended,
      openLocation: (location) async {
        ref
            .read(realmChangesPopupProvider(scope))
            .close(reason: PopupCloseReason.navigated);
        final opened = await ref.read(
          openRealmChangesLocationProvider(scope, location).future,
        );
        if (!opened && context.mounted) {
          Teller.of(context).problem("This resource is no longer available");
        }
      },
    );
  }
}
