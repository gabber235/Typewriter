part of "desk.dart";

/// The people of the organization, in two rows behind each other. Who came
/// lately sparkles.
class _Crowd extends StatelessWidget {
  const _Crowd(this.people, {required this.amount, required this.fresh});

  final List<PersonLook> people;
  final int amount;
  final int fresh;

  static const _step = 34.0;
  static const _most = 9;
  static const _mostFresh = 3;

  @override
  Widget build(BuildContext context) {
    // Room for how many more there are.
    final shown = amount > _most ? _most - 1 : min(amount, people.length);
    final sparkling = amount < 2 ? 0 : min(fresh, min(_mostFresh, shown));
    final more = amount - shown;
    final faces = [
      for (final person in people.take(shown - sparkling)) _Face(person),
      for (final person in people.skip(max(0, people.length - sparkling)))
        _Face(person, fresh: true),
      if (amount > _most) _More(more),
    ];
    final behind = faces.length ~/ 2;
    return _Explained(
      says: switch (amount) {
        0 => "No members yet.",
        1 => "You’re the only member.",
        _ =>
          "${_amount(amount)} members. ${fresh == 0 ? "Nobody" : _amount(fresh)} joined recently.",
      },
      about: switch ((amount, fresh)) {
        (0, _) || (1, _) => "Invite someone to join you from the People page.",
        (_, 0) => "We count new members for 30 days after they join.",
        _ => "A sparkle means someone joined in the last 30 days.",
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(height: context.spacing.space2),
          LayoutBuilder(
            builder: (context, place) {
              // They stand closer together where there is less room.
              final step = min(
                _step,
                (place.maxWidth - _Face.size) / (_most ~/ 2),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (behind > 0)
                    Padding(
                      padding: EdgeInsetsDirectional.only(end: step / 2),
                      child: _FaceRow(faces.sublist(0, behind), step: step),
                    ),
                  if (faces.isNotEmpty)
                    Transform.translate(
                      offset: Offset(0, behind > 0 ? -7 : 0),
                      child: _FaceRow(faces.sublist(behind), step: step),
                    ),
                ],
              );
            },
          ),
          if (amount == 1)
            const _Words("1", "person", "that is you", end: true)
          else
            _Words(
              _amount(amount),
              "people",
              fresh == 0
                  ? "nobody new lately"
                  : "${_amount(fresh)} joined lately",
              end: true,
            ),
        ],
      ),
    );
  }
}

class _FaceRow extends StatelessWidget {
  const _FaceRow(this.faces, {required this.step});

  final List<Widget> faces;
  final double step;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _Face.size,
    width: _Face.size + (faces.length - 1) * step,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        for (final (index, face) in faces.indexed)
          PositionedDirectional(start: index * step, child: face),
      ],
    ),
  );
}

class _Face extends StatelessWidget {
  const _Face(this.person, {this.fresh = false});

  final PersonLook person;
  final bool fresh;

  static const size = 44.0;

  /// What keeps those behind each other apart.
  static BoxDecoration cutOut(BuildContext context) => BoxDecoration(
    shape: BoxShape.circle,
    color: context.colors.surfaceRaised,
    boxShadow: [BoxShadow(color: context.colors.canvas, spreadRadius: 3)],
  );

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      DecoratedBox(
        decoration: cutOut(context),
        child: PersonPicture(person, size: size),
      ),
      if (fresh)
        const PositionedDirectional(
          end: 9,
          top: -9,
          child: Icon(
            Icons.auto_awesome_rounded,
            size: 18,
            color: _DeskColors.amber,
          ),
        ),
    ],
  );
}

class _More extends StatelessWidget {
  const _More(this.amount);

  final int amount;

  @override
  Widget build(BuildContext context) => Container(
    width: _Face.size,
    height: _Face.size,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(5),
    decoration: _Face.cutOut(context),
    child: _Drawn(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          "+${amount > 9999 ? "${amount ~/ 1000}k" : _amount(amount)}",
          style: context.theme.textTheme.titleSmall,
        ),
      ),
    ),
  );
}
