// SPDX-License-Identifier: GPL-3.0-only
import 'package:flutter_test/flutter_test.dart';
import 'package:openremote_app/pages/session/direct_bitrate.dart';

void main() {
  late DirectBitrate abr;
  const mb = 1000000;
  setUp(() => abr = DirectBitrate());
  int? sample({
    double kbps = 4900,
    double? loss = 0,
    int rtt = 18,
    int max = 30,
  }) => abr.sample(maximum: max * mb, kbps: kbps, loss: loss, rtt: rtt);

  test(
    'honors lower host limits and never raises a low ceiling for a resize',
    () {
      expect(sample(max: 4), 4 * mb);
      expect(sample(), 6 * mb);
      abr.settle(2 * mb);
      expect(abr.beforeFormat(30 * mb), 2 * mb);
      abr.settle(25 * mb);
      expect(abr.beforeFormat(30 * mb), 6 * mb);
      expect(abr.beforeFormat(4 * mb), 4 * mb);
    },
  );

  test('static desktop stays at start, even on a clean path', () {
    abr.settle(6 * mb);
    for (var i = 0; i < 80; i++) {
      expect(
        sample(kbps: i.isEven ? 1040 : 0, loss: i.isEven ? 0 : null),
        isNull,
      );
    }
  });

  test('requires sustained activity and respects the negotiated maximum', () {
    abr.settle(6 * mb);
    for (var i = 0; i < 6; i++) {
      expect(sample(), isNull);
    }
    expect(sample(), 7500000);
    abr.settle(7500000);
    for (var i = 0; i < 6; i++) {
      expect(sample(max: 8, kbps: 6500), isNull);
    }
    expect(sample(max: 8, kbps: 6500), 8 * mb);
    abr.settle(8 * mb);
    for (var i = 0; i < 12; i++) {
      expect(sample(max: 8, kbps: 7000), isNull);
    }
  });

  test('no loss sample is not clean; idle returns to startup', () {
    abr.settle(10 * mb);
    for (var i = 0; i < 16; i++) {
      expect(sample(loss: null, kbps: 8000), isNull);
    }
    expect(sample(loss: null, kbps: 0), isNull);
    expect(sample(loss: null, kbps: 0), isNull);
    expect(sample(loss: null, kbps: 0), 6 * mb);
  });

  test('measured burst immediately cuts the cap, with a floor', () {
    abr.settle(30 * mb);
    expect(sample(loss: 38.115), 6 * mb);
    abr.settle(6 * mb);
    expect(sample(loss: 55.596), 3 * mb);
    abr.settle(3 * mb);
    expect(sample(loss: 7), 2 * mb);
    abr.settle(2 * mb);
    expect(sample(loss: 9), isNull);
  });

  test(
    'transient RTT spike ignored, sustained delay or loss cuts 25 percent',
    () {
      abr.settle(8 * mb);
      sample();
      expect(sample(rtt: 100), isNull);
      expect(sample(), isNull);
      expect(sample(rtt: 100), isNull);
      expect(sample(rtt: 101), 6 * mb);
      abr.settle(8 * mb);
      expect(sample(loss: 1.1), isNull);
      expect(sample(loss: 1.2), 6 * mb);
    },
  );

  test('format waits for matching ACK; stale response ignored', () {
    var runs = 0;
    abr.send('abr1', 6 * mb, (_, _) {});
    abr.afterReply(() => runs++);
    abr.finish('abr0', 30 * mb);
    expect(runs, 0);
    expect(abr.pending, isTrue);
    abr.finish('abr1', 6 * mb);
    abr.finish('abr1', 30 * mb);
    expect(abr.applied, 6 * mb);
    expect(runs, 1);
  });

  testWidgets('timeout releases format once and reconnect cancels timers', (
    t,
  ) async {
    var runs = 0;
    abr.send('abr1', 6 * mb, (_, _) {});
    abr.afterReply(() => runs++);
    await t.pump(const Duration(seconds: 3));
    expect(runs, 1);
    expect(abr.pending, isFalse);
    expect(sample(), isNull);
    abr.send('abr2', 6 * mb, (_, _) {});
    abr.afterReply(() => runs++);
    abr.reset();
    await t.pump(const Duration(seconds: 4));
    expect(runs, 1);
    expect(abr.applied, isNull);
  });
}
