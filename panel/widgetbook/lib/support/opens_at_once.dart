import "package:typewriter_panel/typewriter_panel.dart";

/// Runs [open] as soon as the story shows, for a dialog or message that lives
/// above the page, and again from a button named [label] once it closed.
class OpensAtOnce extends StatefulWidget {
  const OpensAtOnce({required this.label, required this.open, super.key});

  final String label;
  final void Function(BuildContext context) open;

  @override
  State<OpensAtOnce> createState() => _OpensAtOnceState();
}

class _OpensAtOnceState extends State<OpensAtOnce> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.open(context);
    });
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Button(
      label: widget.label,
      strength: ButtonStrength.solid,
      onPressed: () => widget.open(context),
    ),
  );
}
