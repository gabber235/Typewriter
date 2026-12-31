import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Keeps realm content visible while blocking interaction when its connection
/// gate is not online.
///
/// The application provider owns connection truth. This widget owns only the
/// presentation response: existing content remains mounted, interaction is
/// excluded, and the veil offers retry only when the caller provides it.
class RealmSuspensionBarrier extends StatelessWidget {
  const RealmSuspensionBarrier({
    required this.interaction,
    required this.child,
    this.realm,
    this.onRetry,
    super.key,
  });

  final RealmInteractionState interaction;
  final skir.RealmInstance? realm;
  final VoidCallback? onRetry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final suspended = interaction.suspended;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        ExcludeInteraction(excluding: suspended, child: child),
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !suspended,
            child: ElasticSwitcher(
              child: suspended
                  ? _RealmSuspensionVeil(
                      key: ValueKey(interaction.connectionState),
                      connectionState: interaction.connectionState,
                      realm: realm,
                      onRetry: onRetry,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }
}

/// Dims a noncritical control while the selected realm is suspended.
class RealmSuspensionInline extends StatelessWidget {
  const RealmSuspensionInline({
    required this.suspended,
    required this.child,
    super.key,
  });

  final bool suspended;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return ExcludeInteraction(
      excluding: suspended,
      child: AnimatedOpacity(
        opacity: suspended ? 0.42 : 1,
        duration: duration,
        child: child,
      ),
    );
  }
}

/// Accessible blocking surface describing the current connection outcome.
///
/// A check is usually over before anybody could read that there is one, and the
/// content below shows itself that it loads. Only one that takes long is told.
class _RealmSuspensionVeil extends HookWidget {
  const _RealmSuspensionVeil({
    required this.connectionState,
    required this.realm,
    required this.onRetry,
    super.key,
  });

  final RealmConnectionState connectionState;
  final skir.RealmInstance? realm;
  final VoidCallback? onRetry;

  static const _worthTelling = Duration(seconds: 2);

  @override
  Widget build(BuildContext context) {
    final long = useState(false);
    useTimer(_worthTelling, (_) => long.value = true, repeat: false);
    if (connectionState == RealmConnectionState.checking && !long.value) {
      return const SizedBox.expand();
    }
    return Semantics(
      container: true,
      liveRegion: true,
      label: _semanticLabel,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(context.spacing.space4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: _ConnectionCard(
                  connectionState: connectionState,
                  realm: realm,
                  onRetry: onRetry,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String get _semanticLabel => switch (connectionState) {
    RealmConnectionState.checking => "Checking realm connection",
    RealmConnectionState.offline =>
      "Realm connection lost. Changes are paused.",
    RealmConnectionState.unavailable => "Realm unavailable",
    RealmConnectionState.notSelected || RealmConnectionState.online => "",
  };
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({
    required this.connectionState,
    required this.realm,
    required this.onRetry,
  });

  final RealmConnectionState connectionState;
  final skir.RealmInstance? realm;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final content = _content;
    final color = context.isDarkMode
        ? context.colors.surfaceRaised
        : context.colors.surface;
    final retry =
        connectionState == RealmConnectionState.offline ||
            connectionState == RealmConnectionState.unavailable
        ? onRetry
        : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: context.shapes.largeBorderRadius,
        boxShadow: [
          BoxShadow(
            color: context.colors.shadow.withValues(alpha: 0.16),
            blurRadius: 32,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Surface(
        color: color,
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: context.spacing.space2,
            children: [
              SizedBox(
                height: 132,
                child: TypewriterCharacter(
                  doing: switch (connectionState) {
                    // It comes back by itself, so somebody is working on it.
                    RealmConnectionState.checking ||
                    RealmConnectionState.offline => TypewriterAct.reconnecting,
                    _ => TypewriterAct.disconnected,
                  },
                ),
              ),
              SizedBox(height: context.spacing.space1),
              Text(
                content.title,
                style: text.headlineSmall,
                textAlign: TextAlign.center,
              ),
              Text(
                content.description,
                style: text.bodyMedium?.copyWith(
                  color: context.colors.contentSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              if (connectionState == RealmConnectionState.offline &&
                  realm != null)
                ConnectionIndicator(
                  isOnline: false,
                  lastSeen: realm?.state.updatedAt,
                ),
              if (retry != null)
                Padding(
                  padding: EdgeInsets.only(top: context.spacing.space2),
                  child: Button(
                    label: "Check again",
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: retry,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  ({String title, String description})
  get _content => switch (connectionState) {
    RealmConnectionState.checking => (
      title: "Checking realm connection",
      description: "Hold on while we confirm that this realm is online.",
    ),
    RealmConnectionState.offline => (
      title: "Realm connection lost",
      description:
          "Changes to '${realm?.ownerHost.name.formatted ?? "this realm"}' are paused. Everything will resume automatically when the connection returns.",
    ),
    RealmConnectionState.unavailable => (
      title: "Realm unavailable",
      description: "We could not confirm this realm is available. Check again or choose another realm.",
    ),
    RealmConnectionState.notSelected || RealmConnectionState.online => (
      title: "Realm online",
      description: "The realm is ready.",
    ),
  };
}
