import "package:typewriter_panel/typewriter_panel.dart";

/// Tells at [child] what each of the selected things holds, while a person
/// points at the field or is in it.
///
/// Changing the field replaces all of these, so they show before that happens.
class DifferingValues extends HookWidget {
  const DifferingValues({
    required this.values,
    required this.reached,
    required this.child,
    super.key,
  });

  /// What every owner holds, or null where it is empty.
  final List<({String owner, String? value})> values;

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
        shown: values.isNotEmpty && (reached || lingers.value),
        card: _Values(values),
        child: child,
      ),
    );
  }
}

/// The different values, each as it would stand in the field, and who has it.
class _Values extends StatelessWidget {
  const _Values(this.values);

  final List<({String owner, String? value})> values;

  /// More different values than this say little about each.
  static const _most = 6;

  /// A longer value says enough with its start.
  static const _widest = 150.0;

  static String _names(List<({String owner, String? value})> held) =>
      switch (held) {
        [final one, final two, _, ...] =>
          "${one.owner}, ${two.owner} and ${held.length - 2} more",
        _ => held.map((one) => one.owner).join(", "),
      };

  @override
  Widget build(BuildContext context) {
    // What most of them hold comes first, and empty last.
    final owners = values
        .groupListsBy((held) => held.value)
        .entries
        .sortedByCompare(
          (held) => (held.key == null ? 0 : 1, held.value.length),
          (a, b) => a.$1 != b.$1 ? b.$1 - a.$1 : b.$2 - a.$2,
        );
    final colors = context.colors;
    final texts = Theme.of(context).textTheme;
    final quiet = texts.bodySmall!.copyWith(color: colors.contentSecondary);
    final well = WellColors.fillOn(
      colors.surfaceEmphasized,
      dark: context.isDarkMode,
    );
    final hidden = owners.length - _most;
    return Padding(
      padding: EdgeInsets.all(context.spacing.space2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              for (final (row, MapEntry(key: value, value: held))
                  in owners.take(_most).indexed)
                TableRow(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(
                        top: row == 0 ? 0 : context.spacing.space1,
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: value == null ? null : well,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: _widest),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            child: Text(
                              value ?? "Empty",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: value == null
                                  ? quiet
                                  : texts.labelMedium!.copyWith(
                                      color: colors.contentPrimary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                        top: row == 0 ? 0 : context.spacing.space1,
                        left: 10,
                        right: 6,
                      ),
                      child: Text(
                        _names(held),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: quiet,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (hidden > 0)
            Padding(
              padding: const EdgeInsets.only(left: 9, top: 6, bottom: 2),
              child: Text(
                hidden == 1 ? "and 1 other value" : "and $hidden other values",
                style: quiet,
              ),
            ),
        ],
      ),
    );
  }
}
