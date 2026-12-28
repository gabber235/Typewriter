part of "story_stage.dart";

/// One piece of the editor, large enough to read: the same entries, options,
/// formula and timeline a person builds with. It changes at the same moment as
/// the world.
class _EditorCard extends StatelessWidget {
  const _EditorCard({required this.clock});

  final StoryClock clock;

  /// How large it is before it is made to fit.
  static const size = Size(312, 138);

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
    size: size,
    child: ValueListenableBuilder(
      valueListenable: clock.moment,
      builder: (context, moment, _) => AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 420),
        reverseDuration: const Duration(milliseconds: 200),
        switchInCurve: Curves.easeOutBack,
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
          key: ValueKey(moment.card),
          child: switch (moment.card) {
            StoryCard.rule => _RuleCard(clock),
            StoryCard.dialogue => _DialogueCard(clock),
            StoryCard.options => _OptionsCard(clock),
            StoryCard.action => _ActionCard(clock),
            StoryCard.quest => _QuestCard(moment),
            StoryCard.formula => _FormulaCard(clock),
            StoryCard.scene => _SceneCard(clock),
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
  });

  final StoryClock clock;

  /// Where it points at a moment, and how firmly it presses, up to one.
  final ({Offset at, double press}) Function(double at) along;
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
              scale: 1 - press * 0.2,
              alignment: Alignment.topLeft,
              child: pointer,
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
  const _RuleCard(this.clock);

  final StoryClock clock;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _PointedAt(
      clock: clock,
      along: (at) => (
        at: Offset.lerp(
          const Offset(296, 128),
          const Offset(262, 92),
          during(at, 0.12, Beats.strike - 0.08),
        )!,
        press: bump(at, Beats.strike - 0.1, Beats.strike + 0.12),
      ),
      child: _Entry(
        color: colors.contentWarning,
        icon: Icons.shield_outlined,
        title: "On Block Break",
        children: [
          const Spacer(),
          SizedBox(
            height: 46,
            child: AnimatedBuilder(
              animation: clock,
              builder: (context, _) {
                final denies = during(
                  clock.at,
                  Beats.strike - 0.06,
                  Beats.strike + 0.12,
                  Curves.easeOutBack,
                );
                final denied = denies > 0.5;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surface.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Align(
                        alignment: Alignment(denies * 2 - 1, 0),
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
  const _DialogueCard(this.clock);

  final StoryClock clock;

  @override
  Widget build(BuildContext context) => _Entry(
    color: context.colors.contentInfo,
    icon: Icons.chat_bubble_outline_rounded,
    title: "Dialogue",
    children: [
      const _Field(
        child: Row(
          spacing: 9,
          children: [
            CustomPaint(size: Size(22, 20), painter: _PipFace()),
            _FieldText("Pip"),
          ],
        ),
      ),
      _Field(
        child: AnimatedBuilder(
          animation: clock,
          builder: (context, _) {
            // The last letter is there when it is said in the world.
            final letters =
                pipSays.length -
                ((Beats.boo - clock.at) / 0.12).ceil().clamp(0, pipSays.length);
            return _Typing(
              pipSays.substring(0, letters),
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

/// The face of the speaker, in pixels.
class _PipFace extends CustomPainter {
  const _PipFace();

  @override
  void paint(Canvas canvas, Size size) {
    final pixel = size.width / 11;
    void block(double x, double y, double wide, double high, Color color) =>
        canvas.drawRect(
          Rect.fromLTWH(x * pixel, y * pixel, wide * pixel, high * pixel),
          Paint()..color = color,
        );
    block(0, 1, 11, 9, StoryColors.pip);
    block(5, 0, 1.4, 1, StoryColors.pipLock);
    for (final x in const [1.6, 6.4]) {
      block(x, 3.4, 3, 3, StoryColors.pipEyes);
      block(x + 1, 4.2, 1.6, 2, StoryColors.pipDark);
    }
    block(4.2, 7.8, 2.6, 0.9, StoryColors.pipDark);
  }

  @override
  bool shouldRepaint(_PipFace old) => false;
}

/// Two answers, each with a line to what follows from it.
class _OptionsCard extends StatelessWidget {
  const _OptionsCard(this.clock);

  final StoryClock clock;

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
          title: mumSays,
          children: [
            for (final (index, answer) in storyAnswers.indexed)
              AnimatedBuilder(
                animation: clock,
                builder: (context, child) {
                  final comes = during(
                    clock.at,
                    Beats.asks - 0.75 + index * 0.35,
                    Beats.asks - 0.45 + index * 0.35,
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
                          right: -34,
                          top: 0,
                          bottom: 0,
                          width: 40,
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
  const _ActionCard(this.clock);

  final StoryClock clock;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.contentAccent;
    final builds = clock.chosen == 1;
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        _Entry(
          color: color,
          icon: builds ? Icons.layers_outlined : Icons.directions_run_rounded,
          title: builds ? "Dirt tower" : "Minecart escape",
          children: [
            _Field(
              child: Row(
                children: [
                  _FieldText(builds ? "Blocks" : "Vehicle", muted: true),
                  const Spacer(),
                  if (builds)
                    AnimatedBuilder(
                      animation: clock,
                      builder: (context, _) =>
                          _FieldText("${Director.blocksAt(clock.at)} / 3"),
                    )
                  else
                    const _FieldText("Minecart"),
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
                      final runs = clock.at >= Beats.scare;
                      return Row(
                        spacing: 7,
                        children: [
                          _Dot(on: runs, color: color),
                          _FieldText(runs ? "Runs" : "On answer"),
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
  const _QuestCard(this.moment);

  final StoryMoment moment;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.contentSuccess;
    final scared = moment.scared ?? 0;
    return _Entry(
      color: color,
      icon: Icons.flag_outlined,
      title: "Scare a miner",
      children: [
        _Field(
          child: Row(
            children: [
              const _FieldText("scares(Pip)", muted: true),
              const Spacer(),
              _Counts(
                scared: scared,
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
                  widthFactor: scared.toDouble(),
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
  const _FormulaCard(this.clock);

  final StoryClock clock;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final code = Theme.of(context).textTheme.bodyLarge!.technical
        .copyWith(height: 1.2, fontSize: 15, color: colors.contentPrimary);
    return AnimatedBuilder(
      animation: clock,
      builder: (context, _) {
        final holds = clock.at >= Beats.glows;
        final color = holds ? colors.contentSuccess : colors.contentWarning;
        return _Entry(
          color: color,
          icon: Icons.meeting_room_outlined,
          title: "Open gate",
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
                            text: "scares",
                            style: code.copyWith(color: colors.contentInfo),
                          ),
                          const TextSpan(text: "(Pip) >= "),
                          TextSpan(
                            text: "1",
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
                _Dot(on: holds, color: color),
                _FieldText(
                  holds ? "True, so the gate opens" : "Waits until it is true",
                  muted: !holds,
                ),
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
  const _SceneCard(this.clock);

  final StoryClock clock;

  /// Where a teammate puts the title: they bring it, and let go of it when it
  /// lands in the world.
  static const _brings = Beats.mounts + 0.5;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = Theme.of(context).textTheme;
    return _PointedAt(
      clock: clock,
      pointer: _Pointer(color: colors.contentAccent, name: "Sam"),
      along: (at) {
        final brings = during(at, _brings, Beats.title);
        final goes = during(at, Beats.title + 0.5, Beats.title + 1.3);
        return (
          at: Offset.lerp(
            Offset.lerp(const Offset(284, 44), const Offset(238, 116), brings),
            const Offset(284, 44),
            goes,
          )!,
          press: brings > 0 && goes == 0 && at < Beats.title ? 1 : 0,
        );
      },
      child: _Sheet(
        child: AnimatedBuilder(
          animation: clock,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            painter: _TimelinePainter(
              at: clock.at,
              brings: during(clock.at, _brings, Beats.title),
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
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  const _TimelinePainter({
    required this.at,
    required this.brings,
    required this.lane,
    required this.tick,
    required this.camera,
    required this.title,
    required this.playhead,
    required this.name,
    required this.text,
  });

  final double at;
  final double brings;
  final Color lane;
  final Color tick;
  final Color camera;
  final Color title;
  final Color playhead;
  final TextStyle name;
  final TextStyle text;

  static const _names = 62.0;

  @override
  void paint(Canvas canvas, Size size) {
    double x(double time) =>
        _names +
        (time - Beats.cutscene) /
            (Beats.ends - Beats.cutscene) *
            (size.width - _names);
    final line = Paint()
      ..color = tick.withValues(alpha: 0.5)
      ..strokeWidth = 1.5;
    for (var i = 0; i <= 11; i++) {
      final left = x(Beats.cutscene + i);
      canvas.drawLine(Offset(left, i.isEven ? 3 : 7), Offset(left, 13), line);
    }
    const high = 40.0;
    const gap = 6.0;
    const top = 19.0;
    for (final (index, label) in const ["Camera", "Title"].indexed) {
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
      _write(canvas, label, name, Offset(0, y + high / 2), _names - 8);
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

    segment(
      Rect.fromLTRB(x(Beats.cutscene + 0.1), top, size.width, top + high),
      camera,
    );
    for (final time in const [
      Beats.cutscene + 0.95,
      Beats.chicken - 0.2,
      Beats.title,
      Beats.charge,
    ]) {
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
    if (brings > 0) {
      const y = top + high + gap;
      final place = Rect.fromLTRB(x(Beats.title), y, size.width, y + high);
      final comes = 1 - brings;
      final dragged = place.shift(Offset(comes * 60, comes * 26));
      segment(dragged, title, strength: min(1, brings * 3));
      _write(
        canvas,
        "Gatekeeper",
        text.copyWith(color: text.color!.withValues(alpha: min(1, brings * 3))),
        dragged.centerLeft + const Offset(11, 0),
        dragged.width - 14,
      );
    }
    final now = x(at.clamp(Beats.cutscene, Beats.ends));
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
