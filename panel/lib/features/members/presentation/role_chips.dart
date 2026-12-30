import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Every role as a chip to give or take away. The keyboard passes over them as
/// one, and goes in with Enter.
class RoleChips extends StatelessWidget {
  const RoleChips({
    required this.roles,
    required this.held,
    required this.locked,
    required this.onChanged,
    super.key,
  });

  /// Why the only role someone has cannot be taken away.
  static const lastOne = "Everyone needs at least one role";

  final List<skir.OrganizationRole> roles;
  final RoleHeld Function(skir.OrganizationRole role) held;

  /// Why a role cannot be changed, or null when it can.
  final String? Function(skir.OrganizationRole role) locked;
  final void Function(skir.OrganizationRole role, {required bool holds})
  onChanged;

  @override
  Widget build(BuildContext context) => FocusArea(
    child: Wrap(
      spacing: context.spacing.space2,
      runSpacing: context.spacing.space2,
      children: [
        for (final role in roles) _chip(role, held(role), locked(role)),
      ],
    ),
  );

  Widget _chip(skir.OrganizationRole role, RoleHeld held, String? locked) =>
      Semantics(
        key: ValueKey(role.roleId),
        hint: held == RoleHeld.some ? "Only some of them have it" : null,
        child: ToggleChip(
          label: role.name,
          color: role.displayColor,
          selected: held == RoleHeld.all,
          tooltip:
              locked ??
              (held == RoleHeld.some ? "Only some of them have it" : null),
          staysOn: locked != null && held == RoleHeld.all,
          // A place of one size, so the next chips stay where they are.
          icon: SizedBox.square(
            dimension: 14,
            child: switch (held) {
              RoleHeld.all => const Icon(Icons.check_rounded),
              RoleHeld.some => Icon(
                Icons.remove_rounded,
                color: role.displayColor,
              ),
              RoleHeld.none => Center(child: ColorDot(role.displayColor)),
            },
          ),
          onChanged: locked == null
              // Giving it to the rest is what a person expects of a part.
              ? (_) => onChanged(role, holds: held != RoleHeld.all)
              : null,
        ),
      );
}

/// The roles someone has, only to read.
class RoleNames extends StatelessWidget {
  const RoleNames(this.roles, {super.key});

  final Iterable<skir.OrganizationRole> roles;

  @override
  Widget build(BuildContext context) {
    final names = [for (final role in roles) RoleName(role)];
    final spacing = context.spacing.space1;
    if (!PeopleRowFace.isBeside(context)) {
      return Wrap(spacing: spacing, runSpacing: spacing, children: names);
    }
    return FoldRow(
      spacing: spacing,
      folded: (count) => _MoreRoles(
        roles.skip(names.length - count).toList(),
        label: count == names.length ? "$count roles" : "+$count",
      ),
      children: names,
    );
  }
}

/// Stands for roles without room, and names them when a person points at it.
class _MoreRoles extends StatelessWidget {
  const _MoreRoles(this.roles, {required this.label});

  final List<skir.OrganizationRole> roles;
  final String label;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: roles.map((role) => role.name).join(", "),
    child: FactTag(
      mark: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          for (final role in roles.take(3)) ColorDot(role.displayColor),
        ],
      ),
      label: label,
    ),
  );
}

class RoleName extends StatelessWidget {
  const RoleName(this.role, {this.icon, super.key});

  final skir.OrganizationRole role;

  /// Stands there instead of the dot in its color.
  final IconData? icon;

  @override
  Widget build(BuildContext context) => FactTag(
    mark: icon == null ? ColorDot(role.displayColor) : Icon(icon),
    label: role.name,
  );
}

/// One short fact in a line of the page, with a [mark] to know it by.
class FactTag extends StatelessWidget {
  const FactTag({required this.mark, required this.label, super.key});

  final Widget mark;
  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Surface.foregroundOf(context).withValues(alpha: 0.06),
      borderRadius: context.shapes.smallBorderRadius,
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.space2,
        vertical: context.spacing.space1,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          IconTheme.merge(
            data: IconThemeData(
              size: 13,
              color: Surface.secondaryForegroundOf(context),
            ),
            child: mark,
          ),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.theme.textTheme.chipLabel?.copyWith(
                color: Surface.foregroundOf(context),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
