import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A value the game servers report, with what each of them says about it and
/// why it cannot be chosen, if so.
final class ReportedValueRow extends StatelessWidget {
  const ReportedValueRow({
    required this.reported,
    required this.row,
    super.key,
  });

  final skir.ReportedRow reported;
  final SearchResultRowContext row;

  @override
  Widget build(BuildContext context) {
    final statements = reported.statements;
    final refusal = reported.refusal;
    return SearchResultRow(
      row: row,
      density: SearchResultDensity.compact,
      title: row.result.title,
      body: statements.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final statement in statements) Text(statement.toString()),
              ],
            ),
      footer: refusal == null
          ? null
          : Text(
              refusal,
              style: context.theme.textTheme.bodySmall?.copyWith(
                color: context.colors.danger,
              ),
            ),
    );
  }
}
