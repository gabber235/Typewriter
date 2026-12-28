part of "../story.dart";

/// What the player does.
extension _PlayerActs on Director {
  void _player(double t, double life, {required bool tower}) {
    final p = player;
    final at = playerAt;
    final breath = sin(life * 2.3);
    final afraid = during(t, Beats.recoil, Beats.recoil + 0.14, _out);
    final calm = during(t, Beats.boo - 0.5, Beats.boo + 0.5);

    p.whole
      ..y = 0
      ..x = 0
      ..turn = 0
      ..nod = 0
      ..roll = 0
      ..wide = 1
      ..high = 1
      ..deep = 1;
    p.pick
      ..shown = true
      ..nod = 0.8;
    p.leftLeg.shown = p.rightLeg.shown = true;
    p.body
      ..turn = 0
      ..roll = 0
      ..nod = 0;

    // The swing: down in the knees, up with the whole body, and it bounces.
    final windUp = along(t, const [
      (0, 0.75, _soft),
      (Beats.strike - 0.26, 1, _out),
      (Beats.strike, -0.1, _in),
      (Beats.strike + 0.12, 0.7, _out),
      (Beats.strike + 0.42, 0.42, _soft),
    ]);
    final leap = along(t, const [
      (0, 0, _soft),
      (Beats.strike - 0.3, -0.09, _out),
      (Beats.strike - 0.02, 0.42, _out),
      (Beats.strike + 0.24, 0, _in),
    ]);
    final knocked = during(t, Beats.strike, Beats.strike + 0.3, _out);
    // Turns around: first the eyes, then the head, then the rest.
    final headTurn = during(t, Beats.shadow + 0.12, Beats.recoil, _out);
    final bodyTurn = during(t, Beats.recoil - 0.04, Beats.recoil + 0.26, _over);
    final recoilHop = bump(t, Beats.recoil, Beats.recoil + 0.3) * 0.5;
    const toWall = pi - 0.62;
    const toPip = -1.02;
    final flees = during(t, Beats.recoil - 0.02, Beats.recoil + 0.28, _out);
    at
      ..x = Director._mix(
        Director._strikesFrom.x - 0.12 * knocked,
        Director.playerHome.x + 0.4,
        flees,
      )
      ..z = Director._mix(
        Director._strikesFrom.z + 0.3 * knocked,
        Director.playerHome.z + 0.4,
        flees,
      )
      ..y = max(0, leap) + recoilHop
      ..turn = toWall + (toPip + 2 * pi - toWall) * bodyTurn;
    p.head
      ..turn = 0.95 * headTurn * (1 - bodyTurn)
      ..nod =
          -0.34 * (1 - during(t, Beats.strike + 0.1, Beats.recoil)) -
          0.3 * headTurn * (1 - calm) +
          0.12 * calm
      ..roll = 0;
    p.whole
      ..high =
          1 +
          min(0, leap) * 1.4 +
          0.1 * bump(t, Beats.strike - 0.18, Beats.strike) -
          0.14 * bump(t, Beats.strike + 0.2, Beats.strike + 0.42) +
          0.16 * bump(t, Beats.recoil, Beats.recoil + 0.2) -
          0.16 * bump(t, Beats.recoil + 0.22, Beats.recoil + 0.44)
      ..wide = 1 - (p.whole.high - 1) * 0.5
      ..deep = 1 - (p.whole.high - 1) * 0.5;
    p.leftLeg.nod =
        -0.5 * max(0, leap) * 2 -
        0.3 * bump(t, Beats.recoil, Beats.recoil + 0.26);
    p.rightLeg.nod =
        0.6 * max(0, leap) * 2 +
        0.4 * bump(t, Beats.recoil, Beats.recoil + 0.26);
    // Scared: the pickaxe before the chest, shivering, then slowly down.
    final guard = afraid * (1 - calm);
    final shiver = sin(life * 46) * 0.035 * guard;
    final swing = -1.25 - windUp * 1.6;
    p.rightArm
      ..nod =
          Director._mix(
            swing,
            Director._mix(-1.25, -0.06 + breath * 0.03, calm),
            bodyTurn,
          ) +
          shiver
      ..roll = Director._mix(-0.12, Director._mix(-0.5, 0.1, calm), bodyTurn)
      ..turn = 0;
    p.pick.nod = Director._mix(
      0.95 - windUp * 0.4,
      Director._mix(0.5, 0.32, calm),
      bodyTurn,
    );
    p.leftArm
      ..nod =
          Director._mix(
            swing * 0.9,
            Director._mix(-1.5, 0.04 - breath * 0.03, calm),
            bodyTurn,
          ) -
          shiver
      ..roll = Director._mix(0.3, Director._mix(0.75, -0.1, calm), bodyTurn)
      ..turn = 0;
    p.body
      ..nod = Director._mix(
        0.1 - windUp * 0.18,
        -0.16 * guard + breath * 0.012,
        bodyTurn,
      )
      ..turn = 0;

    // Looks at Mum when she whispers, and at us before the answer.
    final toMum =
        during(t, Beats.whisper + 0.15, Beats.whisper + 0.4) *
        (1 - during(t, Beats.chosen, Beats.chosen + 0.25));
    final sly =
        during(t, Beats.asks - 0.5, Beats.asks - 0.1) *
        (1 - during(t, Beats.chosen + 0.4, Beats.scare));
    p.head.turn += toMum * (1.65 - sly * 0.75);
    at.turn += toMum * 0.5;
    p.head.roll = toMum * 0.1 * sin(life * 1.2);
    p.face
      ..look(
        Director._mix(headTurn * (1 - bodyTurn), 0, bodyTurn) +
            0.75 * toMum * (1 - sly) -
            sly * 0.2,
        -0.5 * calm * (1 - toMum),
        open: Director._blink(life, 0.3) * (1 + 0.42 * guard - 0.1 * calm),
        brow:
            guard * 0.8 +
            0.5 * bump(t, Beats.whisper + 0.4, Beats.whisper + 1.4),
        angry: guard * -0.35,
      )
      ..mouth(
        Director._mix(Director._mix(1.6, 2.4, guard), 2.8, max(calm, 0)),
        Director._mix(Director._mix(0.7, 2.2, guard), 0.65, calm) +
            0.5 * bump(t, Beats.boo - 0.3, Beats.boo + 0.5),
      );

    if (t >= Beats.scare) tower ? _climbs(t, life) : _dives(t, life);
    _wallShadow =
        during(t, Beats.shadow - 0.25, Beats.shadow + 0.25, _out) *
        (1 - during(t, Beats.opens, Beats.cutscene));
  }

  /// Plays along, and hides in the cart with the boots out.
  void _dives(double t, double life) {
    final p = player;
    final at = playerAt;
    final hop = during(t, Beats.escape, Beats.escape + 0.2, _out);
    // Up in the air with waving arms, and then over in one bow.
    const jumps = Beats.escape + 0.28;
    const lands = Beats.escape + 0.98;
    final fly = during(t, jumps, lands, Curves.linear);
    final over = during(t, jumps + 0.12, lands - 0.02, _soft);
    final crouch = bump(t, Beats.escape + 0.06, jumps + 0.04);
    final fromX = Director.playerHome.x + 0.4;
    final fromZ = Director.playerHome.z + 0.4;
    final kick = t > lands
        ? sin((t - lands) * 24) * 0.55 * (1 - during(t, lands, lands + 1.0))
        : 0.0;

    // Up again, with only the eyes over the edge.
    const up = Beats.ticks + 0.5;
    final peek = during(t, up, up + 0.5, _over);
    final inside = t > lands;
    // The boots go down before the hat comes up.
    at.y -= during(t, up - 0.3, up - 0.05, _in) * 0.8;
    final ride = _ride(t);
    _cartAlong = ride;
    final s = sin(Director._railTurn);
    final c = cos(Director._railTurn);
    final cx = Director.cartHome.x + s * ride;
    final cz = Director.cartHome.z + c * ride;
    // He turns around his middle, not around his feet.
    const way = 0.85;
    final nod = over * 3.05;
    final tall = 1 - 0.3 * during(t, lands - 0.12, lands + 0.06);
    final middle = 0.82 * tall;
    final bow = sin(nod) * middle;
    at
      ..x = Director._mix(fromX, cx, fly) - bow * sin(way)
      ..z = Director._mix(fromZ, cz, fly) - bow * cos(way)
      ..y =
          sin(fly * pi) * 1.0 +
          Director._mix(middle, 0.74, fly) -
          cos(nod) * middle +
          bump(t, Beats.escape, Beats.escape + 0.2) * 0.3
      ..turn = Director._mix(at.turn, way, hop);
    p.pick.shown = t < jumps;
    p.whole
      ..nod = nod
      ..high = tall - crouch * 0.24 + 0.16 * bump(t, jumps, lands - 0.12)
      ..wide = 1 + crouch * 0.12
      ..deep = 1 + crouch * 0.12;
    p.leftArm
      ..nod =
          Director._mix(-2.9, -2.6, over) +
          sin(t * 40) * 0.25 * (1 - over) * hop
      ..roll = -0.55 * (1 - over) - 0.2;
    p.rightArm
      ..nod =
          Director._mix(-2.9, -2.6, over) -
          sin(t * 40) * 0.25 * (1 - over) * hop
      ..roll = 0.55 * (1 - over) + 0.2;
    p.leftLeg.nod = Director._mix(0.5, 0.12, over) + kick;
    p.rightLeg.nod = Director._mix(-0.5, -0.12, over) - kick;
    p.head
      ..turn = 0
      ..nod = -0.2
      ..roll = 0;
    p.face
      ..look(-0.8, 0.2, open: 1.35, brow: 1)
      ..mouth(2.6, 2.8);
    if (inside && t > up - 0.05) {
      // Sits up in the cart: relaxed first, then in real fear.
      final fear = during(t, Beats.charge + 0.1, Beats.charge + 0.35, _out);
      final watch = during(t, Beats.flaps + 0.6, Beats.mounts + 0.4);
      final bob = sin(life * 2.1) * 0.35;
      at
        ..x = cx - s * 0.12
        ..z = cz - c * 0.12
        ..y = 0.3
        ..turn = Director._mix(-0.75, -0.55, watch);
      p.whole
        ..nod = 0
        ..y = Director._mix(-11, -1.6, peek) + bob + fear * 1.5
        ..high = 1 + 0.08 * bump(t, up, up + 0.4)
        ..wide = 1
        ..deep = 1;
      p.leftLeg.shown = p.rightLeg.shown = false;
      final wave = bump(t, up + 0.7, up + 1.7);
      p.leftArm
        ..nod = -1.2
        ..roll = -0.1;
      p.rightArm
        ..nod = Director._mix(-1.2, -2.8, wave)
        ..roll = Director._mix(0.1, 0.45 + 0.25 * sin(t * 13), wave);
      p.head
        ..turn =
            Director._mix(0.05 + 0.1 * sin(life * 0.8), -0.5, max(watch, 0)) +
            fear * 0.2
        ..nod = 0.05 - fear * 0.1
        ..roll = wave * 0.14;
      p.face
        ..look(
          -0.3 - watch * 0.4,
          0,
          open:
              Director._blink(life, 0.3) *
              (1 - 0.1 * wave + watch * 0.3 + fear * 0.25),
          brow: watch * 0.9 + fear * 0.4,
          angry: -0.3 * fear,
        )
        ..mouth(
          Director._mix(Director._mix(3.4, 1.4, watch), 3.2, fear),
          Director._mix(Director._mix(0.8, 1.2, watch), 2.8, fear),
        );
    }
  }

  /// The cart rolls away, first slowly.
  double _ride(double t) =>
      0.12 * bump(t, Beats.escape + 0.9, Beats.escape + 1.3) +
      6.5 * during(t, Beats.charge + 0.45, Beats.charge + 1.9, _in);

  /// Builds straight up, and has a seat there.
  void _climbs(double t, double life) {
    final p = player;
    final at = playerAt;
    final hop = during(t, Beats.escape - 0.1, Beats.escape + 0.2, _jump);
    var high = 0.0;
    var air = 0.0;
    for (var i = 0; i < 5; i++) {
      final from = Director._placesDirt(i) - 0.16;
      high += 0.875 * during(t, from, from + 0.16, _out);
      air += bump(t, from, from + 0.3);
    }
    final watch = during(t, Beats.flaps + 0.6, Beats.mounts + 0.4);
    final fear = during(t, Beats.charge + 0.05, Beats.charge + 0.25, _out);
    final sits = during(t, Beats.ticks + 0.1, Beats.ticks + 0.45) * (1 - fear);
    at
      ..x = Director._mix(
        Director.playerHome.x + 0.4,
        Director.towerHome.x,
        hop,
      )
      ..z = Director._mix(
        Director.playerHome.z + 0.4,
        Director.towerHome.z,
        hop,
      )
      ..y = high + air * 0.22 + sin(hop * pi) * 0.45 - sits * 0.36
      ..z = at.z + sits * 0.22
      ..turn = Director._mix(at.turn, Director._mix(-0.5, -0.15, watch), hop);
    p.pick.shown = false;
    p.whole
      ..high =
          1 + air * 0.12 - 0.1 * bump(t, Beats.ticks + 0.4, Beats.ticks + 0.6)
      ..wide = 1 - air * 0.06
      ..deep = 1 - air * 0.06;
    final panic = 1 - sits;
    final wild = sin(t * 38);
    final placing = min(1.0, air) * panic;
    final wave = bump(t, Beats.ticks + 0.9, Beats.ticks + 1.9);
    p.leftArm
      ..nod = Director._mix(-0.35, -2.7 + wild * 0.2, max(placing, fear)) * hop
      ..roll = -0.25 * sits + 0.5 * placing;
    p.rightArm
      ..nod =
          Director._mix(
            Director._mix(-0.35, -2.75, wave),
            -0.5 - wild * 0.2,
            max(placing, fear * 0.6),
          ) *
          hop
      ..roll = 0.25 * sits + 0.25 * sin(t * 13) * wave;
    p.leftLeg.nod = -1.45 * sits + sits * 0.4 * sin(life * 3.4) + 0.5 * placing;
    p.rightLeg.nod =
        -1.45 * sits - sits * 0.4 * sin(life * 3.4) - 0.5 * placing;
    p.body.nod = 0;
    p.head
      ..turn = 0.1 * sin(life * 0.8)
      ..nod = Director._mix(0.32 * watch + 0.16, 0.5, fear) + sits * 0.1
      ..roll = 0.1 * wave;
    p.face
      ..look(
        -0.4 * watch,
        -0.6,
        open: Director._mix(
          Director._blink(life, 0.3) * (1 + watch * 0.25),
          1.4,
          max(fear, 1 - during(t, Beats.ticks - 0.4, Beats.ticks)),
        ),
        brow: 0.5 * watch + fear,
        angry: -0.35 * panic,
      )
      ..mouth(
        Director._mix(2.4, 3.4, sits),
        Director._mix(2.6, 0.8 + watch * 0.7, sits),
      );
  }
}
