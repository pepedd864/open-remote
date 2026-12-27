// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

import 'dart:ui';

/// Fits a remote stream into the phone viewport, capped at the stream's own
/// physical pixel size so a lower-resolution host desktop (for example
/// 1920×1080 on a 2640×1200 phone) is shown 1:1 instead of being upscaled and
/// softened. The rect is snapped to the physical pixel grid to avoid subpixel
/// resampling; users can still pinch-zoom beyond 1:1 when they want it larger.
Rect fitPhoneScreenRect({
  required Rect viewport,
  required double coveredHeight,
  required double aspect,
  Size? streamPixels,
  double devicePixelRatio = 1.0,
}) {
  final fitHeight = viewport.height + coveredHeight;
  var w = viewport.width.clamp(0.0, fitHeight * aspect);
  var h = w / aspect;
  final dpr = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
  final pixels = streamPixels;
  var maxW = double.infinity;
  var maxH = double.infinity;
  if (pixels != null && pixels.width > 0 && pixels.height > 0) {
    maxW = pixels.width / dpr;
    maxH = pixels.height / dpr;
    if (w > maxW) {
      w = maxW;
      h = w / aspect;
    }
    if (h > maxH) {
      h = maxH;
      w = h * aspect;
    }
  }
  if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) {
    return Rect.fromCenter(center: viewport.center, width: 0, height: 0);
  }
  var widthPx = (w * dpr).round();
  var heightPx = (widthPx / aspect).round();
  if (pixels != null && pixels.width > 0 && pixels.height > 0) {
    widthPx = widthPx.clamp(1, pixels.width.round());
    heightPx = heightPx.clamp(1, pixels.height.round());
  } else {
    widthPx = widthPx < 1 ? 1 : widthPx;
    heightPx = heightPx < 1 ? 1 : heightPx;
  }
  final centerX = viewport.center.dx * dpr;
  final centerY = viewport.center.dy * dpr;
  final leftPx = (centerX - widthPx / 2).roundToDouble();
  final topPx = (centerY - heightPx / 2).roundToDouble();
  return Rect.fromLTWH(
    leftPx / dpr,
    topPx / dpr,
    widthPx / dpr,
    heightPx / dpr,
  );
}