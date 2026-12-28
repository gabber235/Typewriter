import "package:typewriter_panel/typewriter_panel.dart";

/// The face of someone in an organization, or the first letter of their name
/// until it is there.
class PersonPicture extends StatelessWidget {
  const PersonPicture(this.person, {this.size = 36, super.key});

  final PersonLook person;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Made up people have no picture to look for.
    final shapesOnly = Shimmer.shapesOnly(context);
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: size / 2,
        backgroundColor: WellColors.of(context).fill,
        foregroundImage: shapesOnly ? null : NetworkImage(person.picture),
        // The letter stays.
        onForegroundImageError: shapesOnly ? null : (_, _) {},
        child: Text(
          person.name.characters.first.toUpperCase(),
          style: context.theme.textTheme.labelLarge?.copyWith(
            fontSize: size * 0.4,
            color: context.colors.contentSecondary,
          ),
        ),
      ),
    );
  }
}

/// Several people as one: their pictures over each other, with how many more
/// there are.
class PeoplePictures extends StatelessWidget {
  const PeoplePictures(this.people, {this.size = 40, super.key});

  final List<PersonLook> people;
  final double size;

  static const _most = 5;

  @override
  Widget build(BuildContext context) {
    final shown = people.length > _most ? _most - 1 : people.length;
    final step = size * 0.72;
    final ground = Surface.colorOf(context);
    Widget cut(Widget child) => DecoratedBox(
      decoration: BoxDecoration(color: ground, shape: BoxShape.circle),
      child: Padding(padding: const EdgeInsets.all(2), child: child),
    );
    final more = people.length - shown;
    final count = shown + (more > 0 ? 1 : 0);
    return ExcludeSemantics(
      child: SizedBox(
        height: size,
        width: size + step * (count - 1),
        child: Stack(
          children: [
            for (final (index, person) in people.take(shown).indexed)
              Positioned(
                left: step * index,
                child: cut(PersonPicture(person, size: size - 4)),
              ),
            if (more > 0)
              Positioned(
                left: step * shown,
                child: cut(
                  CircleAvatar(
                    radius: (size - 4) / 2,
                    backgroundColor: WellColors.of(context).fill,
                    child: Text(
                      "+$more",
                      style: context.theme.textTheme.labelMedium?.copyWith(
                        color: context.colors.contentSecondary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
