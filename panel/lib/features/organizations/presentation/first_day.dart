part of "route.dart";

/// The page before a person belongs anywhere: what an organization is, and the
/// two ways to get into one.
class _FirstDay extends StatelessWidget implements ArrivesInParts {
  const _FirstDay({required this.create, required this.join});

  final _Choice create;
  final _Choice join;

  @override
  Widget build(BuildContext context) {
    final texts = Theme.of(context).textTheme;
    final small = context.isMobile;
    final choices = [
      _OpensCard(
        choice: join,
        trigger: _EmptyPlace(
          icon: Icons.link_rounded,
          title: "Join with a link",
          text: "Somebody sent you an invite.",
          onPressed: join.popup.openFocused,
        ),
      ),
      _OpensCard(
        choice: create,
        trigger: _EmptyPlace(
          icon: Icons.add_rounded,
          title: "New organization",
          text: "Start your own and bring your team.",
          command: ItemCommands.create,
          onPressed: create.popup.openFocused,
        ),
      ),
    ];
    return LayoutBuilder(
      builder: (context, place) {
        final figure = TypewriterCharacter.within(
          Size(place.maxWidth * 0.7, place.maxHeight * (small ? 0.24 : 0.3)),
          most: 260,
        );
        return SingleChildScrollView(
          primary: true,
          padding: EdgeInsets.all(context.spacing.space5),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: max(0, place.maxHeight - context.spacing.space5 * 2),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: SizedBox.fromSize(
                        size: figure,
                        child: const TypewriterCharacter(),
                      ),
                    ),
                    SizedBox(height: context.spacing.space4),
                    Center(
                      child: Semantics(
                        header: true,
                        child: TypedText.told(
                          "Welcome. Where do you belong?",
                          style: small
                              ? texts.headlineSmall
                              : texts.headlineLarge,
                        ),
                      ),
                    ),
                    SizedBox(height: context.spacing.space3),
                    Arriving(
                      order: 1,
                      child: Text(
                        "An organization brings your servers and the people who "
                        "work on them together.",
                        textAlign: TextAlign.center,
                        style: texts.bodyLarge!.copyWith(
                          color: context.colors.contentSecondary,
                        ),
                      ),
                    ),
                    SizedBox(height: context.spacing.space8),
                    const _ReadingStart(),
                    if (small)
                      for (final (index, choice) in choices.indexed)
                        Padding(
                          padding: EdgeInsets.only(
                            bottom: context.spacing.space3,
                          ),
                          child: Arriving(order: index + 2, child: choice),
                        )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 156),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: context.spacing.space5,
                            children: [
                              for (final (index, choice) in choices.indexed)
                                Expanded(
                                  child: Arriving(
                                    order: index + 2,
                                    child: choice,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
