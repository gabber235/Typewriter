import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The marks of what an invite link does, the same on its ticket as in the card
/// that makes it.
abstract final class InviteIcons {
  static const asksFirst = Icons.front_hand_rounded;
  static const letsIn = Icons.login_rounded;
  static const once = Icons.confirmation_number_rounded;
  static const everyTime = Icons.repeat_rounded;
}

/// An invite link as a small ticket, as large as the picture of a person.
///
/// It has the colors of the roles it gives, and the mark of what happens to
/// whoever opens it. One that works every time lies on top of more like it.
class InviteTicket extends StatelessWidget {
  const InviteTicket({
    required this.asksFirst,
    required this.once,
    required this.roles,
    this.size = 36,
    super.key,
  });

  InviteTicket.of(
    skir.JoinCode link,
    List<skir.OrganizationRole> roles, {
    double size = 36,
    Key? key,
  }) : this(
         asksFirst: link.asksFirst,
         once: link.singleUse,
         roles: roles,
         size: size,
         key: key,
       );

  final bool asksFirst;
  final bool once;

  /// The roles it gives, none when a person [asksFirst].
  final List<skir.OrganizationRole> roles;
  final double size;

  static const _change = Duration(milliseconds: 320);

  @override
  Widget build(BuildContext context) {
    final plain = Surface.secondaryForegroundOf(context);
    final colors = asksFirst || roles.isEmpty
        ? [plain]
        : _telling([for (final role in roles) role.displayColor]);
    final change = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _change;
    final ground = Surface.colorOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<Decoration>(
        // Another role or use goes over into the next.
        tween: DecorationTween(
          end: BoxDecoration(gradient: LinearGradient(colors: _spread(colors))),
        ),
        duration: change,
        builder: (context, look, child) => TweenAnimationBuilder<double>(
          tween: Tween(end: once ? 0 : 1),
          duration: change,
          curve: Curves.easeOutCubic,
          builder: (context, more, _) => Transform.translate(
            // Keeps the whole stack in the middle.
            offset: Offset(0, size * _TicketPainter._peek * more),
            child: CustomPaint(
              size: Size.square(size),
              painter: _TicketPainter(
                colors: (look as BoxDecoration).gradient!.colors,
                more: more,
                dark: context.isDarkMode,
              ),
              child: child,
            ),
          ),
        ),
        child: SizedBox.square(
          dimension: size,
          child: Align(
            // In the middle of the part before the stub.
            alignment: const Alignment(-0.46, 0),
            child: AnimatedSwitcher(
              duration: change,
              child: Icon(
                asksFirst ? InviteIcons.asksFirst : InviteIcons.letsIn,
                key: ValueKey(asksFirst),
                size: size * 0.38,
                color: colors.first.readableOn(
                  _TicketPainter.fillOf(
                    colors.first,
                    ground,
                    dark: context.isDarkMode,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Grey among other colors looks like a part that was left out.
  static List<Color> _telling(List<Color> colors) {
    final bright = colors
        .where((color) => HSVColor.fromColor(color).saturation > 0.2)
        .toList();
    return bright.isEmpty ? colors : bright;
  }

  /// Always as many colors, so that one set can go over into another.
  static List<Color> _spread(List<Color> colors) => [
    for (var stop = 0; stop < 4; stop++) colors[stop * colors.length ~/ 4],
  ];
}

final class _TicketPainter extends CustomPainter {
  const _TicketPainter({
    required this.colors,
    required this.more,
    required this.dark,
  });

  final List<Color> colors;

  /// How far the tickets below it are out, from 0 to 1.
  final double more;
  final bool dark;

  static const _stub = 0.7;

  /// How much of each ticket below shows, for its size.
  static const _peek = 0.13;

  static Color fillOf(Color color, Color ground, {required bool dark}) =>
      Color.alphaBlend(color.withValues(alpha: dark ? 0.34 : 0.24), ground);

  static Path _shape(Rect box) {
    final notch = box.height * 0.13;
    final tear = box.left + box.width * _stub;
    return Path.combine(
      PathOperation.difference,
      Path()..addRRect(
        RRect.fromRectAndRadius(box, Radius.circular(box.height * 0.2)),
      ),
      Path()
        ..addOval(Rect.fromCircle(center: Offset(tear, box.top), radius: notch))
        ..addOval(
          Rect.fromCircle(center: Offset(tear, box.bottom), radius: notch),
        ),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width,
      height: size.height * 0.68,
    );
    final shape = _shape(box);
    // See through, so that it fits on a selected row too.
    final strength = dark ? 0.34 : 0.24;
    final gradient = LinearGradient(
      colors: [for (final color in colors) color.withValues(alpha: strength)],
    ).createShader(box);
    // A gap keeps the tickets apart, whatever they lie on.
    final gap = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.05;
    final room = Paint()..blendMode = BlendMode.clear;
    canvas.saveLayer((Offset.zero & size).inflate(size.width * 0.2), Paint());
    if (more > 0) {
      for (final step in [2, 1]) {
        canvas
          ..save()
          ..translate(
            box.center.dx,
            box.top - _peek * size.height * step * more,
          )
          ..scale(1 - 0.13 * step)
          ..translate(-box.center.dx, -box.top)
          ..drawPath(shape, gap)
          ..drawPath(shape, room)
          ..drawPath(
            shape,
            Paint()
              ..color = colors.first.withValues(
                alpha: strength * (step == 1 ? 1.5 : 1),
              ),
          )
          ..restore();
      }
      canvas
        ..drawPath(shape, gap)
        ..drawPath(shape, room);
    }
    canvas.drawPath(shape, Paint()..shader = gradient);
    // Where the stub tears off.
    final tear = box.left + box.width * _stub;
    final dash = box.height * 0.1;
    final line = Paint()
      ..color = colors.last.withValues(alpha: dark ? 0.75 : 0.65)
      ..strokeWidth = max(1, size.width * 0.03)
      ..strokeCap = StrokeCap.round;
    for (var at = 0.27; at < 0.75; at += 0.2) {
      final top = box.top + box.height * at;
      canvas.drawLine(Offset(tear, top), Offset(tear, top + dash * 0.6), line);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TicketPainter old) =>
      !listEquals(old.colors, colors) || old.more != more || old.dark != dark;
}
