part of "settings.dart";

/// What there is to know about the organization, one line each.
class _Facts extends ConsumerWidget {
  const _Facts(this.organization);

  final skir.Organization organization;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(organizationSizeProvider);
    final founded = organization.createdAt.toLocal();
    return Column(
      children: [
        _Fact(
          "Founded",
          "${founded.day} ${calendarMonthNames[founded.month - 1]} "
              "${founded.year}",
        ),
        _Fact("People", size.people?.toString()),
        _Fact("Services", size.services?.toString()),
        _Fact("Realms", size.realms?.toString()),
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

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.action});

  final String label;

  /// Null while nobody knows it yet.
  final String? value;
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
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              layoutBuilder: (current, before) => Stack(
                alignment: Alignment.centerLeft,
                children: [...before, ?current],
              ),
              child: switch (value) {
                null => Shimmer(
                  label: label,
                  child: Text("12", style: style),
                ),
                final value => Text(
                  value,
                  key: ValueKey(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              },
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}
