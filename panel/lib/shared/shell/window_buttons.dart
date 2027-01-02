import "package:typewriter_panel/typewriter_panel.dart";

/// What a window without a title bar of its own needs around [child]: room at
/// the top to move it by, and its buttons. Every screen goes inside one, those
/// of the startup too.
class WindowFrame extends StatelessWidget {
  const WindowFrame({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      WindowBarRegion(child: WindowButtons(child: child));
}

/// Draws the buttons of the window over the top of [child], in a system that
/// leaves them to the panel.
///
/// The keyboard never stops at them, as it has the keys of the system for that.
class WindowButtons extends ConsumerWidget {
  const WindowButtons({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controls = ref.watch(windowBarProvider);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        if (controls != null) ...[
          Positioned(
            top: 0,
            left: 0,
            child: _Side(
              controls: controls,
              buttons: controls.left,
              edge: EdgeInsets.only(left: controls.look.edge),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: _Side(
              controls: controls,
              buttons: controls.right,
              edge: EdgeInsets.only(right: controls.look.edge),
            ),
          ),
        ],
      ],
    );
  }
}

class _Side extends ConsumerWidget {
  const _Side({
    required this.controls,
    required this.buttons,
    required this.edge,
  });

  final WindowControls controls;
  final List<WindowButton> buttons;
  final EdgeInsets edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (buttons.isEmpty) return const SizedBox.shrink();
    // A click on the frame of a window leaves the focus in its field.
    return TextFieldTapRegion(
      child: Padding(
        padding: edge,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final button in buttons)
              _Button(
                key: ValueKey(button),
                button: button,
                controls: controls,
                onPressed: () =>
                    ref.read(windowBarProvider.notifier).press(button),
              ),
          ],
        ),
      ),
    );
  }
}

class _Button extends HookWidget {
  const _Button({
    required this.button,
    required this.controls,
    required this.onPressed,
    super.key,
  });

  final WindowButton button;
  final WindowControls controls;
  final VoidCallback onPressed;

  /// The red every window of Windows closes with.
  static const _closing = Color(0xFFC42B1C);

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final down = useState(false);
    final square = controls.look == WindowButtonLook.square;
    final name = switch (button) {
      WindowButton.minimize => "Minimize",
      WindowButton.maximize => controls.maximized ? "Restore" : "Maximize",
      WindowButton.close => "Close",
    };
    final ink = context.colors.contentPrimary;
    final closing =
        square && button == WindowButton.close && (hovered.value || down.value);
    final fill = closing
        ? _closing.withValues(alpha: down.value ? 0.9 : 1)
        : ink.withValues(
            alpha: down.value
                ? 0.2
                : hovered.value
                ? 0.12
                : square
                ? 0
                : 0.07,
          );
    final glyph = CustomPaint(
      size: const Size.square(10),
      painter: _Glyph(
        button: button,
        restores: controls.maximized,
        thickness: square ? 1 : 1.5,
        color: closing
            ? Colors.white
            : ink.withValues(
                alpha: controls.active || hovered.value ? 1 : 0.45,
              ),
      ),
    );
    return Tooltip(
      message: name,
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        label: name,
        onTap: onPressed,
        child: MouseRegion(
          onEnter: (_) => hovered.value = true,
          onExit: (_) => hovered.value = false,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTapDown: (_) => down.value = true,
            onTapUp: (_) => down.value = false,
            onTapCancel: () => down.value = false,
            onTap: onPressed,
            child: SizedBox(
              width: controls.look.width,
              height: WindowBar.height,
              child: square
                  ? ColoredBox(
                      color: fill,
                      child: Center(child: glyph),
                    )
                  : Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: fill,
                          shape: BoxShape.circle,
                        ),
                        child: SizedBox.square(
                          dimension: 24,
                          child: Center(child: glyph),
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

class _Glyph extends CustomPainter {
  const _Glyph({
    required this.button,
    required this.restores,
    required this.thickness,
    required this.color,
  });

  final WindowButton button;
  final bool restores;
  final double thickness;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..style = PaintingStyle.stroke;
    // A line lies in the middle of its points, so this keeps it in the glyph and
    // sharp.
    final box = (Offset.zero & size).deflate(thickness / 2);
    switch (button) {
      case WindowButton.minimize:
        final y = (size.height / 2).floorToDouble() + thickness / 2;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
      case WindowButton.maximize when restores:
        final front = Rect.fromLTRB(
          box.left,
          box.top + 2,
          box.right - 2,
          box.bottom,
        );
        canvas
          ..drawRect(front, pen)
          ..drawPath(
            Path()
              ..moveTo(box.left + 2, front.top)
              ..lineTo(box.left + 2, box.top)
              ..lineTo(box.right, box.top)
              ..lineTo(box.right, box.bottom - 2)
              ..lineTo(front.right, box.bottom - 2),
            pen,
          );
      case WindowButton.maximize:
        canvas.drawRect(box, pen);
      case WindowButton.close:
        canvas
          ..drawLine(box.topLeft, box.bottomRight, pen)
          ..drawLine(box.topRight, box.bottomLeft, pen);
    }
  }

  @override
  bool shouldRepaint(_Glyph old) =>
      button != old.button ||
      restores != old.restores ||
      thickness != old.thickness ||
      color != old.color;
}
