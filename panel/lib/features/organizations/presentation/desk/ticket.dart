part of "desk.dart";

/// The invite links that still work, and who came in by them on its stub.
class _Ticket extends StatelessWidget {
  const _Ticket({required this.links, required this.cameIn});

  final int links;
  final int cameIn;

  static const _size = Size(184, 84);
  static const _stub = 66.0;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final words = texts.labelMedium?.strong.copyWith(
      height: 1.25,
      color: _DeskColors.ink,
    );
    Widget part(int amount, String what, TextStyle? style) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _amount(amount),
              style: style?.copyWith(height: 1.15, color: _DeskColors.ink),
            ),
          ),
          Text(what, maxLines: 1, softWrap: false, style: words),
        ],
      ),
    );
    return _Explained(
      says: links == 0
          ? "No invite links"
          : "${_countOf(links, "invite link")}, "
                "${cameIn == 0 ? "nobody" : _amount(cameIn)} came in",
      about: links == 0
          ? "Make an invite link on the People page to let others in"
          : "Invite links that still work, and how often somebody came in by "
                "one",
      child: _Crooked(
        0.045,
        child: Bone(
          radius: context.shapes.medium,
          child: Opacity(
            opacity: links == 0 ? 0.5 : 1,
            child: _Drawn(
              child: SizedBox.fromSize(
                size: _size,
                child: DecoratedBox(
                  decoration: const BoxDecoration(boxShadow: _DeskColors.lift),
                  child: ClipPath(
                    clipper: const _Notched(_stub),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: ColoredBox(
                            color: _DeskColors.paper,
                            child: Center(
                              child: part(
                                links,
                                links == 1 ? "invite link" : "invite links",
                                texts.displaySmall,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: _stub,
                          child: ColoredBox(
                            color: _DeskColors.amber,
                            child: Center(
                              child: part(
                                cameIn,
                                "came in",
                                texts.headlineMedium,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A ticket with two bites where its [stub] tears off.
class _Notched extends CustomClipper<Path> {
  const _Notched(this.stub);

  final double stub;

  static const _bite = 8.0;

  @override
  Path getClip(Size size) {
    final at = size.width - stub;
    return Path.combine(
      PathOperation.difference,
      Path()..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)),
      ),
      Path()
        ..addOval(Rect.fromCircle(center: Offset(at, 0), radius: _bite))
        ..addOval(
          Rect.fromCircle(center: Offset(at, size.height), radius: _bite),
        ),
    );
  }

  @override
  bool shouldReclip(_Notched old) => stub != old.stub;
}
