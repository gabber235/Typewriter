part of "secret_field.dart";

class _SecretFieldView extends StatelessWidget {
  const _SecretFieldView({required this.field, required this.controller});

  final SecretField field;
  final _SecretFieldController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(field.title, style: Theme.of(context).textTheme.titleMedium),
        SizedBox(height: context.spacing.space1),
        Text(
          field.description,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        SizedBox(height: context.spacing.space3),
        _SecretFieldContent(
          state: controller.state,
          prefix: field.prefix,
          generateButtonText: field.generateButtonText,
          regenerateButtonText: field.regenerateButtonText,
          copyButtonText: field.copyButtonText,
          copyOnGenerate: field.copyOnGenerate,
          onGenerate: controller.generate,
          onCopy: controller.copy,
        ),
      ],
    );
  }
}

class _SecretFieldContent extends StatelessWidget {
  const _SecretFieldContent({
    required this.state,
    required this.prefix,
    required this.generateButtonText,
    required this.regenerateButtonText,
    required this.copyButtonText,
    required this.copyOnGenerate,
    required this.onGenerate,
    required this.onCopy,
  });

  final SecretFieldState state;
  final String? prefix;
  final String generateButtonText;
  final String regenerateButtonText;
  final String copyButtonText;
  final bool copyOnGenerate;
  final Future<void> Function() onGenerate;
  final Future<void> Function() onCopy;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Well(
          reacts: false,
          child: Padding(
            padding: EdgeInsets.all(context.spacing.space4),
            child: _buildSecretDisplay(context),
          ),
        ),
        SizedBox(height: context.spacing.space3),
        _buildActions(context),
      ],
    );
  }

  Widget _buildSecretDisplay(BuildContext context) {
    final hasPrefix = prefix != null;

    return switch (state) {
      SecretFieldIdle() => _ConcealedDisplay(
        prefix: prefix,
        hasPrefix: hasPrefix,
      ),
      SecretFieldLoading() => _TypewriterLoadingDisplay(
        prefix: prefix,
        hasPrefix: hasPrefix,
      ),
      SecretFieldRevealed(:final value) => _RevealedDisplay(
        prefix: prefix,
        value: value,
      ),
      SecretFieldExpired(:final value) => _ExpiredDisplay(
        prefix: prefix,
        value: value,
      ),
      SecretFieldError() => _ConcealedDisplay(
        prefix: prefix,
        hasPrefix: hasPrefix,
      ),
    };
  }

  Widget _buildActions(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isIdle = state is SecretFieldIdle;
    final isError = state is SecretFieldError;
    final canCopy = state is SecretFieldRevealed;

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      runSpacing: context.spacing.space2,
      spacing: context.spacing.space2,
      children: [
        Wrap(
          runSpacing: context.spacing.space2,
          spacing: context.spacing.space2,
          children: [
            // One badge, so it goes over from the one state into the other.
            if (switch (state) {
                  SecretFieldRevealed(:final createdAt, :final expiresAt) => (
                    createdAt,
                    expiresAt,
                  ),
                  SecretFieldExpired() => (DateTime(1970), DateTime(1970)),
                  _ => null,
                }
                case (final start, final end)) ...[
              CountdownBadge(start: start, end: end),
              SizedBox(width: context.spacing.space2),
            ],
          ],
        ),
        Wrap(
          spacing: context.spacing.space2,
          runSpacing: context.spacing.space2,
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            if (canCopy)
              Button(
                label: copyButtonText,
                icon: const Icones(MaterialSymbols.content_copy_rounded),
                strength: ButtonStrength.plain,
                doneLabel: "Copied",
                onPressed: onCopy,
              ),
            Button(
              label: isIdle || isError
                  ? generateButtonText
                  : regenerateButtonText,
              icon: const Icones(MaterialSymbols.autorenew_rounded),
              strength: ButtonStrength.solid,
              color: isError ? colorScheme.error : null,
              busyLabel: "Generating",
              doneLabel: copyOnGenerate ? "Copied" : null,
              onPressed: onGenerate,
            ),
          ],
        ),
      ],
    );
  }
}
