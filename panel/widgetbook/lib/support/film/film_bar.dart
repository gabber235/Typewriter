import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/support/film/film.dart";

/// Goes through a film: play and pause, one frame back or forward, any moment on
/// the line, and slower. It says which frame shows, so a picture of it tells
/// where to look.
///
/// With the keyboard the arrows go one frame, ten with Shift, and to the next
/// mark with Alt. Home and End go to the ends.
class FilmBar extends StatelessWidget {
  const FilmBar({required this.reel, required this.onFocusChange, super.key});

  final FilmReel reel;
  final ValueChanged<bool> onFocusChange;

  static String _time(int frame) {
    final seconds = frame / FilmReel.perSecond;
    final whole = seconds.floor();
    final parts = ((seconds - whole) * 1000).floor();
    return "${whole ~/ 60}:${"${whole % 60}".padLeft(2, "0")}"
        ".${"$parts".padLeft(3, "0")}";
  }

  static String _named(double speed) => switch (speed) {
    1 => "Normal",
    0.5 => "Half",
    0.25 => "Quarter",
    _ => "Tenth",
  };

  void _toMark(int way) {
    final frames = [for (final mark in reel.marks) mark.frame];
    final next = way < 0
        ? frames.where((frame) => frame < reel.frame).lastOrNull ?? 0
        : frames.where((frame) => frame > reel.frame).firstOrNull ??
              reel.length;
    reel.goTo(next);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final marks = HardwareKeyboard.instance.isAltPressed;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        marks ? _toMark(-1) : reel.step(-_FrameButton.frames);
      case LogicalKeyboardKey.arrowRight:
        marks ? _toMark(1) : reel.step(_FrameButton.frames);
      case LogicalKeyboardKey.home:
        reel.goTo(0);
      case LogicalKeyboardKey.end:
        reel.goTo(reel.length);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: PanelRoot(
      child: Surface(
        color: context.colors.ground,
        foreground: context.colors.contentPrimary,
        secondaryForeground: context.colors.contentSecondary,
        child: ColoredBox(
          color: context.colors.ground,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: onFocusChange,
            onKeyEvent: _onKey,
            child: Padding(
              padding: EdgeInsets.all(context.spacing.space3),
              child: ListenableBuilder(
                listenable: reel,
                builder: (context, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: context.spacing.space2,
                  children: [
                    _Line(reel: reel),
                    _controls(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _controls(BuildContext context) {
    final numbers = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final quiet = numbers?.copyWith(color: context.colors.contentSecondary);
    return Wrap(
      spacing: context.spacing.space3,
      runSpacing: context.spacing.space2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _FrameButton(
              label: "One frame back, ten with Shift",
              icon: Icons.chevron_left_rounded,
              onStep: (frames) => reel.step(-frames),
            ),
            Button.icon(
              label: reel.plays ? "Pause" : "Play",
              icon: Icon(
                reel.plays ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
              onPressed: reel.plays ? reel.pause : reel.play,
            ),
            _FrameButton(
              label: "One frame forward, ten with Shift",
              icon: Icons.chevron_right_rounded,
              onStep: reel.step,
            ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: context.spacing.space1,
          children: [
            for (final speed in FilmReel.speeds)
              ToggleChip(
                label: _named(speed),
                selected: speed == reel.speed,
                staysOn: true,
                onChanged: (_) => reel.playAt(speed),
              ),
          ],
        ),
        // It changes all the time, so nothing comes after it that would move.
        Text.rich(
          TextSpan(
            text: _time(reel.frame),
            style: numbers?.copyWith(fontWeight: FontWeight.w600),
            children: [
              TextSpan(
                text: "  frame ${reel.frame} of ${reel.length}",
                style: quiet,
              ),
              if (reel.beat case final beat?)
                TextSpan(text: "  $beat", style: numbers),
            ],
          ),
        ),
      ],
    );
  }
}

/// Goes one frame on or back, and goes on with that while it is held.
class _FrameButton extends HookWidget {
  const _FrameButton({
    required this.label,
    required this.icon,
    required this.onStep,
  });

  final String label;
  final IconData icon;
  final ValueChanged<int> onStep;

  /// How many frames a step is now.
  static int get frames => HardwareKeyboard.instance.isShiftPressed ? 10 : 1;

  static const _waits = Duration(milliseconds: 350);
  static const _each = Duration(milliseconds: 50);

  @override
  Widget build(BuildContext context) {
    final repeats = useRef<Timer?>(null);
    final went = useRef(false);
    final step = useRef(onStep)..value = onStep;
    void stop() => repeats.value?.cancel();
    useEffect(() => stop, const []);
    return Listener(
      onPointerDown: (_) {
        went.value = false;
        repeats.value = Timer(_waits, () {
          repeats.value = Timer.periodic(_each, (_) {
            went.value = true;
            step.value(frames);
          });
        });
      },
      onPointerUp: (_) => stop(),
      onPointerCancel: (_) => stop(),
      child: Button.icon(
        label: label,
        icon: Icon(icon),
        // Letting go of it is no step of its own.
        onPressed: () => went.value ? went.value = false : onStep(frames),
      ),
    );
  }
}

/// The whole film from left to right, with its marks.
class _Line extends HookWidget {
  const _Line({required this.reel});

  final FilmReel reel;

  static const _high = 28.0;
  static const _side = 8.0;

  /// How close a press has to be to a mark to go exactly there.
  static const _near = 5.0;

  @override
  Widget build(BuildContext context) {
    final keys = useFocusNode(debugLabel: "Film");
    final focused = useListenableSelector(keys, () => keys.hasPrimaryFocus);
    final marks = reel.marks;
    return Semantics(
      slider: true,
      label: "Moment of the story",
      value: FilmBar._time(reel.frame),
      child: Focus(
        focusNode: keys,
        onKeyEvent: (_, event) {
          if (event.logicalKey != LogicalKeyboardKey.space ||
              event is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          reel.plays ? reel.pause() : reel.play();
          return KeyEventResult.handled;
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth - _side * 2;
            double placeOf(int frame) =>
                _side + wide * frame / max(1, reel.length);
            int frameAt(double x) => ((x - _side) / wide * reel.length).round();
            void press(double x) {
              keys.requestFocus();
              final mark = marks
                  .where((mark) => (placeOf(mark.frame) - x).abs() <= _near)
                  .firstOrNull;
              reel.goTo(mark?.frame ?? frameAt(x));
            }

            return MouseRegion(
              cursor: SystemMouseCursors.click,
              // Without waiting for what else a press could become.
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (down) {
                  reel.held = true;
                  press(down.localPosition.dx);
                },
                onPointerMove: (move) =>
                    reel.goTo(frameAt(move.localPosition.dx)),
                onPointerUp: (_) => reel.held = false,
                onPointerCancel: (_) => reel.held = false,
                child: CustomPaint(
                  size: Size(constraints.maxWidth, _high),
                  painter: _LinePainter(
                    at: placeOf(reel.frame),
                    marks: [for (final mark in marks) placeOf(mark.frame)],
                    line: context.colors.contentSecondary.withValues(
                      alpha: 0.28,
                    ),
                    done: context.colors.contentPrimary,
                    ring: focused ? context.colors.focusRing : null,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter({
    required this.at,
    required this.marks,
    required this.line,
    required this.done,
    required this.ring,
  });

  final double at;
  final List<double> marks;
  final Color line;
  final Color done;
  final Color? ring;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    void bar(double from, double to, double high, Color color) =>
        canvas.drawRRect(
          RRect.fromLTRBR(
            from,
            middle - high / 2,
            to,
            middle + high / 2,
            Radius.circular(min(high, to - from) / 2),
          ),
          Paint()..color = color,
        );
    bar(_Line._side, size.width - _Line._side, 4, line);
    if (at > _Line._side) bar(_Line._side, at, 4, done);
    for (final mark in marks) {
      bar(mark - 1, mark + 1, 14, mark <= at ? done : line);
    }
    final knob = Offset(at, middle);
    canvas.drawCircle(knob, 7, Paint()..color = done);
    if (ring case final ring?) {
      canvas.drawCircle(
        knob,
        10,
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.at != at ||
      !listEquals(old.marks, marks) ||
      old.line != line ||
      old.done != done ||
      old.ring != ring;
}
