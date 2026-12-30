import "package:typewriter_panel/typewriter_panel.dart";

part "calendar.dart";
part "crowd.dart";
part "desk_colors.dart";
part "lamp_board.dart";
part "realm_rack.dart";
part "ticket.dart";

/// Something that runs, and whether it answers right now.
@immutable
class DeskLamp {
  const DeskLamp(this.name, {required this.on});

  final String name;
  final bool on;
}

/// An organization in numbers, drawn as the things that lie on its desk.
///
/// Every drawing holds from the first day up to many thousands: what no longer
/// fits one by one gets smaller, and then stands for its share. What is not
/// known yet shimmers in its place.
class OrganizationDesk extends StatelessWidget {
  const OrganizationDesk({
    required this.founded,
    required this.size,
    required this.people,
    required this.services,
    required this.hosts,
    super.key,
  });

  final DateTime founded;
  final OrganizationSize size;

  /// Who came first stands first.
  final List<PersonLook> people;
  final List<DeskLamp> services;
  final List<DeskLamp> hosts;

  /// From here on two things lie beside each other.
  static const twoBeside = 404.0;
  static const _lowest = 460.0;

  /// Stand in while nobody knows who there is.
  static final _somebody = List.filled(
    5,
    const PersonLook(name: "Somebody", picture: ""),
  );

  @override
  Widget build(BuildContext context) {
    final spacing = context.spacing;
    final calendar = _Known(
      "days together",
      known: true,
      child: _Founding(founded),
    );
    final crowd = _Known(
      "people",
      known: size.people != null && size.newPeople != null,
      child: _Crowd(
        size.people == null ? _somebody : people,
        amount: size.people ?? _somebody.length,
        fresh: size.newPeople ?? 0,
      ),
    );
    final board = _Known(
      "services",
      known: size.services != null && size.servicesOnline != null,
      child: _LampBoard(
        services,
        amount: size.services ?? 6,
        online: size.servicesOnline ?? 0,
      ),
    );
    final rack = _Known(
      "realms",
      known: size.realms != null && size.hosts != null,
      child: _RealmRack(
        hosts,
        amount: size.hosts ?? 3,
        realms: size.realms ?? 3,
      ),
    );
    final ticket = _Known(
      "invite links",
      known: size.inviteLinks != null && size.inviteLinkUses != null,
      child: _Ticket(
        links: size.inviteLinks ?? 1,
        cameIn: size.inviteLinkUses ?? 1,
      ),
    );
    return ClipRRect(
      borderRadius: context.shapes.largeBorderRadius,
      child: CustomPaint(
        painter: _DeskTop(
          context.colors.canvas,
          context.colors.contentPrimary.withValues(alpha: 0.1),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            spacing.space5,
            spacing.space6,
            spacing.space5,
            spacing.space5,
          ),
          child: LayoutBuilder(
            builder: (context, place) =>
                place.maxWidth + 2 * spacing.space5 < twoBeside
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: spacing.space5,
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: calendar,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: crowd,
                      ),
                      board,
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: rack,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: ticket,
                      ),
                    ],
                  )
                : ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: _lowest - spacing.space6 - spacing.space5,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      spacing: spacing.space5,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            calendar,
                            Flexible(child: crowd),
                          ],
                        ),
                        board,
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          spacing: spacing.space3,
                          children: [
                            Flexible(child: rack),
                            ticket,
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The desk itself, with the dots that also lie under every page.
class _DeskTop extends CustomPainter {
  const _DeskTop(this.ground, this.dot);

  final Color ground;
  final Color dot;

  static const _apart = 24.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = ground);
    final paint = Paint()..color = dot;
    for (var x = 14.0; x < size.width; x += _apart) {
      for (var y = 14.0; y < size.height; y += _apart) {
        canvas.drawCircle(Offset(x, y), 1.2, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DeskTop old) => ground != old.ground || dot != old.dot;
}

/// One thing on the desk, or its shape while nobody knows what it says.
class _Known extends StatelessWidget {
  const _Known(this.what, {required this.known, required this.child});

  final String what;
  final bool known;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 180),
    child: known || Shimmer.shapesOnly(context)
        ? KeyedSubtree(key: const ValueKey(true), child: child)
        : Shimmer(key: const ValueKey(false), label: what, child: child),
  );
}

/// Tells what a drawing stands for while somebody points at it, and [says] what
/// it shows to a screen reader.
class _Explained extends StatelessWidget {
  const _Explained({
    required this.says,
    required this.about,
    required this.child,
  });

  final String says;
  final String about;
  final Widget child;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: about,
    child: Semantics(
      label: says,
      child: ExcludeSemantics(child: child),
    ),
  );
}

/// Nothing on a desk lies quite straight.
class _Crooked extends StatelessWidget {
  const _Crooked(this.angle, {required this.child});

  final double angle;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Transform.rotate(angle: angle, child: child);
}

/// Words that are part of a drawing. They keep their size with it, and what
/// explains the drawing grows with the text of the computer.
class _Drawn extends StatelessWidget {
  const _Drawn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.withNoTextScaling(child: child);
}

/// An amount in words beside its drawing.
class _Words extends StatelessWidget {
  const _Words(this.amount, this.what, this.more, {this.end = false});

  final String amount;
  final String what;
  final String more;

  /// Whether it stands at the end of its place.
  final bool end;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: amount, style: texts.headlineMedium),
                TextSpan(
                  text: " $what",
                  style: texts.labelLarge?.strong.copyWith(fontSize: 15),
                ),
              ],
            ),
          ),
        ),
        Text(
          more,
          textAlign: end ? TextAlign.end : TextAlign.start,
          style: texts.labelMedium?.copyWith(
            color: context.colors.contentSecondary,
          ),
        ),
      ],
    );
  }
}

/// Such as "12,480".
String _amount(int amount) => amount.toString().replaceAllMapped(
  RegExp(r"(?<=\d)(?=(\d{3})+$)"),
  (_) => ",",
);

String _countOf(int amount, String thing) =>
    "${_amount(amount)} ${amount == 1 ? thing : "${thing}s"}";

/// Such as "Lobby, Survival and 3 more".
String _someOf(List<String> names) => switch (names) {
  [] => "",
  [final only] => only,
  [final one, final two] => "$one and $two",
  [final one, final two, final three] => "$one, $two and $three",
  [final one, final two, ...final rest] =>
    "$one, $two and ${_amount(rest.length)} more",
};
