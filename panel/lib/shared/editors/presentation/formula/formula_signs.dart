import "package:typewriter_panel/typewriter_panel.dart";

/// The signs a formula needs that a phone hides behind other pages of its
/// keyboard, in a row right above it.
class FormulaSigns extends StatelessWidget {
  const FormulaSigns({required this.session, super.key});

  static const _signs = [
    "(", ")", '"', r"${}", ".", ",", "+", "-", "*", "/", //
    "=", "<", ">", "?:", "{", "}", "[", "]", "->", "_",
  ];

  final FormulaSession session;

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _signs.length,
        separatorBuilder: (context, _) =>
            SizedBox(width: context.spacing.space1),
        itemBuilder: (context, index) {
          final sign = _signs[index];
          return Pressable(
            label: sign,
            fill: context.colors.contentPrimary.withValues(alpha: 0.07),
            onPressed: () => session.type(sign),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 42, minHeight: 44),
              child: Center(
                widthFactor: 1,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.space2,
                  ),
                  child: Text(
                    sign,
                    style: Theme.of(context).textTheme.bodyLarge!.technical,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
