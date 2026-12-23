// SPDX-License-Identifier: GPL-3.0-only
// Windows viewer policy for automatic bitrate on direct UDP sessions.

import 'dart:async';
import 'dart:math' as math;

/// Viewer-side ceiling. Only sustained, busy samples justify a higher budget.
/// Rates in the protocol are bits/s, route measurements are kbit/s and percent.
class DirectBitrate {
  static const start = 6000000;
  static const _floor = 2000000;
  int? applied;
  int _busy = 0, _idle = 0, _hold = 0, _mild = 0;
  int? _bestRtt;
  int _backoff = 0;
  String? _pending;
  Timer? _timeout;
  void Function()? _after;

  bool get pending => _pending != null;
  bool get waitingForFormat => _after != null;

  void reset() {
    _timeout?.cancel();
    _pending = null;
    _after = null;
    applied = null;
    _bestRtt = null;
    _backoff = 0;
    _busy = _idle = _mild = _hold = 0;
  }

  void settle(int? rate) {
    applied = rate;
    _backoff = 0;
    _busy = _idle = _mild = 0;
    _hold = 3;
  }

  int beforeFormat(int maximum) =>
      math.min(applied ?? maximum, math.min(start, maximum));

  int? sample({
    required int maximum,
    required double kbps,
    double? loss,
    int? rtt,
  }) {
    if (pending || maximum <= 0 || !kbps.isFinite || kbps < 0) return null;
    if (_backoff > 0) {
      _backoff--;
      return null;
    }
    final current = applied;
    if (current == null) return math.min(start, maximum);
    if (current > maximum) return maximum;
    if (rtt != null && rtt > 0) _bestRtt = math.min(_bestRtt ?? rtt, rtt);
    final delayed = rtt != null && _bestRtt != null && rtt > _bestRtt! + 60;
    final severe = loss != null && loss >= 5;
    _mild = (loss != null && loss >= 1 || delayed && kbps > 0) ? _mild + 1 : 0;
    if (severe || _mild >= 2) {
      _busy = _idle = _mild = 0;
      _hold = 5;
      final cut = severe ? math.min(start, current ~/ 2) : current * 3 ~/ 4;
      final lower = math.max(_floor, cut);
      return lower < current ? lower : null;
    }

    // A silent desktop may have no loss denominator. Retire spare capacity
    // after three quiet intervals, but never treat silence as congestion.
    _idle = kbps * 1000 < current * .15 ? _idle + 1 : 0;
    if (_idle >= 3 && current > start) return start;
    if (_hold > 0) {
      _hold--;
      return null;
    }
    final clean =
        loss != null &&
        loss >= 0 &&
        loss < .5 &&
        rtt != null &&
        rtt > 0 &&
        !delayed;
    _busy = clean && kbps * 1000 >= current * .65 ? _busy + 1 : 0;
    if (_busy < 4 || current >= maximum) return null;
    _busy = 0;
    return math.min(maximum, current + math.min(current ~/ 4, 2000000));
  }

  // Keep private acknowledgements out of the user's ctl command stream.
  // A format change can wait for an in-flight ceiling, then request a cut.
  void send(String id, int rate, void Function(String, int) write) {
    assert(!pending);
    _pending = id;
    _timeout = Timer(const Duration(seconds: 3), () => finish(id, null));
    write(id, rate);
  }

  void afterReply(void Function() action) {
    assert(pending && _after == null);
    _after = action;
  }

  void finish(String id, int? rate) {
    if (_pending != id) return;
    _timeout?.cancel();
    _pending = null;
    if (rate != null && rate > 0) {
      settle(rate);
    } else {
      _busy = _idle = _mild = 0;
      _backoff = 4;
    }
    final action = _after;
    _after = null;
    action?.call();
  }
}
