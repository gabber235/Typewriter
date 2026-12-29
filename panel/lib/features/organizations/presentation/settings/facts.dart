part of "settings.dart";

/// What there is to know about the organization: its numbers, and below them
/// what somebody may have to pass on.
class _Facts extends ConsumerWidget {
  const _Facts(this.organization);

  final skir.Organization organization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(organizationSizeProvider);
    final founded = organization.createdAt.toLocal();
    final days = clock.now().difference(founded).inDays;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Numbers([
          (days, "Days together", "Since you founded it"),
          (size.people, "People", "Everyone in it, you as well"),
          (size.newPeople, "New people", "Joined in the last 30 days"),
          (size.services, "Services", "Everything that is connected to it"),
          (size.servicesOnline, "Online now", "Services that answer right now"),
          (size.hosts, "Hosts", "Machines that run your realms"),
          (size.realms, "Realms", "Worlds of stories to work in"),
          (size.inviteLinks, "Invite links", "Links that still work"),
          (size.inviteLinkUses, "Came by link", "By a link that still works"),
        ]),
        SizedBox(height: context.spacing.space4),
        _Fact(
          "Founded",
          "${founded.day} ${calendarMonthNames[founded.month - 1]} "
              "${founded.year}",
        ),
        _Fact(
          "ID for support",
          organization.organizationId.id,
          action: Button.icon(
            label: "Copy the ID",
            icon: const Icon(Icons.copy_rounded),
            size: ButtonSize.small,
            onPressed: () async {
              final teller = Notices.of(context);
              await Clipboard.setData(
                ClipboardData(text: organization.organizationId.id),
              );
              teller.done("Copied the ID");
            },
          ),
        ),
      ],
    );
  }
}

/// Numbers with what they count, in as many columns as there is room for. One
/// that nobody knows yet is null.
class _Numbers extends StatelessWidget {
  const _Numbers(this.numbers);

  final List<(int? amount, String label, String about)> numbers;

  static const _narrowest = 132.0;

  @override
  Widget build(BuildContext context) {
    final gap = context.spacing.space2;
    return LayoutBuilder(
      builder: (context, place) {
        // Three or two, so nine of them never leave one behind far.
        final columns = place.maxWidth >= 3 * _narrowest + 2 * gap ? 3 : 2;
        final width = (place.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (amount, label, about) in numbers)
              SizedBox(
                width: width.floorToDouble(),
                child: Tooltip(
                  message: about,
                  child: _Number(amount, label: label),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Number extends StatelessWidget {
  const _Number(this.amount, {required this.label});

  final int? amount;
  final String label;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final spacing = context.spacing;
    return MergeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.colors.canvas,
          borderRadius: context.shapes.mediumBorderRadius,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: spacing.space4,
            vertical: spacing.space3,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Known(amount?.toString(), label: label, style: texts.titleLarge),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: texts.bodySmall?.copyWith(
                  color: context.colors.contentSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line with something to read or copy.
class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.action});

  final String label;
  final String value;
  final Widget? action;

  static const _labelWidth = 128.0;
  static const _height = 36.0;

  @override
  Widget build(BuildContext context) {
    final style = context.theme.textTheme.bodyMedium;
    return SizedBox(
      height: _height,
      child: Row(
        children: [
          SizedBox(
            width: _labelWidth,
            child: Text(
              label,
              style: style?.copyWith(color: context.colors.contentSecondary),
            ),
          ),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// A [value], or a shimmer in its place while nobody knows it.
class _Known extends StatelessWidget {
  const _Known(this.value, {required this.label, required this.style});

  final String? value;
  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 180),
    layoutBuilder: (current, before) =>
        Stack(alignment: Alignment.centerLeft, children: [...before, ?current]),
    child: switch (value) {
      null => Shimmer(
        label: label,
        child: Text("12", style: style),
      ),
      final value => Text(value, key: ValueKey(value), style: style),
    },
  );
}
