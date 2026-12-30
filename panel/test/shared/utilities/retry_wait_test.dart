import "package:fake_async/fake_async.dart";
import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";

/// Always waits the whole pause.
final class _Longest implements Random {
  const _Longest();

  @override
  double nextDouble() => 1;

  @override
  bool nextBool() => true;

  @override
  int nextInt(int max) => max - 1;
}

/// Always waits the shortest part of the pause.
final class _Shortest extends _Longest {
  const _Shortest();

  @override
  double nextDouble() => 0;
}

void main() {
  /// Fails every attempt [times] times and returns how many seconds passed
  /// before each.
  List<double> pauses(Random random, int times) => fakeAsync((async) {
    final pauses = <double>[];
    var attempted = false;
    final wait = RetryWait(() => attempted = true, random: random);
    for (var i = 0; i < times; i++) {
      final start = async.elapsed;
      attempted = false;
      wait.failed();
      while (!attempted) {
        async.elapse(const Duration(milliseconds: 100));
      }
      pauses.add((async.elapsed - start).inMilliseconds / 1000);
    }
    wait.dispose();
    return pauses;
  });

  test("the pauses grow until a limit", () {
    expect(pauses(const _Longest(), 7), [2, 4, 8, 16, 30, 30, 30]);
  });

  test("chance spreads panels over the second half of each pause", () {
    expect(pauses(const _Shortest(), 4), [1, 2, 4, 8]);
  });

  test("it tells the moment of the next attempt until that starts", () {
    fakeAsync((async) {
      final wait = RetryWait(() {}, random: const _Longest());
      expect(wait.value, isNull);
      wait.failed();
      expect(wait.value!.difference(clock.now()), const Duration(seconds: 2));
      async.elapse(const Duration(seconds: 2));
      expect(wait.value, isNull);
      wait.dispose();
    });
  });

  test("trying now replaces the planned attempt", () {
    fakeAsync((async) {
      var attempts = 0;
      final wait = RetryWait(() => attempts++, random: const _Longest())
        ..failed()
        ..now();
      expect(attempts, 1);
      expect(wait.value, isNull);
      async.elapse(const Duration(minutes: 1));
      expect(attempts, 1);
      wait.dispose();
    });
  });

  test("an attempt that still runs is not started twice", () {
    var attempts = 0;
    final wait = RetryWait(() => attempts++)
      ..now()
      ..now();
    expect(attempts, 1);
    wait
      ..failed()
      ..now();
    expect(attempts, 2);
    wait
      ..succeeded()
      ..now();
    expect(attempts, 3);
    wait.dispose();
  });

  test("a success starts the pauses over", () {
    fakeAsync((async) {
      final wait = RetryWait(() {}, random: const _Longest())..failed();
      async.elapse(const Duration(seconds: 2));
      wait
        ..failed()
        ..succeeded()
        ..failed();
      expect(wait.value!.difference(clock.now()), const Duration(seconds: 2));
      wait.dispose();
    });
  });

  test("being online again tries at once, but only while waiting", () {
    fakeAsync((async) {
      final online = StreamController<void>.broadcast(sync: true);
      var attempts = 0;
      final wait = RetryWait(
        () => attempts++,
        random: const _Longest(),
        onlineAgain: online.stream,
      );
      online.add(null);
      expect(attempts, 0);
      wait.failed();
      online.add(null);
      expect(attempts, 1);
      wait.failed();
      expect(
        wait.value!.difference(clock.now()),
        const Duration(seconds: 2),
        reason: "the earlier failures tell nothing about this network",
      );
      wait.dispose();
      expect(online.hasListener, isFalse);
      async.elapse(const Duration(minutes: 1));
      expect(attempts, 1);
      unawaited(online.close());
    });
  });
}
