import "package:typewriter_panel/typewriter_panel.dart";

/// Separates two alternatives, of which the user picks one.
class LabeledDivider extends StatelessWidget {
  const LabeledDivider({super.key});

  @override
  Widget build(BuildContext context) {
    const line = Expanded(child: Divider());
    return Row(
      spacing: context.spacing.space3,
      children: [
        line,
        Text(
          "or",
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.colors.contentSecondary),
        ),
        line,
      ],
    );
  }
}
