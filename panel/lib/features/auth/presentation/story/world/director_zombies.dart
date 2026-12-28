part of "director.dart";

/// What Pip, Mum and the chicken do.
extension _ZombiesAct on Director {
  // Pip.

  void _pip(double t, double life) {
    final p = pip;
    final at = pipAt;
    // Out from behind the crates, in seven small steps.
    final out = during(t, Beats.pipComes, Beats.boo - 0.25, Curves.easeInOut);
    final steps = out * 7;
    final walking = bump(
      t,
      Beats.pipComes - 0.1,
      Beats.boo - 0.1,
    ).clamp(0.0, 1.0);
    final to = atan2(
      Director._pipStands.x - Director._pipHides.x,
      Director._pipStands.z - Director._pipHides.z,
    );
    const toPlayer = 1.12;
    const away = -0.6;
    const toWall = 2.45;
    final setsOut = during(t, Beats.pipComes - 0.25, Beats.pipComes + 0.05);
    // Practises with his back to them.
    final practice =
        during(t, Beats.whisper + 0.5, Beats.whisper + 0.9) *
        (1 - during(t, Beats.scare - 0.45, Beats.scare - 0.1, _over));
    final rehearse = practice * max(0, sin(life * 3.1)) * 1.0;
    final scare = along(t, const [
      (Beats.scare - 0.3, 0, _soft),
      (Beats.scare - 0.06, -0.3, _out),
      (Beats.scare + 0.1, 1.15, _out),
      (Beats.scare + 0.3, 1, _soft),
      (Beats.scare + 1.5, 1, _soft),
      (Beats.scare + 1.9, 0, _soft),
    ]);
    // At first he cannot believe it. Then he jumps.
    final amazed =
        during(t, Beats.scare + 1.5, Beats.scare + 1.9) *
        (1 - during(t, Beats.ticks - 0.1, Beats.ticks));
    final joy =
        during(t, Beats.ticks - 0.05, Beats.ticks + 0.1, _out) *
        (1 - during(t, Beats.glows - 0.3, Beats.glows, _soft));
    final hop = sin((t - Beats.ticks) * 8.4).abs() * joy;
    final looksGate = during(t, Beats.glows + 0.1, Beats.glows + 0.5, _over);

    at
      ..x = Director._mix(Director._pipHides.x, Director._pipStands.x, out)
      ..z = Director._mix(Director._pipHides.z, Director._pipStands.z, out)
      ..y = hop * 0.62 + bump(t, Beats.scare - 0.06, Beats.scare + 0.26) * 0.36
      ..turn = Director._mix(
        Director._mix(
          Director._mix(toWall, to, setsOut),
          toPlayer,
          during(t, Beats.boo - 0.4, Beats.boo - 0.1),
        ),
        away,
        practice,
      );
    // Most of his joy is for us.
    at.turn = Director._mix(
      at.turn,
      0.55 + 0.45 * sin((t - Beats.ticks) * 4.2),
      joy,
    );
    at.turn = Director._mix(at.turn, 2.75, looksGate);

    p.whole
      ..high = 1
      ..wide = 1
      ..deep = 1
      ..roll = 0
      ..nod = 0;
    p.walk(steps, swing: 0.75 * walking);
    p.whole.roll = sin(steps * pi) * 0.13 * walking;
    final squash =
        0.2 * joy * (hop < 0.25 ? (0.25 - hop) * 4 : 0) +
        0.22 * bump(t, Beats.scare - 0.32, Beats.scare - 0.02);
    p.whole
      ..high =
          1 -
          squash +
          0.14 *
              scare.clamp(0, 1) *
              (1 - during(t, Beats.scare + 0.3, Beats.scare + 0.7)) +
          sin(life * 2.6) * 0.012
      ..wide = 1 + squash * 0.6
      ..deep = 1 + squash * 0.6;

    // The arms: claws up for the shadow, out while he walks, up for the scare.
    final claws = 1 - during(t, Beats.pipComes - 0.1, Beats.pipComes + 0.4);
    final armsUp = [claws, rehearse, max(0.0, scare), joy].reduce(max);
    final forward = Director._mix(
      -1.55 + sin(steps * pi) * 0.12,
      -0.5,
      max(amazed, looksGate * 0.7),
    );
    final flap = joy * sin(t * 30) * 0.25;
    // Behind the crates nobody sees that his arms are longer for his shadow.
    _looms = claws;
    p.leftArm.high = p.rightArm.high = 1 + claws * 0.95;
    final gropes = claws * sin(t * 7) * 0.12;
    p.leftArm
      ..nod = Director._mix(forward, -2.75, armsUp) + flap
      ..roll =
          Director._mix(-0.04, -0.62 - claws * 0.12 + gropes, armsUp) +
          amazed * 0.3;
    p.rightArm
      ..nod = Director._mix(forward, -2.75, armsUp) - flap
      ..roll =
          Director._mix(0.04, 0.62 + claws * 0.12 + gropes, armsUp) -
          amazed * 0.3;
    p.body
      ..nod = 0.1 * walking - 0.16 * max(0, scare)
      ..turn = 0
      ..roll = 0;
    p.head
      ..turn = -0.75 * walking * (1 - claws)
      ..nod =
          Director._mix(-0.12, 0.34, amazed) -
          0.18 * max(0, scare) -
          joy * 0.18 -
          looksGate * 0.1
      ..roll = sin(steps * pi) * -0.12 * walking;
    final proud = bump(t, Beats.boo + 0.5, Beats.whisper + 0.4);
    p.face
      ..look(
        0.1,
        amazed * -0.7 + joy * 0.3,
        open:
            Director._blink(life, 1.7) *
            (1 + 0.28 * max(max(0, scare), amazed) + 0.2 * looksGate),
        brow: 0.4 + amazed * 0.6 + looksGate * 0.7,
        angry: 0.4 * max(max(rehearse, claws), max(0, scare)) - 0.12,
      )
      ..mouth(
        Director._mix(
          Director._mix(1.6, 3.6, max(max(0, scare), rehearse)),
          4,
          max(joy, proud),
        ),
        [
          0.7,
          3.0 * max(0, scare),
          2.4 * joy,
          1.7 * rehearse,
          1.8 * bump(t, Beats.boo - 0.05, Beats.boo + 0.5),
          1.2 * amazed,
          1.0 * looksGate,
          1.1 * proud,
        ].cast<double>().reduce(max),
        tooth: true,
      );

    if (t > Beats.chicken) _rides(t, life);
  }

  /// Comes to look at the chicken, and is on it before he knows.
  void _rides(double t, double life) {
    final p = pip;
    final at = pipAt;
    final comes = during(
      t,
      Beats.flaps - 0.05,
      Beats.mounts - 0.35,
      Curves.easeOut,
    );
    final leap = during(t, Beats.mounts - 0.32, Beats.mounts, Curves.linear);
    final on = t >= Beats.mounts;
    final startled = bump(t, Beats.mounts - 0.42, Beats.mounts - 0.28);
    final c = chickenAt;
    final seat = 0.62 + chicken.whole.y / 16;
    if (!on) {
      at
        ..x = Director._mix(Director._mix(2.1, 0.95, comes), c.x, leap)
        ..z = Director._mix(Director._mix(-0.7, -1.95, comes), c.z, leap)
        ..y = sin(leap * pi) * 0.75 + leap * seat
        ..turn = Director._mix(-2.4, c.turn, leap);
      p.walk(comes * 5, swing: 0.8 * (1 - comes));
    } else {
      final settle = shake(t, Beats.mounts, speed: 20, lasts: 0.6);
      at
        ..x = c.x
        ..z = c.z
        ..y = seat + settle * -0.1
        ..turn = c.turn;
      p.whole.roll = shake(t, Beats.mounts, speed: 15, lasts: 1.1) * 0.3;
    }
    final seated = during(t, Beats.mounts - 0.1, Beats.mounts, _out);
    // First he holds on, then he finds out what he is now.
    final proud = during(t, Beats.title - 0.35, Beats.title, _over);
    final rides = during(t, Beats.charge - 0.3, Beats.charge, _out);
    final bounce = rides * sin((t - Beats.charge) * 26).abs();
    p.leftLeg
      ..nod = -1.2 * seated
      ..roll = -0.75 * seated;
    p.rightLeg
      ..nod = -1.2 * seated
      ..roll = 0.75 * seated;
    p.whole
      ..high =
          1 -
          0.22 * shake(t, Beats.mounts, speed: 22, lasts: 0.4) +
          0.04 * proud +
          sin(life * 2.6) * 0.012
      ..y = bounce * 1.4;
    final held = seated * (1 - proud);
    final flail = leap * (1 - seated);
    final up = max(proud, flail);
    p.leftArm
      ..nod =
          Director._mix(Director._mix(-0.9, -1.1, held), -2.75, up) +
          rides * sin(t * 30) * 0.12
      ..roll = -0.6 * up;
    p.rightArm
      ..nod =
          Director._mix(Director._mix(-0.9, -1.1, held), -2.75, up) -
          rides * sin(t * 30) * 0.12
      ..roll = 0.6 * up;
    p.body.nod = rides * 0.22;
    p.head
      ..turn = 0
      ..nod =
          Director._mix(0.25 * (1 - leap), 0, seated) -
          proud * 0.16 -
          rides * 0.14
      ..roll = sin(life * 1.4) * 0.03 * proud;
    p.face
      ..look(
        0,
        Director._mix(-0.7, 0.1, proud),
        open: Director._mix(1.32, Director._blink(life, 1.7) * 1.05, proud),
        brow: 0.7 * (1 - proud) + startled,
        angry: 0.36 * proud,
      )
      ..mouth(
        Director._mix(1.5, 4.2, proud),
        Director._mix(1.6, 1.6 + rides * 1.4, proud),
        tooth: true,
      );
  }

  // Mum.

  void _mum(double t, double life) {
    final p = mum;
    final at = mumAt;
    final leans =
        during(t, Beats.whisper - 0.1, Beats.whisper + 0.35, _over) *
        (1 - during(t, Beats.escape + 0.1, Beats.escape + 0.4));
    final glad = during(t, Beats.ticks + 0.35, Beats.ticks + 0.8, _over);
    final ducks = during(t, Beats.charge + 0.35, Beats.charge + 0.6, _in);
    final out = max(leans, glad * 1.75) * (1 - ducks);
    final whispers = bump(
      t,
      Beats.whisper + 0.2,
      Beats.whisper + 1.8,
    ).clamp(0.0, 1.0);
    final looksGate = during(t, Beats.glows + 0.15, Beats.glows + 0.5);
    at
      ..x = _peeks(out)
      ..z = Director._mumHides.z
      ..y = 0
      ..turn =
          -0.5 -
          looksGate * 1.9 +
          during(t, Beats.mounts, Beats.title - 0.5) * 1.6;
    p.whole
      ..roll = 0.2 * out * (1 - 0.75 * glad)
      ..y = -ducks * 4
      ..high = 1 + sin(life * 2) * 0.008 - ducks * 0.2;
    p.leftLeg.nod = p.rightLeg.nod = 0;
    // A hand beside her mouth, and later both on her heart.
    p.rightArm
      ..nod = Director._mix(Director._mix(-0.1, -2.35, leans), -1.3, glad)
      ..roll = Director._mix(Director._mix(0, -0.55, leans), -0.75, glad);
    p.leftArm
      ..nod = Director._mix(-0.35 * leans, -1.3, glad)
      ..roll = 0.75 * glad;
    p.body
      ..nod = 0.12 * leans
      ..turn = 0;
    p.head
      ..turn = -0.25 * leans + 0.15 * glad
      ..nod = 0.12 * leans + whispers * sin(t * 9) * 0.03
      ..roll =
          -0.12 * leans +
          0.16 * glad * (1 - looksGate) +
          sin(life * 1.1) * 0.03;
    final talk = whispers * (0.5 + 0.5 * sin(t * 21)).abs();
    final winks = bump(t, Beats.whisper + 1.35, Beats.whisper + 1.75);
    final joy = glad * (1 - looksGate);
    p.face
      ..look(
        -0.6 * leans * (1 - winks) - 0.2 * glad,
        -0.2,
        open:
            Director._blink(life, 3.1) *
            (1 - 0.72 * joy * 0.6 + 0.25 * looksGate + 0.3 * ducks) *
            (1 - 0.0 * winks),
        brow: 0.4 * leans + 0.8 * joy,
        angry: -0.25 * (leans + joy),
      )
      ..mouth(Director._mix(2.0, 3.8, joy), 0.7 + talk * 1.3 + joy * 0.7);
  }

  double _peeks(double out) => Director._mumHides.x + 0.62 - 1.12 * out;

  // The chicken.

  void _chicken(double t, double life) {
    final c = chicken;
    final at = chickenAt;
    _reveal =
        0.08 + 0.92 * during(t, Beats.chicken - 0.75, Beats.chicken - 0.2);
    final tilts = during(t, Beats.chicken, Beats.chicken + 0.18, _over);
    final flaps =
        during(t, Beats.flaps, Beats.flaps + 0.08) *
        (1 - during(t, Beats.mounts + 0.25, Beats.mounts + 0.6));
    final trots = during(
      t,
      Beats.mounts + 0.35,
      Beats.title - 0.1,
      Curves.easeInOut,
    );
    final runs = during(
      t,
      Beats.charge,
      Beats.charge + 1.75,
      Curves.easeInQuad,
    );
    final windUp = bump(t, Beats.charge - 0.4, Beats.charge + 0.1);
    final steps = trots * 14 + runs * 26;
    final moves =
        bump(t, Beats.mounts + 0.3, Beats.title).clamp(0.0, 1.0) +
        during(t, Beats.charge - 0.05, Beats.charge + 0.1);
    at
      ..x = Director._mix(0.05, 0.0, trots) + 0.85 * runs
      ..z = Director._mix(-2.6, 2.3, trots) - windUp * 0.35 + runs * 6.6
      ..y = 0
      ..turn = 0.06 * trots;
    c.whole
      ..y =
          (sin(steps * pi).abs() * 1.6 * moves) +
          bump(t, Beats.flaps, Beats.flaps + 0.3) * 3
      ..roll = sin(steps * pi) * 0.09 * moves
      ..high =
          1 -
          0.3 * shake(t, Beats.mounts, speed: 22, lasts: 0.5) -
          0.14 * windUp
      ..wide =
          1 +
          0.2 * shake(t, Beats.mounts, speed: 22, lasts: 0.5) +
          0.07 * windUp;
    c.leftLeg.nod = sin(steps * pi) * 0.9 * moves;
    c.rightLeg.nod = -sin(steps * pi) * 0.9 * moves;
    final beat = max(flaps, during(t, Beats.charge, Beats.charge + 0.2));
    c.leftWing.roll = -beat * (1.1 + sin(t * 44) * 0.7) - windUp * 0.6;
    c.rightWing.roll = beat * (1.1 + sin(t * 44) * 0.7) + windUp * 0.6;
    c.head
      ..roll = 0.42 * tilts * (1 - during(t, Beats.flaps, Beats.flaps + 0.08))
      ..nod = -0.1 * flaps + sin(steps * pi * 2) * 0.12 * moves + 0.3 * windUp
      ..turn = 0
      ..z = 4.4 + sin(steps * pi * 2) * 0.8 * moves;
  }
}
