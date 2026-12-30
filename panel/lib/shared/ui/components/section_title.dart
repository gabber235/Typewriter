import "package:typewriter_panel/typewriter_panel.dart";

/// Displays the compact heading used within a [Section] or grouped panel, or
/// above an input.
///
/// A title longer than [maxLines] is cut off. Pass null to show all of a title
/// whose length is not known beforehand.
class SectionTitle extends StatelessWidget {
  const SectionTitle({required this.title, this.maxLines = 1, super.key})
    : super();

  final String title;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleSmall,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
  }
}
