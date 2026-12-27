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

class _Values extends StatelessWidget {
  const _Values(this.values);

  final List<({String owner, String? value})> values;

  /// More different values than this say little about each.
  static const _most = 6;

  @override
  Widget build(BuildContext context) {
    final owners = values.groupListsBy((held) => held.value);
    final texts = Theme.of(context).textTheme;
    final quiet = texts.bodySmall!.copyWith(
      color: context.colors.contentSecondary,
    );
    final hidden = owners.length - _most;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.space3,
        vertical: context.spacing.space2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space1,
        children: [
          for (final MapEntry(key: value, value: held) in owners.entries.take(
            _most,
          ))
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value ?? "Empty",
                    style: value == null
                        ? quiet
                        : texts.labelLarge!.copyWith(
                            color: context.colors.contentPrimary,
                          ),
                  ),
                  TextSpan(
                    text: switch (held) {
                      [final one] => "  ${one.owner}",
                      [final one, final two] => "  ${one.owner}, ${two.owner}",
                      [final one, ...] =>
                        "  ${one.owner} and ${held.length - 1} more",
                      [] => "",
                    },
                    style: quiet,
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          if (hidden > 0) Text("and $hidden other values", style: quiet),
        ],
      ),
    );
  }
}
