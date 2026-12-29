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

  testWidgets("the miner fits in the cart with everything they have", (
    tester,
  ) async {
    final pixels = (await tester.runAsync(Pixels.painted))!;
    final scene = GateScene(pixels);
    final faults = <String, (double, double, double)>{};
    for (var at = 0.0; at < const LittlestGatekeeper().ends; at += 1 / 60) {
      scene.play(Take(at: at, life: at, chosen: 0));
      final who = scene.player;
      final cart = _Solid.of(scene.cart);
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
          var most = 0.0;
          for (final iron in cart) {
            most = max(most, solid.into(iron));
          }
          if (most < 1) continue;
          final (from, _, deep) = faults[part] ?? (at, at, 0.0);
          faults[part] = (from, at, max(deep, most));
        }
      }
    }
    expect(faults, isEmpty);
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
