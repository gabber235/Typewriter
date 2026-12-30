part of "route.dart";

/// Tells somebody without access why they cannot make an organization, and
/// what they can do.
class _CreatingNotOpen extends StatelessWidget {
  const _CreatingNotOpen();

  @override
  Widget build(BuildContext context) => const _WayIn(
    icon: Icons.lock_outline_rounded,
    title: "Creating is not open for you yet",
    text:
        "During the closed beta we let people in little by little. You can "
        "already join a team with its invite link.",
  );
}

/// The moment a person may make organizations, which they waited for.
class _Unlocked extends StatelessWidget implements ArrivesInParts {
  const _Unlocked({required this.onCreate, required this.onLater});

  final VoidCallback onCreate;
  final VoidCallback onLater;

  @override
  Widget build(BuildContext context) => ManagedActionSet(
    shortcuts: [
      ActionShortcut(
        command: ItemCommands.mainAction,
        label: "Start your own",
        priority: 2,
        onInvoke: (_) => onCreate(),
      ),
      ActionShortcut(
        command: NavigationCommands.dismiss,
        label: "Later",
        priority: 2,
        onInvoke: (_) => onLater(),
      ),
    ],
    child: Stack(
      fit: StackFit.expand,
      children: [
        const _Confetti(),
        StandIn(
          act: TypewriterAct.celebrating,
          title: "It is your turn",
          text:
              "You can now start an organization of your own. Bring your "
              "server, invite your team and write your first story.",
          actions: [
            Button(
              label: "Start your own",
              icon: const Icon(Icons.add_rounded),
              strength: ButtonStrength.solid,
              size: ButtonSize.large,
              command: ItemCommands.mainAction,
              autofocus: true,
              onPressed: onCreate,
            ),
            Button(
              label: "Later",
              strength: ButtonStrength.plain,
              size: ButtonSize.large,
              onPressed: onLater,
            ),
          ],
        ),
      ],
    ),
  );
}

/// Paper that flies up from both sides once and comes down over the page.
class _Confetti extends HookWidget {
  const _Confetti();

  static const _takes = Duration(milliseconds: 3600);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final flight = useAnimationController(duration: _takes);
    useEffect(() {
      if (!still) unawaited(flight.forward());
      return null;
    }, const []);
    final colors = context.colors;
    return IgnorePointer(
      child: CustomPaint(
        painter: _ConfettiPainter(
          flight: flight,
          colors: [
            colors.contentBrand,
            colors.contentWarning,
            colors.contentDanger,
            colors.contentPrimary,
          ],
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.flight, required this.colors})
    : super(repaint: flight);

  final Animation<double> flight;
  final List<Color> colors;

  static const _pieces = 110;

  @override
  void paint(Canvas canvas, Size size) {
    if (flight.value == 0 || flight.value == 1) return;
    // The same throw every time.
    final chance = Random(4);
    for (var piece = 0; piece < _pieces; piece++) {
      final left = piece.isEven;
      final start = chance.nextDouble() * 0.12;
      final along = 0.08 + chance.nextDouble() * 0.5;
      final up = 0.75 + chance.nextDouble() * 0.6;
      final turns = 2 + chance.nextDouble() * 5;
      final large = 6 + chance.nextDouble() * 6;
      final time = (flight.value - start) / (1 - start);
      if (time <= 0) continue;
      // The air stops it on its way along, and then it only falls.
      final way = 1 - pow(1 - time, 3).toDouble();
      final x = (left ? 0 : 1) + (left ? 1 : -1) * along * way;
      final y = 1.02 - up * (3.4 * time - 3.1 * time * time);
      final fade = clampDouble((1 - time) * 4, 0, 1);
      canvas
        ..save()
        ..translate(
          x * size.width + sin(time * turns * 2) * 10,
          y * size.height,
        )
        ..rotate(turns * time * 2)
        ..scale(1, cos(time * turns * 3))
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: large,
              height: large * 0.6,
            ),
            const Radius.circular(1.5),
          ),
          Paint()
            ..color = colors[piece % colors.length].withValues(alpha: fade),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) =>
      old.flight != flight || !listEquals(old.colors, colors);
}
