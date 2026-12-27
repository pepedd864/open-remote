// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openremote_app/pages/session/screen_fit.dart';

void main() {
  test('caps a 1920x1080 stream to 1:1 on a 2640x1200 phone', () {
    const dpr = 3.0;
    const viewport = Rect.fromLTWH(0, 0, 880, 400);
    final rect = fitPhoneScreenRect(
      viewport: viewport,
      coveredHeight: 0,
      aspect: 1920 / 1080,
      streamPixels: const Size(1920, 1080),
      devicePixelRatio: dpr,
    );
    expect(rect.width * dpr, closeTo(1920, 1));
    expect(rect.height * dpr, closeTo(1080, 1));
    expect(rect.center.dx, closeTo(viewport.center.dx, 1 / dpr));
    expect(rect.center.dy, closeTo(viewport.center.dy, 1 / dpr));
  });

  test('fills a 2640x1200 phone 1:1 with a matching virtual display', () {
    const dpr = 3.0;
    const viewport = Rect.fromLTWH(0, 0, 880, 400);
    final rect = fitPhoneScreenRect(
      viewport: viewport,
      coveredHeight: 0,
      aspect: 2640 / 1200,
      streamPixels: const Size(2640, 1200),
      devicePixelRatio: dpr,
    );
    expect(rect, viewport);
  });

  test('downscales a stream wider than the viewport', () {
    const dpr = 2.75;
    const viewport = Rect.fromLTWH(0, 0, 392.7, 850.9);
    final rect = fitPhoneScreenRect(
      viewport: viewport,
      coveredHeight: 0,
      aspect: 1920 / 1080,
      streamPixels: const Size(1920, 1080),
      devicePixelRatio: dpr,
    );
    expect(rect.width, closeTo(392.7, 0.5));
    expect(rect.width * dpr, lessThanOrEqualTo(1081));
    expect(rect.height * dpr, closeTo(1080 / 1920 * rect.width * dpr, 1));
  });
}