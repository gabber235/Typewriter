part of "../story.dart";

/// One piece of the editor, large enough to read: the same entries, options,
/// formula and timeline a person builds with. It changes at the same moment as
/// the world.
class _EditorCard extends StatelessWidget {
  const _EditorCard({required this.clock});

  final StoryClock clock;

  /// How large it is before it is made to fit.
  static const size = Size(312, 138);

  /// How far an arrow to what follows sticks out of it.
  static const sticksOut = 22.0;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: ValueListenableBuilder(
      valueListenable: clock.moment,
      builder: (context, moment, _) => AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 460),
        reverseDuration: const Duration(milliseconds: 130),
        // The one that was here is gone before the next can be read.
        switchInCurve: const Interval(0.26, 1, curve: Curves.easeOutBack),
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation.drive(_Appears._seen),
          child: ScaleTransition(
            // Out of the typewriter, which stands to the left of it.
            alignment: const Alignment(-1.1, 0.7),
            scale: animation.drive(Tween(begin: 0.82, end: 1)),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey((moment.tale, moment.card)),
          child: switch (moment.card) {
            final card? => moment.tale.cards[card].value(clock),
            null => const SizedBox.expand(),
          },
        ),
      ),
    ),
  );
}

/// An entry as the page canvas shows it: its color, its icon and its name, and
/// below that what is set on it.
class _Entry extends StatelessWidget {
  const _Entry({
    required this.color,
    required this.icon,
    required this.title,
    required this.children,
  });

  final Color color;
  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => _Sheet(
    tint: color,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        SizedBox(
          height: context.spacing.space6,
          child: Row(
            spacing: 9,
            children: [
              Icon(icon, size: 21, color: color),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: Theme.of(context).textTheme.titleMedium!
                      .copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
        ...children,
      ],
    ),
  );
}

/// The surface of a card, which stands before the world.
class _Sheet extends StatelessWidget {
  const _Sheet({required this.child, this.tint});

  final Color? tint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final surface = context.colors.surfaceRaised;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: context.spacing.space3,
      ),
      decoration: BoxDecoration(
        color: switch (tint) {
          final tint? => Color.alphaBlend(
            tint.withValues(alpha: 0.15),
            surface,
          ),
          null => surface,
        },
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: context.colors.shadow.withValues(alpha: 0.24),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// A field with a value in it.
class _Field extends StatelessWidget {
  const _Field({required this.child, this.fill});

  final Widget child;
  final Color? fill;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 160),
    height: 37,
    padding: const EdgeInsets.symmetric(horizontal: 11),
    alignment: Alignment.centerLeft,
    decoration: BoxDecoration(
      color: fill ?? context.colors.surface.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(9),
    ),
    child: child,
  );
}

class _FieldText extends StatelessWidget {
  const _FieldText(this.text, {this.muted = false});

  final String text;
  final bool muted;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    textScaler: TextScaler.noScaling,
    style: Theme.of(context).textTheme.bodyLarge!.copyWith(
      color: muted
          ? context.colors.contentSecondary
          : context.colors.contentPrimary,
      height: 1.2,
    ),
  );
}

/// The pointer of somebody who edits. A teammate's has a name.
class _Pointer extends StatelessWidget {
  const _Pointer({required this.color, this.name});

  final Color color;
  final String? name;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      CustomPaint(
        size: const Size(15, 19),
        painter: _PointerPainter(
          color: color,
          edge: context.colors.surfaceRaised,
        ),
      ),
      if (name case final name?)
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            name,
            textScaler: TextScaler.noScaling,
            style: Theme.of(context).textTheme.labelMedium!
                .copyWith(color: color.on(context)),
          ),
        ),
    ],
  );
}

class _PointerPainter extends CustomPainter {
  const _PointerPainter({required this.color, required this.edge});

  final Color color;
  final Color edge;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final arrow = Path()
      ..moveTo(1, 1)
      ..lineTo(w, h * 0.62)
      ..lineTo(w * 0.52, h * 0.66)
      ..lineTo(w * 0.28, h)
      ..close();
    canvas
      ..drawPath(
        arrow,
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 4,
      )
      ..drawPath(arrow, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PointerPainter old) =>
      old.color != color || old.edge != edge;
}

/// Moves a pointer over a card, as the time of the story tells.
class _PointedAt extends StatelessWidget {
  const _PointedAt({
    required this.clock,
    required this.along,
    required this.child,
    this.pointer,
    this.seen,
  });

  final StoryClock clock;

  /// Where it points at a moment, and how firmly it presses, up to one.
  final ({Offset at, double press}) Function(double at) along;

  /// How much there is to see of it at a moment, up to one. Without this it is
  /// always there.
  final double Function(double at)? seen;
  final Widget? pointer;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    fit: StackFit.expand,
    children: [
      child,
      AnimatedBuilder(
        animation: clock,
        builder: (context, pointer) {
          final (:at, :press) = along(clock.at);
          return Positioned(
            left: at.dx,
            top: at.dy,
            child: Transform.scale(
              scale: 1 - press.clamp(0, 1) * 0.1,
              alignment: Alignment.topLeft,
              child: Opacity(
                opacity: seen?.call(clock.at) ?? 1,
                child: pointer,
              ),
            ),
          );
        },
        child: pointer ?? _Pointer(color: context.colors.contentBrand),
      ),
    ],
  );
}

/// A rule of Minecraft that changes: a block that does not break.
class _RuleCard extends StatelessWidget {
  const _RuleCard(this.clock, {required this.title, required this.denies});

  final StoryClock clock;
  final String title;

  /// When it is set to deny.
  final double denies;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _PointedAt(
      clock: clock,
      along: (at) => (
        at: Offset.lerp(
          const Offset(296, 128),
          const Offset(262, 92),
          during(at, denies - 0.5, denies - 0.08),
        )!,
        press: bump(at, denies - 0.1, denies + 0.12),
      ),
      child: _Entry(
        color: colors.contentWarning,
        icon: Icons.shield_outlined,
        title: title,
        children: [
          const Spacer(),
          SizedBox(
            height: 46,
            child: AnimatedBuilder(
              animation: clock,
              builder: (context, _) {
                final moved = during(
                  clock.at,
                  denies - 0.06,
                  denies + 0.12,
                  Curves.easeOutBack,
                );
                final denied = moved > 0.5;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Align(
                        alignment: Alignment(moved * 2 - 1, 0),
                        child: FractionallySizedBox(
                          widthFactor: 0.5,
                          heightFactor: 1,
                          child: Padding(
                            padding: EdgeInsets.all(context.spacing.space1),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: denied
                                    ? colors.dangerContainer
                                    : colors.surfaceEmphasized,
                                borderRadius: context.shapes.mediumBorderRadius,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Center(
                              child: _FieldText("Allow", muted: denied),
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: _FieldText("Deny", muted: !denied),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

/// Who speaks, and what is typed for them.
class _DialogueCard extends StatelessWidget {
  const _DialogueCard(
    this.clock, {
    required this.speaker,
    required this.portrait,
    required this.text,
    required this.said,
  });

  final StoryClock clock;
  final String speaker;

  /// The drawing of their face.
  final String portrait;
  final String text;

  /// When it is said in the world.
  final double said;

  @override
  Widget build(BuildContext context) => _Entry(
    color: context.colors.contentInfo,
    icon: Icons.chat_bubble_outline_rounded,
    title: "Dialogue",
    children: [
      _Field(
        child: Row(
          spacing: 9,
          children: [PixelDrawing(portrait, size: 22), _FieldText(speaker)],
        ),
      ),
      _Field(
        child: AnimatedBuilder(
          animation: clock,
          builder: (context, _) {
            // The last letter is there when it is said in the world.
            final letters =
                text.length -
                ((said - clock.at) / 0.12).ceil().clamp(0, text.length);
            return _Typing(
              text.substring(0, letters),
              writes: (clock.life * 2).floor().isEven,
            );
          },
        ),
      ),
    ],
  );
}

/// Text with a caret behind it.
class _Typing extends StatelessWidget {
  const _Typing(this.text, {required this.writes});

  final String text;
  final bool writes;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 1,
    children: [
      _FieldText(text),
      SizedBox(
        width: 2,
        height: 19,
        child: ColoredBox(
          color: writes ? context.colors.contentBrand : StoryColors.unseen,
        ),
      ),
    ],
  );
}

/// Two answers, each with a line to what follows from it.
class _OptionsCard extends StatelessWidget {
  const _OptionsCard(this.clock, {required this.title, required this.question});

  final StoryClock clock;
  final String title;
  final Question question;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.contentAccent;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        _Entry(
          color: color,
          icon: Icons.forum_outlined,
          title: title,
          children: [
            for (final (index, answer) in question.answers.indexed)
              AnimatedBuilder(
                animation: clock,
                builder: (context, child) {
                  final comes = during(
                    clock.at,
                    question.from - 0.75 + index * 0.35,
                    question.from - 0.45 + index * 0.35,
                    Curves.easeOutCubic,
                  );
                  return Opacity(
                    opacity: comes,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - comes)),
                      child: child,
                    ),
                  );
                },
                child: ValueListenableBuilder(
                  valueListenable: clock.moment,
                  builder: (context, moment, _) {
                    final chosen = moment.chosen == index;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _Field(
                          fill: chosen ? color.withValues(alpha: 0.32) : null,
                          child: _FieldText(answer),
                        ),
                        Positioned(
                          // Past the edge of the field and that of the card.
                          right: -14 - _EditorCard.sticksOut,
                          top: 0,
                          bottom: 0,
                          width: 42,
                          child: CustomPaint(
                            painter: _Connector(
                              color: chosen
                                  ? color
                                  : context.colors.contentSecondary,
                              strong: chosen,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A line out of an entry to the next one, with its dot and its arrow.
class _Connector extends CustomPainter {
  const _Connector({required this.color, this.strong = false});

  final Color color;
  final bool strong;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strong ? 3 : 2;
    canvas
      ..drawCircle(Offset(4, y), strong ? 5 : 4, Paint()..color = color)
      ..drawLine(Offset(4, y), Offset(size.width - 4, y), line)
      ..drawPath(
        Path()
          ..moveTo(size.width - 9, y - 5)
          ..lineTo(size.width - 3, y)
          ..lineTo(size.width - 9, y + 5),
        line,
      );
  }

  @override
  bool shouldRepaint(_Connector old) =>
      old.color != color || old.strong != strong;
}

/// What follows from the answer, which opens right before it happens.
class _ActionCard extends StatelessWidget {
  const _ActionCard(
    this.clock, {
    required this.icon,
    required this.title,
    required this.name,
    required this.value,
    required this.runs,
    required this.done,
  });

  final StoryClock clock;
  final IconData icon;
  final String title;

  /// The one thing that is set on it, and what that is at a moment.
  final String name;
  final String Function(double at) value;

  /// When it happens in the world, and when that is over.
  final double runs;
  final double done;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.contentAccent;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        _Entry(
          color: color,
          icon: icon,
          title: title,
          children: [
            _Field(
              child: Row(
                children: [
                  _FieldText(name, muted: true),
                  const Spacer(),
                  AnimatedBuilder(
                    animation: clock,
                    builder: (context, _) => _FieldText(value(clock.at)),
                  ),
                ],
              ),
            ),
            _Field(
              child: Row(
                children: [
                  const _FieldText("Start", muted: true),
                  const Spacer(),
                  AnimatedBuilder(
                    animation: clock,
                    builder: (context, _) {
                      final running = clock.at >= runs;
                      return Row(
                        spacing: 7,
                        children: [
                          _Dot(on: running, color: color),
                          _FieldText(
                            clock.at >= done
                                ? "Done"
                                : running
                                ? "Runs"
                                : "Ready",
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        Positioned(
          left: -26,
          top: 12,
          width: 28,
          height: 24,
          child: CustomPaint(painter: _Connector(color: color, strong: true)),
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.on, required this.color});

  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    width: 10,
    height: 10,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? color : context.colors.contentDisabled,
    ),
  );
}

/// What is kept about the player, which the task counts.
class _QuestCard extends StatelessWidget {
  const _QuestCard(this.clock, {required this.title, required this.fact});

  final StoryClock clock;
  final String title;

  /// The stored value that it counts.
  final String fact;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: clock.moment,
    builder: (context, moment, _) => _build(context, done: moment.done ?? true),
  );

  Widget _build(BuildContext context, {required bool done}) {
    final color = context.colors.contentSuccess;
    return _Entry(
      color: color,
      icon: Icons.flag_outlined,
      title: title,
      children: [
        _Field(
          child: Row(
            children: [
              Expanded(child: _FieldText(fact, muted: true)),
              _Counts(
                done: done,
                style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                  color: context.colors.contentPrimary,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: context.spacing.space3,
              child: ColoredBox(
                color: context.colors.surface.withValues(alpha: 0.72),
                child: AnimatedFractionallySizedBox(
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutBack,
                  alignment: Alignment.centerLeft,
                  widthFactor: done ? 1 : 0,
                  child: ColoredBox(color: color),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A formula that starts something as soon as it is true.
class _FormulaCard extends StatelessWidget {
  const _FormulaCard(
    this.clock, {
    required this.title,
    required this.fact,
    required this.rest,
    required this.number,
    required this.holds,
    required this.then,
    this.icon = Icons.meeting_room_outlined,
    this.waits = _untrue,
  });

  final StoryClock clock;
  final String title;

  /// The formula: a fact, what is asked of it, and a number.
  final String fact;
  final String rest;
  final String number;

  /// When it becomes true, and what that starts.
  final double holds;
  final String then;

  /// What it tells until then, at each moment.
  final String Function(double at) waits;
  final IconData icon;

  static String _untrue(double at) => "Waits until it is true";

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final code = Theme.of(context).textTheme.bodyLarge!.technical
        .copyWith(height: 1.2, fontSize: 15, color: colors.contentPrimary);
    return AnimatedBuilder(
      animation: clock,
      builder: (context, _) {
        final isTrue = clock.at >= holds;
        final color = isTrue ? colors.contentSuccess : colors.contentWarning;
        return _Entry(
          color: color,
          icon: icon,
          title: title,
          children: [
            Row(
              spacing: context.spacing.space2,
              children: [
                Expanded(
                  child: _Field(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: fact,
                            style: code.copyWith(color: colors.contentInfo),
                          ),
                          TextSpan(text: rest),
                          TextSpan(
                            text: number,
                            style: code.copyWith(color: colors.contentAccent),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      style: code,
                      textScaler: TextScaler.noScaling,
                    ),
                  ),
                ),
                Container(
                  width: 37,
                  height: 37,
                  decoration: BoxDecoration(
                    color: colors.selectionContainer,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    Icons.functions,
                    size: 21,
                    color: colors.contentBrand,
                  ),
                ),
              ],
            ),
            Row(
              spacing: 9,
              children: [
                const SizedBox(width: 1),
                _Dot(on: isTrue, color: color),
                _FieldText(isTrue ? then : waits(clock.at), muted: !isTrue),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// The timeline of the cutscene, which plays along with it.
class _SceneCard extends StatelessWidget {
  const _SceneCard(
    this.clock, {
    required this.from,
    required this.until,
    required this.keys,
    this.second,
  });

  final StoryClock clock;

  /// The part of the story it shows.
  final double from;
  final double until;

  /// When the camera is somewhere on purpose.
  final List<double> keys;

  /// What a teammate puts below the camera.
  final _Track? second;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = Theme.of(context).textTheme;
    final sheet = _Sheet(
      child: AnimatedBuilder(
        animation: clock,
        builder: (context, _) => CustomPaint(
          size: Size.infinite,
          painter: _TimelinePainter(
            at: clock.at,
            from: from,
            until: until,
            keys: keys,
            second: second,
            lane: colors.surface,
            tick: colors.contentSecondary,
            camera: colors.contentInfo,
            title: colors.contentAccent,
            playhead: colors.contentDanger,
            name: texts.labelLarge!.copyWith(color: colors.contentSecondary),
            text: texts.labelLarge!.copyWith(color: colors.contentPrimary),
          ),
        ),
      ),
    );
    final track = second;
    if (track == null) {
      return Center(child: SizedBox(height: 92, child: sheet));
    }
    return _PointedAt(
      clock: clock,
      pointer: _Pointer(color: colors.contentAccent, name: "Sam"),
      // Gone again when it is done, or a phone would show half a name.
      seen: (at) =>
          during(at, track.brings - 0.7, track.brings - 0.45) *
          (1 - during(at, track.lands + 0.5, track.lands + 0.85)),
      along: (at) {
        final _Track(:brings, :lands) = track;
        const away = Offset(300, 150);
        final arrives = during(at, brings - 0.7, brings);
        final goes = during(at, lands + 0.5, lands + 1.3);
        // The tip stays at one place of what it drags.
        final held =
            _TimelinePainter.heldAt(track, at, from: from, until: until) +
            const Offset(28, 32);
        return (
          at: Offset.lerp(Offset.lerp(away, held, arrives), away, goes)!,
          press:
              bump(at, brings - 0.08, brings + 0.14) +
              bump(at, lands - 0.08, lands + 0.14),
        );
      },
      child: sheet,
    );
  }
}

/// A track of a cutscene with one thing on it, which a teammate drags there.
class _Track {
  const _Track(
    this.name, {
    required this.label,
    required this.brings,
    required this.lands,
  });

  final String name;
  final String label;

  /// When they take it, and when they let go of it: as it begins in the world.
  final double brings;
  final double lands;
}

class _TimelinePainter extends CustomPainter {
  const _TimelinePainter({
    required this.at,
    required this.from,
    required this.until,
    required this.keys,
    required this.second,
    required this.lane,
    required this.tick,
    required this.camera,
    required this.title,
    required this.playhead,
    required this.name,
    required this.text,
  });

  final double at;
  final double from;
  final double until;
  final List<double> keys;
  final _Track? second;
  final Color lane;
  final Color tick;
  final Color camera;
  final Color title;
  final Color playhead;
  final TextStyle name;
  final TextStyle text;

  static const _names = 62.0;
  static const _high = 40.0;
  static const _gap = 6.0;
  static const _top = 19.0;

  /// Where on the card the left top of what is dragged is at a moment.
  static Offset heldAt(
    _Track track,
    double at, {
    required double from,
    required double until,
  }) {
    final wide = _EditorCard.size.width - 28 - _names;
    final comes = 1 - during(at, track.brings, track.lands);
    return Offset(
          14 + _names + (track.lands - from) / (until - from) * wide,
          12 + _top + _high + _gap,
        ) +
        _dragged * comes;
  }

  /// How far from its place it is taken.
  static const _dragged = Offset(34, 26);

  @override
  void paint(Canvas canvas, Size size) {
    double x(double time) =>
        _names + (time - from) / (until - from) * (size.width - _names);
    final line = Paint()
      ..color = tick.withValues(alpha: 0.5)
      ..strokeWidth = 1.5;
    for (var i = 0; i <= until - from; i++) {
      final left = x(from + i);
      canvas.drawLine(Offset(left, i.isEven ? 3 : 7), Offset(left, 13), line);
    }
    const high = _high;
    const gap = _gap;
    const top = _top;
    for (final (index, track) in ["Camera", ?second?.name].indexed) {
      final y = top + index * (high + gap);
      canvas.drawRRect(
        RRect.fromLTRBR(
          _names,
          y,
          size.width,
          y + high,
          const Radius.circular(9),
        ),
        Paint()..color = lane.withValues(alpha: 0.72),
      );
      _write(canvas, track, name, Offset(0, y + high / 2), _names - 8);
    }
    void segment(Rect place, Color color, {double strength = 1}) {
      final shape = RRect.fromRectAndRadius(
        place.deflate(4),
        const Radius.circular(9),
      );
      canvas
        ..drawRRect(
          shape,
          Paint()..color = color.withValues(alpha: 0.26 * strength),
        )
        ..drawRRect(
          shape,
          Paint()
            ..color = color.withValues(alpha: 0.7 * strength)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
    }

    segment(Rect.fromLTRB(x(from + 0.1), top, size.width, top + high), camera);
    for (final time in keys) {
      final near = 1 - ((at - time).abs() / 0.25).clamp(0.0, 1.0);
      canvas
        ..save()
        ..translate(x(time), top + high / 2)
        ..rotate(pi / 4);
      final side = 11.0 + near * 5;
      canvas
        ..drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: side, height: side),
            const Radius.circular(2),
          ),
          Paint()..color = camera,
        )
        ..restore();
    }
    if (second case _Track(:final label, brings: final taken, :final lands)
        when at > taken) {
      final brings = during(at, taken, lands);
      const y = top + high + gap;
      final place = Rect.fromLTRB(x(lands), y, size.width, y + high);
      final comes = 1 - brings;
      final dragged = place.shift(_dragged * comes);
      segment(dragged, title, strength: min(1, brings * 3));
      _write(
        canvas,
        label,
        text.copyWith(color: text.color!.withValues(alpha: min(1, brings * 3))),
        dragged.centerLeft + const Offset(11, 0),
        dragged.width - 14,
      );
    }
    final now = x(at.clamp(from, until));
    canvas
      ..drawLine(
        Offset(now, 6),
        Offset(now, size.height),
        Paint()
          ..color = playhead
          ..strokeWidth = 2,
      )
      ..drawPath(
        Path()
          ..moveTo(now - 6, 0)
          ..lineTo(now + 6, 0)
          ..lineTo(now + 6, 6)
          ..lineTo(now, 12)
          ..lineTo(now - 6, 6)
          ..close(),
        Paint()..color = playhead,
      );
  }

  static void _write(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset left,
    double room,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      ellipsis: "…",
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: max(0, room));
    painter
      ..paint(canvas, left - Offset(0, painter.height / 2))
      ..dispose();
  }

  @override
  bool shouldRepaint(_TimelinePainter old) => old.at != at || old.lane != lane;
}

/// What kind of entry it is, which gives it its color.
enum _Kind {
  /// Something that begins when something happens.
  start,

  /// Something that is kept.
  stored;

  Color of(BuildContext context) => switch (this) {
    start => context.colors.contentWarning,
    stored => context.colors.contentSuccess,
  };
}

/// One value of an entry.
class _Value {
  const _Value(this.name, this.at, {this.on, this.portrait});

  final String name;

  /// What it is at a moment.
  final String Function(double at) at;

  /// Whether it is on at a moment, for a value that shows that.
  final bool Function(double at)? on;

  /// The drawing of the face of who it is about.
  final String? portrait;
}

/// An entry with its values, which change as the world does.
class _FieldsCard extends StatelessWidget {
  const _FieldsCard(
    this.clock, {
    required this.kind,
    required this.icon,
    required this.title,
    required this.fields,
  });

  final StoryClock clock;
  final _Kind kind;
  final IconData icon;
  final String title;
  final List<_Value> fields;

  @override
  Widget build(BuildContext context) {
    final color = kind.of(context);
    return _Entry(
      color: color,
      icon: icon,
      title: title,
      children: [
        for (final field in fields)
          AnimatedBuilder(
            animation: clock,
            builder: (context, _) => _row(field, color),
          ),
      ],
    );
  }

  Widget _row(_Value field, Color color) {
    final value = field.at(clock.at);
    final on = field.on?.call(clock.at);
    return _Field(
      fill: on ?? false ? color.withValues(alpha: 0.28) : null,
      child: Row(
        spacing: 9,
        children: [
          if (field.portrait case final portrait?)
            PixelDrawing(portrait, size: 22),
          _FieldText(field.name, muted: field.portrait == null),
          const Spacer(),
          if (on != null) _Dot(on: on, color: color),
          _Swaps(shows: value, child: _FieldText(value)),
        ],
      ),
    );
  }
}

/// The text of a title, in which a teammate changes a word before they publish
/// it. In the world it changes at once.
class _TitleCard extends StatelessWidget {
  const _TitleCard(
    this.clock, {
    required this.before,
    required this.first,
    required this.second,
    required this.writes,
    required this.written,
    required this.takes,
    required this.publishes,
  });

  final StoryClock clock;

  /// What stays, the word behind it, and what that becomes.
  final String before;
  final String first;
  final String second;

  /// When the title is typed, and when all of it is there and published.
  final double writes;
  final double written;

  /// When the teammate takes the word, and when they publish.
  final double takes;
  final double publishes;

  static const _away = Offset(300, 156);

  /// On the word, where the name of who points stays clear of the button.
  static const _word = Offset(126, 68);
  static const _below = Offset(238, 146);
  static const _button = Offset(262, 118);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = colors.contentAccent;
    final types = takes + (publishes - takes) * 0.35;
    final typed = takes + (publishes - takes) * 0.72;
    return _PointedAt(
      clock: clock,
      pointer: _Pointer(color: color, name: "Sam"),
      seen: (at) => during(at, takes - 0.5, takes - 0.25),
      along: (at) => (
        // It waits below the button, whose name has to be read.
        at: Offset.lerp(
          Offset.lerp(
            Offset.lerp(_away, _word, during(at, takes - 0.5, takes)),
            _below,
            during(at, types, typed),
          ),
          _button,
          during(at, publishes - 0.32, publishes - 0.06),
        )!,
        press:
            bump(at, takes - 0.05, takes + 0.2) +
            bump(at, publishes - 0.12, publishes + 0.12),
      ),
      child: _Entry(
        color: color,
        icon: Icons.title_rounded,
        title: "Title",
        children: [
          _Field(
            child: AnimatedBuilder(
              animation: clock,
              builder: (context, _) {
                final at = clock.at;
                final all = "$before$first";
                if (at < takes) {
                  final share = ((at - writes) / (written - writes)).clamp(
                    0.0,
                    1.0,
                  );
                  return _Typing(
                    all.substring(0, (share * all.length).round()),
                    writes: (clock.life * 2).floor().isEven,
                  );
                }
                final letters = ((at - types) / (typed - types) * second.length)
                    .ceil()
                    .clamp(0, second.length);
                return Row(
                  children: [
                    _FieldText(before),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: letters == 0
                            ? color.withValues(alpha: 0.35)
                            : StoryColors.unseen,
                        borderRadius: context.shapes.smallBorderRadius,
                      ),
                      child: letters == 0
                          ? _FieldText(first)
                          : _Typing(
                              second.substring(0, letters),
                              writes: at < typed,
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: AnimatedBuilder(
              animation: clock,
              builder: (context, _) {
                final at = clock.at;
                final published =
                    at >= publishes || at >= written && at < types;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: published
                        ? colors.contentSuccess
                        : colors.contentBrand,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      published ? "Published" : "Publish",
                      textScaler: TextScaler.noScaling,
                      style: Theme.of(context).textTheme.labelLarge!.copyWith(
                        color:
                            (published
                                    ? colors.contentSuccess
                                    : colors.contentBrand)
                                .on(context),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
