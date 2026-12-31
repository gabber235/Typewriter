import "dart:ui" as ui;

import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/pump_panel.dart";
import "package:typewriter_testkit/src/core/stage.dart";
import "package:typewriter_testkit/src/support/ui/reduced_motion.dart";
import "package:typewriter_testkit/src/traits/selectables/selected.dart";

/// What a person saw while something arrived, one picture for every frame.
final class ArrivalFilm {
  ArrivalFilm._(this._pictures, this._size);

  final List<ByteData> _pictures;
  final Size _size;

  static const frame = Duration(milliseconds: 16);

  /// How many frames it shows, the first one from before the arrival.
  int get length => _pictures.length;

  /// How different the color at [place] is in two frames, from 0 to 255.
  int _change(int frame, int other, Offset place) {
    final at = (place.dy.floor() * _size.width.ceil() + place.dx.floor()) * 4;
    return [
      for (var channel = 0; channel < 3; channel++)
        (_pictures[frame].getUint8(at + channel) -
                _pictures[other].getUint8(at + channel))
            .abs(),
    ].max;
  }

  /// Whether anything clearly shows at [place] that was not there before.
  bool shows(int frame, Offset place, {int least = 40}) =>
      _change(frame, 0, place) > least;

  /// The color at [place], from the darkest 0 to the lightest 255.
  int lightAt(int frame, Offset place) {
    final at = (place.dy.floor() * _size.width.ceil() + place.dx.floor()) * 4;
    return [
          for (var channel = 0; channel < 3; channel++)
            _pictures[frame].getUint8(at + channel),
        ].sum ~/
        3;
  }

  /// The first frame with something at [place].
  int firstAt(Offset place) => [
    for (var frame = 0; frame < length; frame++)
      if (shows(frame, place)) frame,
  ].first;

  /// The first frame from which [area] looks as it does in the end.
  int restsAt(Rect area) {
    var frame = length - 1;
    bool same(int frame) {
      for (var y = area.top; y < area.bottom; y += 2) {
        for (var x = area.left; x < area.right; x += 2) {
          if (_change(frame, length - 1, Offset(x, y)) > 12) return false;
        }
      }
      return true;
    }

    while (frame > 0 && same(frame - 1)) {
      frame--;
    }
    return frame;
  }

  /// How many pixels of [area] show at least a trace of something in [frame].
  int amountIn(int frame, Rect area) {
    var amount = 0;
    for (var y = area.top; y < area.bottom; y++) {
      for (var x = area.left; x < area.right; x++) {
        if (shows(frame, Offset(x, y), least: 14)) amount++;
      }
    }
    return amount;
  }
}

/// Films something that arrives.
extension FilmArrival on WidgetTester {
  /// Brings [child] in on a page that already stands, and films it until
  /// nothing moves, with reduced motion while it is [still]. The
  /// [selection] is made before it comes, as a search does. [during] acts
  /// before the frame it is given.
  Future<ArrivalFilm> filmArrival(
    Widget child, {
    bool still = false,
    Set<SelectableIdentifier> selection = const {},
    Future<void> Function(int frame)? during,
  }) async {
    final there = ValueNotifier(false);
    final page = FirstLight(child: child);
    addTearDown(there.dispose);
    await pumpPanel(
      [if (selection.isNotEmpty) selected(selection.toList())],
      at: PanelLocation.component(
        ValueListenableBuilder(
          valueListenable: there,
          builder: (context, there, _) => !there
              ? const SizedBox.shrink()
              : still
              ? ReducedMotion(child: page)
              : page,
        ),
      ),
      motion: !still,
    );
    await pumpAndSettle();
    return filmChange(() => there.value = true, during: during);
  }

  /// Films what [change] sets off until nothing moves. [during] acts before the
  /// frame it is given.
  Future<ArrivalFilm> filmChange(
    VoidCallback change, {
    Future<void> Function(int frame)? during,
  }) async {
    final size = view.physicalSize / view.devicePixelRatio;
    final pictures = <ByteData>[];
    Future<void> take() => runAsync(() async {
      final layer = binding.renderViews.single.debugLayer! as OffsetLayer;
      final image = await layer.toImage(Offset.zero & size);
      pictures.add(
        (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!,
      );
      image.dispose();
    });
    await take();
    change();
    await pump();
    do {
      await during?.call(pictures.length);
      await pump(ArrivalFilm.frame);
      await take();
    } while (hasRunningAnimations && pictures.length < 120);
    return ArrivalFilm._(pictures, size);
  }
}
