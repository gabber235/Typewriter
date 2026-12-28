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
    final theme = Theme.of(context);
    final content = _content;
    return Material(
      color: theme.colorScheme.surfaceContainerHigh,
      elevation: 24,
      shadowColor: context.colors.shadow.withValues(alpha: 0.28),
      borderRadius: context.shapes.largeBorderRadius,
      clipBehavior: Clip.hardEdge,
      child: Surface(
        color: theme.colorScheme.surfaceContainerHigh,
        child: Column(
          children: [
            if (connectionState == RealmConnectionState.checking)
              LinearProgressIndicator(backgroundColor: Colors.transparent),

            Padding(
              padding: EdgeInsets.all(context.spacing.space6),
              child: Column(
                crossAxisAlignment: .start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: .start,
                    children: [
                      _ConnectionMark(connectionState: connectionState),
                      if (connectionState == RealmConnectionState.offline &&
                          realm != null)
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: ConnectionIndicator(
                              isOnline: false,
                              lastSeen: realm?.state.updatedAt,
                            ),
                          ),
                        )
                      else
                        const Spacer(),
                      if ((connectionState == RealmConnectionState.offline ||
                              connectionState ==
                                  RealmConnectionState.unavailable) &&
                          onRetry != null) ...[
                        SizedBox(width: context.spacing.space4),
                        Button(
                          label: "Check again",
                          icon: const Icon(Icons.refresh),
                          onPressed: onRetry,
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: context.spacing.space4),
                  Text(content.title, style: theme.textTheme.headlineSmall),
                  SizedBox(height: context.spacing.space2),
                  Text(
                    content.description,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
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

class _ConnectionMark extends StatelessWidget {
  const _ConnectionMark({required this.connectionState});

  final RealmConnectionState connectionState;

  @override
  Widget build(BuildContext context) {
    final color = switch (connectionState) {
      RealmConnectionState.checking => context.colors.info,
      RealmConnectionState.offline => context.colors.offline,
      RealmConnectionState.unavailable => context.colors.danger,
      RealmConnectionState.notSelected ||
      RealmConnectionState.online => context.colors.online,
    };
    return Icon(Icons.cloud_off_rounded, size: 42, color: color);
  }
}
