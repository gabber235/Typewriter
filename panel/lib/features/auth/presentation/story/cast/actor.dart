part of "../story.dart";

/// Something in a scene with its own place: who plays, or what stands there.
class Thing {
  Thing(this.whole, {this.round = 0.5});

  final Joint whole;

  /// How far around it its shadow goes.
  final double round;

  double x = 0;
  double y = 0;
  double z = 0;
  double turn = 0;
  double roll = 0;
  bool shown = true;

  /// How high the floor is under it, where its shadow falls.
  double floor = 0;

  Place get place => Place.at(x, y, z, turn: turn, roll: roll);
  Spot get spot => Spot(x: x, y: y, z: z);

  /// Where a point of one of its joints is in the world, in sixteenths of a
  /// block from that joint.
  Spot on(Joint joint, [double px = 0, double py = 0, double pz = 0]) =>
      whole.find(joint, place)!(px / 16, py / 16, pz / 16);

  /// Calls [reach] with every corner of what it is made of, in the world. What
  /// is only drawn on something flat, as an item in a hand, does not count.
  void eachCorner(void Function(Spot corner) reach) =>
      whole.visit(place, (box, place) {
        if (box.item) return;
        for (var i = 0; i < 8; i++) {
          reach(
            place(
              (box.x + (i.isEven ? -0.5 : 0.5) * box.wide) / 16,
              (box.y + (i & 2 == 0 ? 0 : 1) * box.high) / 16,
              (box.z + (i & 4 == 0 ? -0.5 : 0.5) * box.deep) / 16,
            ),
          );
        }
      });

  /// Puts it there, upright. Whether it is [shown] stays as it was.
  void stand(Spot at, {double turn = 0}) {
    x = at.x;
    y = at.y;
    z = at.z;
    this.turn = turn;
    roll = 0;
    floor = 0;
  }
}

/// How far a part of the body is turned: forwards and back, to the side, and
/// around itself.
class Bend {
  const Bend(this.nod, [this.roll = 0, this.turn = 0]);

  final double nod;
  final double roll;
  final double turn;
}

/// How somebody holds themselves. What a pose does not name stays as it was.
/// Limbs are stiff and swing from the shoulder and the hip.
class Pose {
  const Pose({
    this.leftArm,
    this.rightArm,
    this.leftLeg,
    this.rightLeg,
    this.head,
    this.body,
  });

  /// Both arms the same, the left one mirrored.
  Pose.arms(double nod, [double out = 0])
    : this(leftArm: Bend(nod, -out), rightArm: Bend(nod, out));

  Pose.head({double side = 0, double down = 0, double tilt = 0})
    : this(head: Bend(down, tilt, side));

  final Bend? leftArm;
  final Bend? rightArm;
  final Bend? leftLeg;
  final Bend? rightLeg;
  final Bend? head;
  final Bend? body;

  static const rests = Pose(
    leftArm: Bend(0, -0.05),
    rightArm: Bend(0, 0.05),
    leftLeg: Bend(0),
    rightLeg: Bend(0),
    head: Bend(0),
    body: Bend(0),
  );

  /// The arms straight ahead, as the undead do.
  static final undead = Pose.arms(-1.5, 0.02);
  static final cheers = Pose.arms(-2.8, 0.5);

  /// Both arms before the chest.
  static const guards = Pose(
    leftArm: Bend(-1.35, 0.6),
    rightArm: Bend(-1.2, -0.45),
    body: Bend(-0.1),
  );
}

/// Somebody with a head, two arms and two legs, who follows a script. The feet
/// are at zero.
///
/// A script calls [enter] and then everything they do, in order, each with the
/// moments it lasts from and to. What has not begun changes nothing, so every
/// moment follows from the time alone.
class Actor extends Thing {
  Actor._({
    required this.body,
    required this.head,
    required this.leftArm,
    required this.rightArm,
    required this.leftLeg,
    required this.rightLeg,
    required this.face,
    required super.round,
  }) : super(Joint(joints: [leftLeg, rightLeg, body]));

  final Joint body;
  final Joint head;
  final Joint leftArm;
  final Joint rightArm;
  final Joint leftLeg;
  final Joint rightLeg;
  final Face face;

  double _t = 0;
  double _life = 0;
  Mood _mood = Mood.calm;
  double _side = 0;
  double _up = 0;

  void enter(
    Take take,
    Spot at, {
    double turn = 0,
    Pose pose = Pose.rests,
    Mood mood = Mood.calm,
  }) {
    _t = take.at;
    _life = take.life;
    _mood = mood;
    _side = _up = 0;
    stand(at, turn: turn);
    shown = true;
    whole
      ..x = 0
      ..y = 0
      ..nod = 0
      ..turn = 0
      ..roll = 0;
    _bend(Pose.rests, 1);
    _bend(pose, 1);
    // The arms are never quite still.
    final sways = 0.03 * sin(_life * 1.7);
    leftArm.roll -= sways + 0.03;
    rightArm.roll += sways + 0.03;
    for (final joint in [leftArm, rightArm, leftLeg, rightLeg, head]) {
      joint.shown = true;
    }
    for (final box in body.boxes) {
      box.shown = true;
    }
  }

  /// Goes into a [pose] between two moments.
  void pose(double from, double to, Pose pose, [Curve curve = _soft]) {
    final k = during(_t, from, to, curve);
    if (k != 0) _bend(pose, k);
  }

  /// Goes into a [pose] and back out of it.
  void gesture(double from, double to, Pose pose, {double ease = 0.25}) {
    final k = during(_t, from, from + ease) * (1 - during(_t, to - ease, to));
    if (k != 0) _bend(pose, k);
  }

  void _bend(Pose pose, double k) {
    void bend(Joint joint, Bend? to) {
      if (to == null) return;
      joint
        ..nod = _mix(joint.nod, to.nod, k)
        ..roll = _mix(joint.roll, to.roll, k)
        ..turn = _mix(joint.turn, to.turn, k);
    }

    bend(leftArm, pose.leftArm);
    bend(rightArm, pose.rightArm);
    bend(leftLeg, pose.leftLeg);
    bend(rightLeg, pose.rightLeg);
    bend(head, pose.head);
    bend(body, pose.body);
  }

  /// Goes with the hand of an arm to a place in the world between two moments,
  /// as far as a stiff arm can.
  void reach(
    double from,
    double to,
    Joint arm,
    Spot at, [
    Curve curve = _soft,
  ]) {
    final k = during(_t, from, to, curve);
    if (k == 0) return;
    final on = whole.find(body, place)!;
    final shoulder = on(arm.x / 16, arm.y / 16, arm.z / 16);
    final dx = at.x - shoulder.x;
    final dy = at.y - shoulder.y;
    final dz = at.z - shoulder.z;
    final far = sqrt(dx * dx + dy * dy + dz * dz);
    if (far == 0) return;
    final x = (on.xx * dx + on.yx * dy + on.zx * dz) / far;
    final y = (on.xy * dx + on.yy * dy + on.zy * dz) / far;
    final z = (on.xz * dx + on.yz * dy + on.zz * dz) / far;
    arm
      ..nod = _mix(arm.nod, atan2(-z, -y), k)
      ..roll = _mix(arm.roll, asin(x.clamp(-1, 1)), k)
      ..turn = _mix(arm.turn, 0, k);
  }

  /// Where the middle of the palm of an arm is.
  Spot hand(Joint arm) {
    final limb = arm.boxes.first;
    return on(arm, limb.x, limb.y + 1, limb.z);
  }

  /// How long a leg is, from the hip to the sole.
  double get _leg => leftLeg.boxes.first.high / 16;

  /// How far a leg comes out at each side in an unhurried step.
  static const _stride = 0.5;

  /// How many steps of a second still look like walking.
  static const _pace = 4.6;

  /// Walks to a place and looks where they go. The leg that stands stays where
  /// it is while the body goes over it. The arms swing along when they are
  /// [free].
  void walk(double from, double to, Spot at, {bool free = true}) {
    if (_t <= from) return;
    final dx = at.x - x;
    final dz = at.z - z;
    final far = sqrt(dx * dx + dz * dz);
    final k = during(_t, from, to, Curves.easeInOutSine);
    x += dx * k;
    y += (at.y - y) * k;
    z += dz * k;
    if (far == 0) return;
    final way = atan2(dx, dz);
    turn = _toward(turn, way, during(_t, from, _turned(from, from + 0.2, way)));
    if (_t >= to) return;
    final calm = far / (2 * _leg * sin(_stride));
    final steps = max(1, min(calm, _pace * (to - from)).round());
    // From one step to the next, and half a one at both ends.
    final long = min(far / steps / _leg / 2, 0.72);
    final step = steps * k + 0.5;
    final swing =
        asin(long * (1 - 2 * (step % 1))) * (step.floor().isOdd ? 1 : -1);
    leftLeg.nod += swing;
    rightLeg.nod -= swing;
    y -= _leg * (1 - cos(swing));
    // Ahead of the feet while they get going, and behind them while they stop.
    final part = (_t - from) / (to - from);
    final leans = 0.09 * sin(part * 2 * pi);
    body.nod += leans;
    head.nod -= leans;
    if (!free) return;
    leftArm.nod -= swing * 0.8;
    rightArm.nod += swing * 0.8;
  }

  /// Turns around to look along [to], the shorter way. The head goes first, and
  /// the feet [step] along.
  void turnTo(double from, double to, double turn, {bool steps = true}) {
    const ahead = 0.12;
    if (_t <= from - ahead) return;
    final until = _turned(from, to, turn);
    final all = (turn - this.turn + pi) % (2 * pi) - pi;
    final k = during(_t, from, until, Curves.easeInOutSine);
    final looks = during(
      _t,
      from - ahead,
      _mix(from, until, 0.7),
      Curves.easeInOutSine,
    );
    this.turn += all * k;
    head.turn += (all * (looks - k)).clamp(-0.7, 0.7);
    if (!steps || k == 0 || k == 1 || all.abs() < 0.25) return;
    final lifts = sin(k * 2 * pi);
    leftLeg.nod -= max(0, lifts) * 0.24;
    rightLeg.nod -= max(0, -lifts) * 0.24;
  }

  /// When somebody who turns around until [to] is done. Nobody turns faster than
  /// can be followed.
  double _turned(double from, double to, double turn) =>
      max(to, from + ((turn - this.turn + pi) % (2 * pi) - pi).abs() * 0.2);

  static double _toward(double from, double to, double k) =>
      from + ((to - from + pi) % (2 * pi) - pi) * k;

  /// Moves without walking, such as through the air.
  void move(double from, double to, Spot at, [Curve curve = _soft]) {
    final k = during(_t, from, to, curve);
    x = _mix(x, at.x, k);
    y = _mix(y, at.y, k);
    z = _mix(z, at.z, k);
  }

  /// Goes over the foot of a [leg] that stays where it stands, however far that
  /// leg is bent.
  void plant(Joint leg) {
    final far = _leg * sin(leg.nod);
    x += sin(turn) * far;
    z += cos(turn) * far;
    y -= _leg * (1 - cos(leg.nod));
  }

  /// Goes that [deep] through the legs, with both feet on the ground, as to
  /// jump or to land.
  void dip(double deep) {
    if (deep <= 0) return;
    final apart = acos(max(0, 1 - deep / _leg));
    leftLeg.nod += apart;
    rightLeg.nod -= apart;
    y -= deep;
  }

  /// Sits down on something as high as [seat], first forward and then down.
  void sit(double from, double to, double seat, {double legs = -1.42}) {
    final k = during(_t, from + (to - from) * 0.2, to);
    pose(
      from,
      to,
      Pose(leftLeg: Bend(legs, -0.12), rightLeg: Bend(legs, 0.12)),
    );
    body.nod += 0.24 * bump(_t, from, to);
    y -=
        k * (_leg - seat - leftLeg.boxes.first.deep / 32) +
        bump(_t, to, to + 0.22) / 24;
  }

  /// Turns head over heels around their own [middle], which is that [half] of
  /// them above their feet. Below zero they go over backwards.
  void tumble(Spot middle, double nod, {double half = 0.95}) {
    x = middle.x - sin(nod) * half * sin(turn);
    y = middle.y - cos(nod) * half;
    z = middle.z - sin(nod) * half * cos(turn);
    whole.nod = nod;
  }

  /// Jumps up and lands where they were.
  void hop(double from, double to, double high) {
    y += 4 * high * _arc(_t, from, to);
  }

  static double _arc(double at, double from, double to) {
    if (at <= from || at >= to) return 0;
    final k = (at - from) / (to - from);
    return k * (1 - k);
  }

  /// Shakes with fear or cold between two moments.
  void shiver(double from, double to) {
    if (_t < from || _t > to) return;
    final by = sin(_life * 46) * 0.045;
    leftArm.nod += by;
    rightArm.nod -= by;
    head.turn += by * 0.6;
  }

  /// Moves an arm up and down, as somebody who waves.
  void wave(double from, double to) {
    gesture(from, to, Pose(rightArm: Bend(-2.7, 0.35 + 0.3 * sin(_t * 12))));
  }

  /// Feels something from that moment on.
  void feel(double from, Mood mood) {
    if (_t >= from) _mood = mood;
  }

  /// Opens and shuts the mouth while a line is said.
  void talk(double from, double to) {
    if (_t < from || _t > to || sin(_t * 19) < 0) return;
    _mood = Mood(open: _mood.open, brows: _mood.brows, high: 2);
  }

  /// Looks to a side and up with the eyes from that moment on.
  void glance(double from, {double side = 0, double up = 0}) {
    if (_t < from) return;
    _side = side;
    _up = up;
  }

  /// Puts what they feel on their face. It is the last thing of a moment.
  void show() => face.show(
    _mood,
    side: _side,
    up: _up,
    blinks: (_life + round * 7) % 3.7 < 0.13,
  );
}
