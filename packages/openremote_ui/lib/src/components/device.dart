// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../foundation/icons.dart';
import '../foundation/theme.dart';
import '../foundation/tokens.dart';
import 'badges.dart';
import 'pressable.dart';
import 'surfaces.dart';
import 'wallpaper.dart';

/// One entry in a device's action bar (文件传输, 观看模式, ...).
class ORAction {
  const ORAction({required this.icon, required this.label, this.onTap, this.iconOnly = false});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Render without the label (used for the trailing "more" on desktop).
  final bool iconOnly;
}

/// The signature device card: remote wallpaper with an "enter desktop" call
/// to action, and the device's action bar underneath.
class ORDeviceHeroCard extends StatefulWidget {
  const ORDeviceHeroCard({
    super.key,
    required this.enterLabel,
    required this.actions,
    this.onEnter,
    this.enterIdentifier,
    this.wallpaper,
    this.wallpaperSeed = 0,
    this.expectsWallpaper = false,
    this.enabled = true,
    this.connected,
  });

  final String enterLabel;
  final String? enterIdentifier;
  final VoidCallback? onEnter;
  final List<ORAction> actions;
  final ImageProvider? wallpaper;
  final int wallpaperSeed;
  final bool expectsWallpaper;

  /// When false (device offline) the wallpaper shows as is, without the
  /// "enter" call to action (the action bar is disabled by the caller).
  final bool enabled;

  /// When set, the wallpaper is blurred and this replaces the CTA (e.g.
  /// "已建立远程连接" + "显示远控窗口").
  final Widget? connected;

  @override
  State<ORDeviceHeroCard> createState() => _OUDeviceHeroCardState();
}

// Saturation 0.35 (Rec. 709 luma) and 90 % brightness.
const _offlineFilter = ColorFilter.matrix(<double>[
  0.439, 0.418, 0.042, 0, 0, //
  0.124, 0.733, 0.042, 0, 0,
  0.124, 0.418, 0.357, 0, 0,
  0, 0, 0, 1, 0,
]);

class _OUDeviceHeroCardState extends State<ORDeviceHeroCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final m = context.or.metrics;
    final c = context.or.colors;
    final enabled = widget.enabled, connected = widget.connected;
    final wallpaper = widget.wallpaper, wallpaperSeed = widget.wallpaperSeed;
    // Desktop: "进入桌面" sits on the clear wallpaper; on hover the picture
    // blurs heavily and zooms in slightly while the label brightens and its
    // arrow slides out. The whole picture enters. Phones (no hover) show
    // the button over a gradient.
    final hoverable = !m.isMobileLayout && enabled && connected == null;
    final focus = connected != null ? 0.7 : (hoverable && _hovered ? 1.0 : 0.0);
    return ORCard(
      padding: EdgeInsets.zero,
      clip: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: m.isPhone ? 16 / 9.2 : m.isMobileLayout ? 16 / 7.5 : 16 / 6.6,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColorFiltered(
                  // Offline: slightly greyed (desaturated, a touch darker).
                  colorFilter: enabled ? const ColorFilter.mode(Colors.transparent, BlendMode.dst) : _offlineFilter,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: focus),
                    duration: const Duration(milliseconds: 360),
                    curve: Curves.easeOutCubic,
                    child: ORWallpaper(image: wallpaper, seed: wallpaperSeed, expected: widget.expectsWallpaper),
                    builder: (context, t, child) {
                      if (t < 0.005) return child!;
                      final sigma = 22 * t;
                      // Edges clamp while blurring, so they do not darken.
                      return ClipRect(
                        child: Transform.scale(
                          scale: 1 + 0.08 * t,
                          child: ImageFiltered(
                            imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
                            child: child,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (connected != null) Container(color: Colors.black.withValues(alpha: 0.15)),
                if (m.isMobileLayout && connected == null)
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(0, 0.1),
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0x8C000000)],
                        ),
                      ),
                    ),
                  ),
                if (hoverable)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _hovered = true),
                    onExit: (_) => setState(() => _hovered = false),
                    child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onEnter),
                  )
                else if (enabled && connected == null && widget.onEnter != null)
                  Semantics(
                    identifier: widget.enterIdentifier,
                    child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onEnter),
                  ),
                Align(
                  alignment: connected == null ? (m.isMobileLayout ? const Alignment(0, 0.68) : const Alignment(0, 0.6)) : Alignment.center,
                  child:
                      connected ??
                      (!enabled
                          ? const SizedBox.shrink()
                          : IgnorePointer(
                              ignoring: hoverable,
                              child: _EnterButton(
                                label: widget.enterLabel,
                                onTap: widget.onEnter,
                                active: hoverable ? _hovered : null,
                              ),
                            )),
                ),
              ],
            ),
          ),
          Container(
            color: Color.lerp(c.surfaceMuted.withValues(alpha: 0.6), c.surface, c.darkFactor),
            child: ORActionBar(actions: widget.actions, stacked: m.isPhone),
          ),
        ],
      ),
    );
  }
}

class _EnterButton extends StatelessWidget {
  const _EnterButton({required this.label, this.onTap, this.active});
  final String label;
  final VoidCallback? onTap;

  /// Desktop: the card is hovered (the card takes the pointer). Null on
  /// phones, where the button reacts to its own press.
  final bool? active;

  @override
  Widget build(BuildContext context) {
    final t = context.or.text;
    final phone = context.or.metrics.isMobileLayout;
    Widget content(bool on) => TweenAnimationBuilder<double>(
      tween: Tween(end: on ? 1 : 0),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: t.body.copyWith(
              color: Colors.white.withValues(alpha: 0.9 + 0.1 * v),
              fontSize: 17,
              fontWeight: FontWeight.w500,
              letterSpacing: 1 + 0.5 * v,
              height: 1.2,
              shadows: [Shadow(color: Colors.black.withValues(alpha: 0.28 - 0.1 * v), blurRadius: 6, offset: const Offset(0, 1))],
            ),
          ),
          // The arrow slides out on hover.
          SizedBox(width: 18 + 10 * v),
          phone
              ? const Icon(ORDeviceCenterIcons.chevronRight, color: Colors.white, size: 20)
              : CustomPaint(
                  size: const Size(18, 14),
                  painter: _ArrowPainter(Colors.white.withValues(alpha: 0.9 + 0.1 * v)),
                ),
          SizedBox(width: 10 - 10 * v),
        ],
      ),
    );
    return ORPressable(
      onTap: onTap,
      semanticLabel: label,
      builder: (context, s) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: ORSpace.lg, vertical: ORSpace.sm),
        child: content(active ?? s.hovered),
      ),
    );
  }
}

/// A thin "→".
class _ArrowPainter extends CustomPainter {
  _ArrowPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final y = size.height / 2;
    canvas.drawLine(Offset(1, y), Offset(size.width - 1, y), p);
    canvas.drawPath(
      Path()
        ..moveTo(size.width - 6, y - 5)
        ..lineTo(size.width - 1, y)
        ..lineTo(size.width - 6, y + 5),
      p,
    );
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.color != color;
}

/// Row of actions separated by hairlines. [stacked] puts the icon above the
/// label (phones); otherwise icon and label sit side by side (desktop).
class ORActionBar extends StatelessWidget {
  const ORActionBar({super.key, required this.actions, this.stacked = false});

  final List<ORAction> actions;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final c = context.or.colors;
    final t = context.or.text;
    final children = <Widget>[];
    for (var i = 0; i < actions.length; i++) {
      final a = actions[i];
      if (i > 0) children.add(const ORDivider(vertical: true, indent: ORSpace.md));
      final item = ORPressable(
        onTap: a.onTap,
        semanticLabel: a.label,
        builder: (context, s) {
          final color = s.enabled ? c.textPrimary : c.textTertiary;
          final iconSize = stacked ? 24.0 : 20.0;
          final icon = Icon(
            a.icon,
            size: iconSize,
            opticalSize: AppIcons.opticalSizeFor(iconSize),
            color: color,
          );
          return TweenAnimationBuilder<double>(
            tween: Tween(end: s.pressed ? 1.0 : s.hovered ? 0.5 : 0.0),
            duration: ORMotion.fast,
            builder: (context, k, child) => Container(
              color: k <= 0.5
                  ? Color.lerp(Colors.transparent, c.hover, k * 2)
                  : Color.lerp(c.hover, c.pressed, (k - 0.5) * 2),
              padding: EdgeInsets.symmetric(vertical: stacked ? ORSpace.md : ORSpace.md + 2, horizontal: stacked ? ORSpace.sm : ORSpace.md),
              child: child,
            ),
            child: a.iconOnly
                ? Center(child: icon)
                : stacked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      icon,
                      const SizedBox(height: ORSpace.xs + 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          a.label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                          style: t.body.copyWith(color: color, fontSize: 13),
                        ),
                      ),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      icon,
                      const SizedBox(width: ORSpace.sm),
                      Flexible(
                        child: Text(
                          a.label,
                          overflow: TextOverflow.ellipsis,
                          style: t.body.copyWith(color: color, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
          );
        },
      );
      children.add(a.iconOnly && !stacked ? SizedBox(width: 64, child: item) : Expanded(child: item));
    }
    return IntrinsicHeight(child: Row(children: children));
  }
}

/// Device row for lists (phone device list, "all devices" page).
class ORDeviceRow extends StatelessWidget {
  const ORDeviceRow({
    super.key,
    required this.name,
    required this.platform,
    required this.presence,
    this.subtitle,
    this.tag,
    this.onTap,
    this.trailing,
  });

  final String name;
  final ORDevicePlatform platform;
  final ORPresence presence;
  final String? subtitle;
  final String? tag;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.or.colors;
    final t = context.or.text;
    final m = context.or.metrics;
    final offline = presence == ORPresence.offline;
    return ORPressable(
      onTap: onTap,
      semanticLabel: name,
      builder: (context, s) => TweenAnimationBuilder<double>(
        tween: Tween(end: s.pressed ? 1.0 : s.hovered ? 0.5 : 0.0),
        duration: ORMotion.fast,
        builder: (context, k, child) => Container(
          constraints: BoxConstraints(minHeight: m.listRowHeight),
          padding: EdgeInsets.symmetric(horizontal: m.isMobileLayout ? 14 : ORSpace.lg, vertical: m.isMobileLayout ? ORSpace.xs : ORSpace.sm),
          color: k <= 0.5
              ? Color.lerp(Colors.transparent, c.hover, k * 2)
              : Color.lerp(c.hover, c.pressed, (k - 0.5) * 2),
          child: child,
        ),
        child: Row(
          children: [
            ORPlatformIcon(platform: platform, size: 28, muted: offline),
            SizedBox(width: m.isMobileLayout ? ORSpace.md - 1 : ORSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyStrong.copyWith(
                            color: offline ? c.textSecondary : c.textPrimary,
                            fontSize: m.isMobileLayout ? 15 : 14,
                            fontWeight: m.isMobileLayout ? FontWeight.w400 : t.bodyStrong.fontWeight,
                          ),
                        ),
                      ),
                      if (tag != null) ...[const SizedBox(width: ORSpace.sm - 2), ORTag(label: tag!, accent: true)],
                    ],
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        if (!offline) ...[ORPresenceDot(presence: presence, size: 6), const SizedBox(width: 5)],
                        Flexible(
                          child: Text(
                            subtitle!,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: t.caption,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            trailing ?? Icon(AppIcons.chevronRight, size: 20, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}

/// Dashed placeholder tile used for "add" slots (快速启动 · 添加).
class ORAddTile extends StatelessWidget {
  const ORAddTile({super.key, required this.label, this.onTap, this.height = 160});

  final String label;
  final VoidCallback? onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.or.colors;
    final t = context.or.text;
    return ORPressable(
      onTap: onTap,
      semanticLabel: label,
      builder: (context, s) => CustomPaint(
        painter: _DashedBorderPainter(color: s.hovered ? c.accent : c.border, radius: context.or.metrics.cardRadius),
        child: SizedBox(
          height: height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(end: s.hovered ? 1.0 : 0.0),
                duration: ORMotion.fast,
                builder: (context, k, child) => Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Color.lerp(c.surfaceMuted, c.accentSoft, k),
                    shape: BoxShape.circle,
                  ),
                  child: child,
                ),
                child: Icon(ORDeviceCenterIcons.add, color: s.hovered ? c.accent : c.textSecondary),
              ),
              const SizedBox(height: ORSpace.sm),
              Text(label, style: t.label),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius((Offset.zero & size).deflate(0.5), Radius.circular(radius));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final metric in (Path()..addRRect(rrect)).computeMetrics()) {
      for (double d = 0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color || old.radius != radius;
}

/// Phone device card: wallpaper thumbnail with a status pill on the left,
/// name and platform tile on the right, chevron at the end. Offline devices
/// show no pill and muted text.
class ORDeviceThumbCard extends StatelessWidget {
  const ORDeviceThumbCard({
    super.key,
    required this.name,
    required this.platform,
    this.presence = ORPresence.online,
    this.statusLabel,
    this.wallpaper,
    this.wallpaperSeed = 0,
    this.expectsWallpaper = false,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.vertical = false,
  });

  final bool vertical;
  final String name;
  final ORDevicePlatform platform;
  final ORPresence presence;

  /// Text in the pill on the thumbnail ("在线"); hidden when offline.
  final String? statusLabel;
  final ImageProvider? wallpaper;
  final int wallpaperSeed;
  final bool expectsWallpaper;

  /// Extra widget after the platform icon, e.g. a "本机" tag.
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.or.colors;
    final t = context.or.text;
    final offline = presence == ORPresence.offline;
    final cover = ORWallpaper(image: wallpaper, seed: wallpaperSeed, expected: expectsWallpaper);
    // Desaturate both downloaded wallpapers and generated fallbacks. Compress
    // luminance to keep the offline cover quieter than adjacent active cards.
    final lift = c.brightness == Brightness.dark ? 8.0 : 24.0;
    final thumbnail = AspectRatio(
      aspectRatio: vertical ? 16 / 9.6 : 1.72,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (offline)
            ColorFiltered(
              colorFilter: ColorFilter.matrix([
                for (var i = 0; i < 3; i++) ...[0.16, 0.54, 0.06, 0, lift],
                0,
                0,
                0,
                1,
                0,
              ]),
              child: cover,
            )
          else
            cover,
          if (!offline && statusLabel != null)
            Positioned(
              left: 4,
              top: 4,
              child: ORStatusPill(label: statusLabel!, presence: presence, dense: true),
            ),
        ],
      ),
    );
    return ORCard(
      onTap: onTap,
      onLongPress: onLongPress,
      padding: EdgeInsets.zero,
      clip: true,
      radius: ORRadius.md,
      child: vertical
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                thumbnail,
                Padding(
                  padding: const EdgeInsets.all(ORSpace.md),
                  child: Row(
                    children: [
                      ORPlatformIcon(platform: platform, size: 18, muted: offline),
                      const SizedBox(width: ORSpace.sm),
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyStrong.copyWith(color: offline ? c.textTertiary : c.textPrimary),
                        ),
                      ),
                      if (trailing != null) Flexible(child: trailing!),
                      Icon(AppIcons.chevronRight, color: c.textTertiary),
                    ],
                  ),
                ),
              ],
            )
          : SizedBox(
              height: 72,
              child: Row(
                children: [
                  thumbnail,
                  const SizedBox(width: ORSpace.lg),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.headline.copyWith(
                            fontWeight: FontWeight.w400,
                            fontSize: 15,
                            color: offline ? c.textTertiary : c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: ORSpace.xs),
                        Row(
                          children: [
                            ORPlatformIcon(platform: platform, size: 16, muted: offline),
                            if (trailing != null) ...[
                              const SizedBox(width: ORSpace.sm),
                              Flexible(child: trailing!),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: ORSpace.md),
                    child: Icon(
                      ORDeviceCenterIconScope.of(context)
                          ? ORDeviceCenterIcons.chevronRight
                          : AppIcons.chevronRight,
                      color: c.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Full-width card that is just a centred label, used for "进入设备主页" /
/// "删除设备" on phone detail pages.
class ORCardButton extends StatelessWidget {
  const ORCardButton({super.key, required this.label, this.onTap, this.destructive = false});
  final String label;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = context.or.colors;
    return ORCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: ORSpace.lg + 2),
      radius: ORRadius.lg + 2,
      child: Center(
        child: Text(
          label,
          style: context.or.text.headline.copyWith(
            fontWeight: FontWeight.w400,
            color: destructive ? c.danger : c.accent,
          ),
        ),
      ),
    );
  }
}
