import "package:typewriter_panel/typewriter_panel.dart";

/// Shows a card at a field while a person points at it or is in it, see
/// [FieldLook.card].
class FieldCard extends HookWidget {
  const FieldCard({
    required this.card,
    required this.reached,
    required this.child,
    super.key,
  });

  final Widget card;

  /// Whether the keyboard is at the field.
  final bool reached;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final lingers = useState(false);
    useEffect(() {
      if (!hovered.value) {
        lingers.value = false;
        return null;
      }
      final linger = Timer(PointingPortal.delay, () => lingers.value = true);
      return linger.cancel;
    }, [hovered.value]);
    return MouseRegion(
      onEnter: (_) => hovered.value = true,
      onExit: (_) => hovered.value = false,
      child: PointingPortal(
        shown: reached || lingers.value,
        card: card,
        child: child,
      ),
    );
  }
}
