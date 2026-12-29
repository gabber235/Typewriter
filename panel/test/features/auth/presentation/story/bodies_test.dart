import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/features/auth/presentation/story/story.dart";
import "package:typewriter_panel/typewriter_panel.dart" hide Box;

/// Who may be in what, by their places in the things of a scene.
const _meant = {
  // For Bo there is no picnic, so he stands right in the table and the cake.
  "Ankle deep": {(11, 1), (11, 2)},
};

const _tales = [LittlestGatekeeper(), AnkleDeep(), TheBigOne(), OneMoreBlock()];

void main() {
  for (final tale in _tales) {
    testWidgets("nobody jumps from pose to pose in ${tale.name}", (
      tester,
    ) async {
      final pixels = (await tester.runAsync(Pixels.painted))!;
      final scene = tale.scene(pixels);
      final faults = <String, double>{};
      for (var chosen = 0; chosen < 2; chosen++) {
        var before = <(int, String), Spot>{};
        for (var at = 0.0; at < tale.ends; at += 1 / 60) {
          scene.play(Take(at: at, life: at, chosen: chosen));
          final now = {
            for (final (index, thing) in scene.things.indexed)
              if (thing is Actor && thing.shown)
                for (final (part, joint, py) in [
                  if (thing.head.shown) ("head", thing.head, 8.0),
                  if (thing.leftLeg.shown) ("foot", thing.leftLeg, -12.0),
                  if (thing.leftArm.shown) ("left hand", thing.leftArm, -10.0),
                  if (thing.rightArm.shown)
                    ("right hand", thing.rightArm, -10.0),
                ])
                  (index, part): thing.on(joint, 0, py),
          };
          for (final MapEntry(key: (index, part), value: spot) in now.entries) {
            final was = before[(index, part)];
            if (was == null) continue;
            final far = _far(was, spot);
            // The fastest swing of an arm goes ten in a sixtieth of a second.
            if (far < 12) continue;
            faults["$chosen: $part of $index at ${at.toStringAsFixed(2)}"] =
                far;
          }
          before = now;
        }
      }
      expect(faults, isEmpty);
    });

    testWidgets("nobody is inside of anything in ${tale.name}", (tester) async {
      final pixels = (await tester.runAsync(Pixels.painted))!;
      final scene = tale.scene(pixels);
      final faults = <String, (double, double, double)>{};
      for (var chosen = 0; chosen < 2; chosen++) {
        for (var at = 0.0; at < tale.ends; at += 1 / 15) {
          scene.play(Take(at: at, life: at, chosen: chosen));
          final solids = [
            for (final (index, thing) in scene.things.indexed)
              if (thing.shown && thing.round > 0)
                (index, thing, _Solid.of(thing)),
          ];
          for (final (i, who, body) in solids) {
            if (who is! Actor) continue;
            for (final (j, other, solid) in solids) {
              if (i == j || other is Actor && j < i) continue;
              if (_meant[tale.name]?.contains((i, j)) ?? false) continue;
              var most = 0.0;
              for (final a in body) {
                for (final b in solid) {
                  most = max(most, a.into(b));
                }
              }
              if (most < 1.6) continue;
              final key = "$chosen: $i in $j";
              final (from, _, deep) = faults[key] ?? (at, at, 0.0);
              faults[key] = (from, at, max(deep, most));
            }
          }
        }
      }
      expect(faults, isEmpty);
    });
  }

  testWidgets("the miner stays inside the walls and the floor of the cart", (
    tester,
  ) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = GateScene(pixels);
    final faults = <String, (double, double, double)>{};
    var inside = 0;
    for (var chosen = 0; chosen < 2; chosen++) {
      for (var at = 0.0; at < const LittlestGatekeeper().ends; at += 1 / 60) {
        scene.play(Take(at: at, life: at, chosen: chosen));
        final who = scene.player;
        final cart = scene.cart.place;
        final iron = _Solid.of(scene.cart);
        void fault(String what, double deep) {
          final key = "$chosen: $what";
          final (from, _, most) = faults[key] ?? (at, at, 0.0);
          faults[key] = (from, at, max(deep, most));
        }

        // Where a point is in the cart: along its axes, in pixels.
        final zero = cart(0, 0, 0);
        double along(Spot spot, Spot axis) =>
            _Solid._dot(_Solid._less(spot, zero), _Solid._less(axis, zero)) *
            16;
        final (across, up, long) = (
          cart(1, 0, 0),
          cart(0, 1, 0),
          cart(0, 0, 1),
        );
        for (final (part, joint) in [
          ("head", who.head),
          ("body", who.body),
          ("left arm", who.leftArm),
          ("right arm", who.rightArm),
          ("left leg", who.leftLeg),
          ("right leg", who.rightLeg),
        ]) {
          final place = who.whole.find(joint, who.place)!;
          expect(joint.shown, isTrue, reason: "$part at $at");
          for (final box in joint.boxes) {
            expect(box.shown, isTrue, reason: "$part at $at");
            final solid = _Solid(box, place);
            for (final wall in iron) {
              final deep = solid.into(wall);
              if (deep >= 1) fault("$part in the iron", deep);
            }
            for (final corner in solid._corners) {
              final x = along(corner, across).abs();
              final y = along(corner, up);
              final z = along(corner, long).abs();
              // Right over the floor, or right under it.
              if (x > 6 || z > 8 || y > 12) continue;
              inside++;
              if (y < 3) fault("$part under the floor", 4 - y);
            }
          }
        }
      }
    }
    expect(inside, greaterThan(1000), reason: "nobody was in the cart");
    expect(faults, isEmpty);
  });

  testWidgets("nothing of the miner is painted over the cart they are in", (
    tester,
  ) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = GateScene(pixels);
    final easel = Easel(pixels);
    const size = Size(480, 300);
    Future<ByteData> draw(List<Thing> things, Take take) async {
      final recorder = PictureRecorder();
      final only = _Only(scene, things);
      easel.draw(
        Canvas(recorder),
        size,
        stage: Offset.zero & size,
        inside: Offset.zero & size,
        scene: only,
        take: take,
        page: Colors.black,
      );
      final picture = recorder.endRecording();
      final image = picture.toImageSync(480, 300);
      final bytes = await image.toByteData();
      image.dispose();
      picture.dispose();
      return bytes!;
    }

    final faults = <String, int>{};
    var compared = 0;
    await tester.runAsync(() async {
      for (var chosen = 0; chosen < 2; chosen++) {
        for (
          var at = LittlestGatekeeper.scare;
          at < const LittlestGatekeeper().ends;
          at += 1 / 15
        ) {
          final take = Take(at: at, life: at, chosen: chosen);
          final both = await draw([scene.player, scene.cart], take);
          final alone = await draw([scene.cart], take);
          final lens = easel.lens;
          final cart = _Solid.of(scene.cart);
          final who = _Solid.of(scene.player, items: true);
          var wrong = 0;
          for (var y = 1; y < 300; y += 3) {
            for (var x = 1; x < 480; x += 3) {
              final pixel = (y * 480 + x) * 4;
              if (both.getUint32(pixel) == alone.getUint32(pixel)) continue;
              compared++;
              // Its edges may be off by less than a pixel.
              if ([
                for (final (dx, dy) in const [
                  (-1, -1),
                  (1, -1),
                  (-1, 1),
                  (1, 1),
                ])
                  _Ray(lens, Offset(x + 0.5 + dx, y + 0.5 + dy)),
              ].every((ray) => ray.meets(cart) + 0.03 < ray.meets(who))) {
                wrong++;
              }
            }
          }
          if (wrong > 0) faults["$chosen at ${at.toStringAsFixed(2)}"] = wrong;
        }
      }
    });
    expect(compared, greaterThan(1000));
    expect(faults, isEmpty);
  });

  testWidgets("the table lets Bo through before Bo is in it", (tester) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = MeadowScene(pixels);
    final solid = <String>[];
    var through = 0;
    for (var chosen = 0; chosen < 2; chosen++) {
      for (var at = 0.0; at < const AnkleDeep().ends; at += 1 / 60) {
        scene.play(Take(at: at, life: at, chosen: chosen));
        if (!scene.bo.shown) continue;
        final table = [
          for (final thing in scene.table)
            if (thing.shown) ..._Solid.of(thing),
        ];
        final touches = _Solid.of(scene.bo)
            .any((part) => table.any((it) => part.into(it) > 0));
        if (!touches) continue;
        through++;
        if (MeadowScene.shimmersAt(at) < 1) solid.add(at.toStringAsFixed(2));
      }
    }
    expect(through, greaterThan(100));
    expect(solid, isEmpty);
  });

  testWidgets("who is in a bed lies on it and not in it", (tester) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = HillScene(pixels);
    final faults = <String, (double, double, double)>{};
    for (var chosen = 0; chosen < 2; chosen++) {
      for (var at = 0.0; at < const OneMoreBlock().ends; at += 1 / 15) {
        scene.play(Take(at: at, life: at, chosen: chosen));
        for (final (name, who, bed) in [
          ("toby", scene.toby, scene.hisBed),
          ("nora", scene.nora, scene.herBed),
        ]) {
          final mattress = _Solid(
            bed.mattress.boxes.first,
            bed.whole.find(bed.mattress, bed.place)!,
          );
          var most = 0.0;
          for (final part in _Solid.of(who)) {
            most = max(most, part.into(mattress));
          }
          if (most < 1.6) continue;
          final key = "$chosen: $name";
          final (from, _, deep) = faults[key] ?? (at, at, 0.0);
          faults[key] = (from, at, max(deep, most));
        }
      }
    }
    expect(faults, isEmpty);
  });

  testWidgets("reeds make way for who looks, and never touch the lens", (
    tester,
  ) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = LakeScene(pixels);
    final faults = <String, double>{};
    var bent = 0.0;
    for (var at = TheBigOne.races; at < TheBigOne.asks; at += 1 / 60) {
      scene.play(Take(at: at, life: at, chosen: 0));
      final eye = scene.shot.eye;
      for (final (i, reed) in scene.things.whereType<Reed>().indexed) {
        bent = max(bent, reed.whole.joints.last.nod);
        for (final joint in reed.whole.joints) {
          final long = joint.joints.first.boxes.first.high;
          for (var up = 0.0; up <= long; up += 2) {
            final near = _far(reed.on(joint, 0, up), eye);
            if (near > 8) continue;
            faults["$i at ${at.toStringAsFixed(2)}"] = near;
          }
        }
      }
    }
    expect(bent, greaterThan(1), reason: "nothing pushed them");
    expect(faults, isEmpty);
  });

  testWidgets("no reed that stands goes through another one", (tester) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = LakeScene(pixels);
    final faults = <String, (double, double, double)>{};
    for (final (from, until) in [
      (TheBigOne.races, TheBigOne.parts - 0.3),
      // While we go through them they run into each other, as they do.
      (TheBigOne.parts + 2.6, TheBigOne.heaves[1]),
    ]) {
      for (var at = from; at < until; at += 1 / 30) {
        scene.play(Take(at: at, life: at, chosen: 0));
        final reeds = [
          for (final reed in scene.things.whereType<Reed>())
            (reed, _Solid.of(reed, items: true)),
        ];
        for (final (i, (reed, parts)) in reeds.indexed) {
          for (final (j, (other, others)) in reeds.indexed) {
            if (j <= i || _far(reed.root, other.root) > 40) continue;
            var most = 0.0;
            for (final a in parts) {
              for (final b in others) {
                most = max(most, a.into(b));
              }
            }
            if (most < 0.5) continue;
            final key = "$i through $j";
            final (from, _, deep) = faults[key] ?? (at, at, 0.0);
            faults[key] = (from, at, max(deep, most));
          }
        }
      }
    }
    expect(faults, isEmpty);
  });

  testWidgets("who is reeled in swims along the reeds, not through them", (
    tester,
  ) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = LakeScene(pixels);
    final faults = <String, double>{};
    for (var chosen = 0; chosen < 2; chosen++) {
      final actor = (chosen == 0 ? scene.rival : scene.you).actor;
      // Arms that flail may brush them.
      final arms = <Box>{};
      for (final arm in [actor.leftArm, actor.rightArm]) {
        arm.visit(actor.place, (box, _) => arms.add(box));
      }
      // Before this the line still mows them down.
      for (var at = TheBigOne.heaves[2]; at < TheBigOne.flies; at += 1 / 30) {
        scene.play(Take(at: at, life: at, chosen: chosen));
        final body = <_Solid>[];
        actor.whole.visit(actor.place, (box, place) {
          if (!box.item && !arms.contains(box)) body.add(_Solid(box, place));
        });
        for (final (i, reed) in scene.things.whereType<Reed>().indexed) {
          if (!reed.shown) continue;
          for (final part in _Solid.of(reed, items: true)) {
            for (final solid in body) {
              final deep = solid.into(part);
              if (deep < 1.6) continue;
              faults["$chosen: reed $i at ${at.toStringAsFixed(2)}"] = deep;
            }
          }
        }
      }
    }
    expect(faults, isEmpty);
  });

  testWidgets("the pickaxe strikes the emerald of the gate", (tester) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = GateScene(pixels)
      ..play(
        const Take(
          at: LittlestGatekeeper.strike,
          life: LittlestGatekeeper.strike,
          chosen: 0,
        ),
      );
    // The lower point of the iron, on the drawing of it.
    final tip = scene.player.on(scene.miner.pickaxe, 9.5, 1.5);
    expect(tip.x, inInclusiveRange(-1, 1));
    expect(tip.y, inInclusiveRange(1, 3));
    expect(tip.z, closeTo(-0.14, 0.06));
  });

  testWidgets("the dirt for the path stays clear of the legs", (tester) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = MeadowScene(pixels);
    final you = scene.you;
    final faults = <String, double>{};
    var carried = 0;
    for (var at = 0.0; at < const AnkleDeep().ends; at += 1 / 60) {
      scene.play(Take(at: at, life: at, chosen: 0));
      if (!you.dirt.shown) continue;
      carried++;
      _Solid of(Joint joint) => _Solid(
        joint.boxes.first,
        you.actor.whole.find(joint, you.actor.place)!,
      );
      final dirt = of(you.dirt);
      for (final leg in [you.actor.leftLeg, you.actor.rightLeg]) {
        final deep = dirt.into(of(leg));
        if (deep > 1) faults["at ${at.toStringAsFixed(2)}"] = deep;
      }
    }
    expect(carried, greaterThan(0));
    expect(faults, isEmpty);
  });

  testWidgets("the lines begin at the rods and both hands stay on them", (
    tester,
  ) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = LakeScene(pixels);

    for (var at = 1.0; at < TheBigOne.flies; at += 1 / 15) {
      for (var chosen = 0; chosen < 2; chosen++) {
        scene.play(Take(at: at, life: at, chosen: chosen));
        for (final (index, fisher, line) in [
          (0, scene.you, scene.yourLine),
          (1, scene.rival, scene.hisLine),
        ]) {
          // Who loses is torn off their rod.
          if (at > TheBigOne.chosen && index != chosen) continue;
          final reason = "fisher $index at ${at.toStringAsFixed(2)}";
          final hand = fisher.actor.hand(fisher.actor.leftArm);
          // Half an arm and half a rod are three.
          expect(_far(hand, fisher.grip), lessThan(3.5), reason: reason);
          if (!line.shown) continue;
          final begins = line.on(line.whole.joints.first);
          expect(_far(begins, fisher.tip), lessThan(1), reason: reason);
        }
      }
    }
  });

  testWidgets("a line stays at the end of its rod, also of one that falls", (
    tester,
  ) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = LakeScene(pixels);
    final faults = <String, double>{};
    var held = 0;
    var fallen = 0;
    for (var chosen = 0; chosen < 2; chosen++) {
      for (var at = 0.0; at < TheBigOne.flies + 0.4; at += 1 / 60) {
        scene.play(Take(at: at, life: at, chosen: chosen));
        // Where the thin end of every rod is drawn, in a hand or falling.
        final drawn = <Spot>[];
        for (final thing in scene.things) {
          if (!thing.shown) continue;
          thing.whole.visit(thing.place, (box, place) {
            if (box.wide == 0.7 && box.high == 8) drawn.add(place(0, 0.5, 0));
          });
        }
        for (final (index, line) in [scene.yourLine, scene.hisLine].indexed) {
          final loses = at >= TheBigOne.chosen && index != chosen;
          final falls = loses && at > TheBigOne.heaves[1] + 0.05;
          final last = line.whole.joints.last;
          final end = loses
              ? line.on(last, 0, last.boxes.first.high)
              : line.on(line.whole.joints.first);
          if (drawn.isEmpty) continue;
          final tip = drawn.reduce(
            (a, b) => _far(a, end) < _far(b, end) ? a : b,
          );
          // Once it is under the water it lets go.
          if (falls && end.y < LakeScene.level) continue;
          if (falls && drawn.length < 2) continue;
          final name = "$chosen: line $index at ${at.toStringAsFixed(2)}";
          if (line.shown) {
            falls ? fallen++ : held++;
            if (_far(tip, end) > 1) faults[name] = _far(tip, end);
          }
        }
      }
    }
    expect(held, greaterThan(2000));
    expect(fallen, greaterThan(20));
    expect(faults, isEmpty);
  });
}

/// Only some things of a scene, and nothing of its set.
class _Only extends Scene {
  _Only(this._whole, this.things) : super(_whole.pixels);

  final Scene _whole;

  @override
  final List<Thing> things;

  @override
  Tale get tale => _whole.tale;

  @override
  Blocks get blocks => _whole.blocks;

  @override
  void play(Take take) {
    _whole.play(take);
    shot = _whole.shot;
    light = _whole.light;
  }

  @override
  void paint(Easel easel, Take take) => easel.players(things);
}

/// What is seen at one point of a picture.
class _Ray {
  _Ray(Lens lens, Offset at) : _eye = lens.shot.eye {
    double part(double Function(double, double, double) of, int axis) => of(
      _eye.x + (axis == 0 ? 1 : 0),
      _eye.y + (axis == 1 ? 1 : 0),
      _eye.z + (axis == 2 ? 1 : 0),
    );
    final right = (at.dx - lens.middle.dx) / lens.zoom;
    final up = (lens.middle.dy - at.dy) / lens.zoom;
    double way(int axis) =>
        part(lens.away, axis) +
        part(lens.right, axis) * right +
        part(lens.up, axis) * up;
    _way = Spot(x: way(0), y: way(1), z: way(2));
  }

  final Spot _eye;
  late final Spot _way;

  /// How far away the first of [solids] is, or infinity.
  double meets(List<_Solid> solids) {
    var first = double.infinity;
    for (final solid in solids) {
      var (near, far) = (0.0, double.infinity);
      for (final axis in solid._axes) {
        final (low, high) = solid._along(axis);
        final from = _Solid._dot(_eye, axis);
        final goes = _Solid._dot(_way, axis);
        if (goes.abs() < 1e-9) {
          if (from < low || from > high) far = -1;
          continue;
        }
        final a = (low - from) / goes;
        final b = (high - from) / goes;
        near = max(near, min(a, b));
        far = min(far, max(a, b));
      }
      if (near <= far) first = min(first, near);
    }
    return first;
  }
}

/// How far two places are apart, in sixteenths of a block.
double _far(Spot a, Spot b) {
  final way = _Solid._less(a, b);
  return sqrt(_Solid._dot(way, way)) * 16;
}

/// A box in the world as its eight corners.
class _Solid {
  _Solid(Box box, Place place)
    : _corners = [
        for (var i = 0; i < 8; i++)
          place(
            (box.x + (i.isEven ? -0.5 : 0.5) * box.wide) / 16,
            (box.y + (i & 2 == 0 ? 0 : 1) * box.high) / 16,
            (box.z + (i & 4 == 0 ? -0.5 : 0.5) * box.deep) / 16,
          ),
      ];

  static List<_Solid> of(Thing thing, {bool items = false}) {
    final solids = <_Solid>[];
    thing.whole.visit(thing.place, (box, place) {
      if (items || !box.item) solids.add(_Solid(box, place));
    });
    return solids;
  }

  final List<Spot> _corners;

  late final List<Spot> _axes = () {
    final across = _less(_corners[1], _corners.first);
    final up = _less(_corners[2], _corners.first);
    final back = _less(_corners[4], _corners.first);
    // What is flat still has a way it looks.
    return [
      across,
      up,
      if (_dot(back, back) == 0) _cross(across, up) else back,
    ];
  }();

  /// How far it is in another one, in sixteenths of a block.
  double into(_Solid other) {
    var least = double.infinity;
    final axes = [
      ..._axes,
      ...other._axes,
      for (final a in _axes)
        for (final b in other._axes) _cross(a, b),
    ];
    for (final axis in axes) {
      final long = sqrt(_dot(axis, axis));
      if (long < 1e-4) continue;
      final (low, high) = _along(axis);
      final (otherLow, otherHigh) = other._along(axis);
      // What is flat sticks through as far as the shortest way out of it.
      final flat = high - low < 1e-6 || otherHigh - otherLow < 1e-6;
      final both =
          (flat
              ? min(high - otherLow, otherHigh - low)
              : min(high, otherHigh) - max(low, otherLow)) /
          long;
      if (both <= 0) return 0;
      least = min(least, both);
    }
    return least * 16;
  }

  (double, double) _along(Spot axis) {
    var low = double.infinity;
    var high = double.negativeInfinity;
    for (final corner in _corners) {
      final at = _dot(corner, axis);
      low = min(low, at);
      high = max(high, at);
    }
    return (low, high);
  }

  static double _dot(Spot a, Spot b) => a.x * b.x + a.y * b.y + a.z * b.z;
  static Spot _less(Spot a, Spot b) =>
      Spot(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z);
  static Spot _cross(Spot a, Spot b) => Spot(
    x: a.y * b.z - a.z * b.y,
    y: a.z * b.x - a.x * b.z,
    z: a.x * b.y - a.y * b.x,
  );
}
