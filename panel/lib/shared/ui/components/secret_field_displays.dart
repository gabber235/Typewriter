part of "secret_field.dart";

/// The secret behind its ink. Before there is one, letters of about the same
/// length hold its place.
class _SecretDisplay extends StatelessWidget {
  const _SecretDisplay({required this.state, required this.prefix});

  final SecretFieldState state;
  final String? prefix;

  static const _standIn = "0000000000000000000000000000";

  @override
  Widget build(BuildContext context) => SelectionArea(
    child: InkedText(
      switch (state) {
        SecretFieldRevealed(:final value) ||
        SecretFieldExpired(:final value) => value,
        _ => _standIn,
      },
      prefix: prefix ?? "",
      shown: state is SecretFieldRevealed,
      busy: state is SecretFieldLoading,
      style: Theme.of(context).textTheme.labelLarge!.technical
          .copyWith(letterSpacing: 1),
    ),
  );
}
