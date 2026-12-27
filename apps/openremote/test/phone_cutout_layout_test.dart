// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

import 'dart:convert';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openremote_app/pages/phone_session.dart';
import 'package:openremote_app/pages/session/network_overlay.dart';
import 'package:openremote_app/pages/session/remote_models.dart';
import 'package:openremote_ui/openremote_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const landscapePhone = Size(852, 393);
  const portraitPhone = Size(393, 852);
  const landscapeIPad = Size(1194, 834);

  Future<void> pumpSession(
    WidgetTester tester, {
    required Size size,
    required FakeViewPadding viewPadding,
    FakeViewPadding? padding,
    bool landscape = false,
    TargetPlatform platform = TargetPlatform.android,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewPadding = viewPadding;
    tester.view.padding = padding ?? viewPadding;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: ORTheme.build(brightness: Brightness.dark),
        home: PhoneSessionPage(deviceName: 'Cutout Test', landscape: landscape),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> toggleAvoidObstructionsViaUi(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(ORSessionDock),
        matching: find.byIcon(AppIcons.tune),
      ),
    );
    await tester.pumpAndSettle();

    final controls = find.byKey(const ValueKey('session-panel-controls'));
    final more = find.descendant(of: controls, matching: find.text('More'));
    if (more.hitTestable().evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        more.hitTestable(),
        140,
        scrollable: find
            .descendant(of: controls, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(more);
    await tester.pumpAndSettle();

    final morePanel = find.byKey(const ValueKey('session-panel-more'));
    final advanced = find.descendant(
      of: morePanel,
      matching: find.text('Advanced options'),
    );
    if (advanced.hitTestable().evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        advanced.hitTestable(),
        140,
        scrollable: find
            .descendant(of: morePanel, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
    }
    await tester.tap(advanced);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Avoid screen cutouts'));
    await tester.pumpAndSettle();
  }

  test('sessionObstructionInsets respects both sides, top, iPad and off switch', () {
    expect(
      sessionObstructionInsets(
        padding: EdgeInsets.zero,
        viewPadding: const EdgeInsets.only(left: 44),
        landscape: true,
        avoidObstructions: true,
      ),
      const EdgeInsets.fromLTRB(44, 0, 0, 0),
    );
    expect(
      sessionObstructionInsets(
        padding: EdgeInsets.zero,
        viewPadding: const EdgeInsets.only(right: 44),
        landscape: true,
        avoidObstructions: true,
      ),
      const EdgeInsets.fromLTRB(0, 0, 44, 0),
    );
    expect(
      sessionObstructionInsets(
        padding: const EdgeInsets.fromLTRB(59, 0, 59, 21),
        viewPadding: const EdgeInsets.fromLTRB(59, 0, 59, 21),
        landscape: true,
        avoidObstructions: true,
      ),
      const EdgeInsets.fromLTRB(59, 0, 59, 0),
    );
    // iPad landscape: no cutout, only bottom home indicator -> zero wasted space.
    expect(
      sessionObstructionInsets(
        padding: const EdgeInsets.only(bottom: 20),
        viewPadding: const EdgeInsets.only(bottom: 20),
        landscape: true,
        avoidObstructions: true,
      ),
      EdgeInsets.zero,
    );
    // Portrait top cutout is avoided; bottom is cleared by the bottom dock SafeArea.
    expect(
      sessionObstructionInsets(
        padding: const EdgeInsets.only(top: 59, bottom: 34),
        viewPadding: const EdgeInsets.only(top: 59, bottom: 34),
        landscape: false,
        avoidObstructions: true,
      ),
      const EdgeInsets.fromLTRB(0, 59, 0, 0),
    );
    // Switch OFF: neither left, right, nor top is avoided.
    expect(
      sessionObstructionInsets(
        padding: const EdgeInsets.fromLTRB(59, 59, 59, 34),
        viewPadding: const EdgeInsets.fromLTRB(59, 59, 59, 34),
        landscape: true,
        avoidObstructions: false,
      ),
      EdgeInsets.zero,
    );
  });

  testWidgets('landscape left cutout avoids left side and keeps dock at right edge', (
    tester,
  ) async {
    await pumpSession(
      tester,
      size: landscapePhone,
      viewPadding: const FakeViewPadding(left: 44),
      landscape: true,
    );

    final viewport = tester.getRect(
      find.byKey(const ValueKey('phone-session-viewport')),
    );
    final dock = tester.getRect(find.byType(ORSessionDock));
    final picture = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('phone-session-viewport')),
        matching: find.byType(ORWallpaper),
      ),
    );

    expect(viewport.left, 44);
    expect(viewport.right, landscapePhone.width);
    expect(viewport.top, 0);
    expect(viewport.bottom, landscapePhone.height);
    expect(dock.right, landscapePhone.width);
    expect(picture.center.dx, closeTo(viewport.center.dx, 0.5));
    expect(picture.center.dy, closeTo(viewport.center.dy, 0.5));
  });

  testWidgets(
    'landscape right cutout avoids right side and keeps dock & side panel inside right safe area',
    (tester) async {
      await pumpSession(
        tester,
        size: landscapePhone,
        viewPadding: const FakeViewPadding(right: 48),
        landscape: true,
      );

      final viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      final dock = tester.getRect(find.byType(ORSessionDock));
      final picture = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('phone-session-viewport')),
          matching: find.byType(ORWallpaper),
        ),
      );

      expect(viewport.left, 0);
      expect(viewport.right, landscapePhone.width - 48);
      expect(dock.right, landscapePhone.width - 48);
      expect(picture.right, lessThanOrEqualTo(landscapePhone.width - 48));
      expect(picture.center.dx, closeTo(viewport.center.dx, 0.5));
      expect(picture.center.dy, closeTo(viewport.center.dy, 0.5));

      // Open side operations panel and confirm it stays left of the dock (inside safe area).
      await tester.tap(
        find.descendant(
          of: find.byType(ORSessionDock),
          matching: find.byIcon(AppIcons.tune),
        ),
      );
      await tester.pumpAndSettle();
      final panelList = tester.getRect(
        find.byKey(const ValueKey('session-panel-controls')),
      );
      expect(panelList.right, lessThanOrEqualTo(dock.left + 0.5));
    },
  );

  testWidgets(
    'landscape updates immediately on 180° flip and iPhone Dynamic Island',
    (tester) async {
      await pumpSession(
        tester,
        size: landscapePhone,
        viewPadding: const FakeViewPadding(left: 52),
        landscape: true,
      );

      var viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      var dock = tester.getRect(find.byType(ORSessionDock));
      expect(viewport.left, 52);
      expect(viewport.right, landscapePhone.width);
      expect(dock.right, landscapePhone.width);

      // Flip 180°: cutout moves from left to right (same landscape physicalSize).
      const rightCutout = FakeViewPadding(right: 52);
      tester.view.viewPadding = rightCutout;
      tester.view.padding = rightCutout;
      await tester.pump();

      viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      dock = tester.getRect(find.byType(ORSessionDock));
      expect(viewport.left, 0);
      expect(viewport.right, landscapePhone.width - 52);
      expect(dock.right, landscapePhone.width - 52);

      // iPhone Dynamic Island (symmetric left & right 59, bottom home indicator 21).
      const dynamicIsland = FakeViewPadding(left: 59, right: 59, bottom: 21);
      tester.view.viewPadding = dynamicIsland;
      tester.view.padding = dynamicIsland;
      await tester.pump();

      viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      dock = tester.getRect(find.byType(ORSessionDock));
      expect(viewport.left, 59);
      expect(viewport.right, landscapePhone.width - 59);
      expect(viewport.bottom, landscapePhone.height);
      expect(dock.right, landscapePhone.width - 59);
    },
  );

  testWidgets(
    'portrait avoids top cutout and keeps bottom dock above bottom safe area',
    (tester) async {
      await pumpSession(
        tester,
        size: portraitPhone,
        viewPadding: const FakeViewPadding(top: 59, bottom: 34),
        landscape: false,
        platform: TargetPlatform.iOS,
      );

      final viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      final dock = tester.getRect(find.byType(ORSessionDock));
      final opsButton = tester.getRect(
        find.descendant(
          of: find.byType(ORSessionDock),
          matching: find.byIcon(AppIcons.tune),
        ),
      );

      expect(viewport.left, 0);
      expect(viewport.right, portraitPhone.width);
      expect(viewport.top, 59);
      expect(viewport.bottom, lessThanOrEqualTo(dock.top + 0.5));
      expect(dock.bottom, portraitPhone.height);
      expect(dock.height, closeTo(68 + 34, 0.5));
      expect(opsButton.bottom, lessThanOrEqualTo(portraitPhone.height - 34));
    },
  );

  testWidgets(
    'turning off avoidObstructions goes edge to edge with dock and panel flush to the right edge',
    (tester) async {
      await pumpSession(
        tester,
        size: landscapePhone,
        viewPadding: const FakeViewPadding(left: 44, right: 59, bottom: 21),
        landscape: true,
        platform: TargetPlatform.iOS,
      );

      // Initially ON: avoids both left (44) and right (59).
      var viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      var dock = tester.getRect(find.byType(ORSessionDock));
      expect(viewport.left, 44);
      expect(viewport.right, landscapePhone.width - 59);
      expect(dock.right, landscapePhone.width - 59);

      // Toggle OFF via UI.
      await toggleAvoidObstructionsViaUi(tester);

      viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      dock = tester.getRect(find.byType(ORSessionDock));
      expect(viewport.left, 0);
      expect(viewport.right, landscapePhone.width);
      expect(viewport.top, 0);
      expect(viewport.bottom, landscapePhone.height);
      // The dock hugs the physical right edge instead of leaving a cutout strip.
      expect(dock.right, landscapePhone.width);
      expect(dock.right - dock.left, closeTo(dock.height / 5, 0.5));

      // The side panel (still open from the toggle flow) also hugs the right
      // edge beside the dock.
      final panel = tester.getRect(
        find.byKey(const ValueKey('operations-side')),
      );
      expect(panel.right, dock.left);
      expect(panel.top, 0);
      expect(panel.bottom, landscapePhone.height);
    },
  );

  testWidgets(
    'edge to edge on a phone keeps the full-height dock flush with the right edge',
    (tester) async {
      const phone = Size(590, 330);
      await pumpSession(
        tester,
        size: phone,
        viewPadding: const FakeViewPadding(right: 48),
        landscape: true,
      );
      // Avoidance ON: the dock stops short of the right cutout.
      expect(tester.getRect(find.byType(ORSessionDock)).right, phone.width - 48);

      await toggleAvoidObstructionsViaUi(tester);
      final dock = tester.getRect(find.byType(ORSessionDock));
      expect(dock.right, phone.width);
      expect(dock.top, 0);
      expect(dock.bottom, phone.height);
      expect(dock.width, closeTo(phone.height / 5, 0.5));
    },
  );

testWidgets(
    'edge to edge live session pins dock and HUD to the screen edges on either landscape flip',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const remote = RemoteTarget(
        server: 'https://remote.example.com',
        token: 'test',
        source: 'source',
        target: 'target',
        platform: 'windows',
      );
      final optionsKey =
          'session.host.phone.${jsonEncode([remote.server, 'device', remote.target])}.options';
      SharedPreferences.setMockInitialValues({
        optionsKey: jsonEncode({'avoidObstructions': false, 'stats': true}),
      });
      tester.view.physicalSize = landscapePhone;
      tester.view.devicePixelRatio = 1.0;
      tester.view.viewPadding = const FakeViewPadding(left: 44);
      tester.view.padding = const FakeViewPadding(left: 44);
      addTearDown(tester.view.reset);

      const channel = MethodChannel('openremote_native/remote');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'viewerStart') {
          return {'id': 'edge-to-edge', 'textureId': 1};
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ORTheme.build(brightness: Brightness.dark),
          home: const PhoneSessionPage(
            deviceName: 'Edge Test',
            landscape: true,
            remote: remote,
          ),
        ),
      );
      await tester.pump();
      for (final event in [
        {'kind': 'accepted', 'mode': 'control'},
        {'kind': 'video-size', 'width': 1920, 'height': 1080},
      ]) {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('viewerEvent', {'id': 'edge-to-edge', 'event': event}),
          ),
          (_) {},
        );
        await tester.pump();
      }
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      final viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      expect(viewport, Rect.fromLTWH(0, 0, landscapePhone.width, landscapePhone.height));
      expect(tester.getRect(find.byType(ORSessionDock)).right, landscapePhone.width);
      final hud = tester.getRect(find.byType(SessionNetworkOverlay));
      expect(hud.left, 0);
      expect(hud.top, 0);

      // Flip 180°: the cutout moves to the right; both stay flush.
      tester.view.viewPadding = const FakeViewPadding(right: 48);
      tester.view.padding = const FakeViewPadding(right: 48);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(ORSessionDock)).right, landscapePhone.width);
      final flipped = tester.getRect(find.byType(SessionNetworkOverlay));
      expect(flipped.left, 0);
      expect(flipped.top, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'turning off avoidObstructions in portrait lets picture reach top edge',
    (tester) async {
      await pumpSession(
        tester,
        size: portraitPhone,
        viewPadding: const FakeViewPadding(top: 59, bottom: 34),
        landscape: false,
        platform: TargetPlatform.iOS,
      );

      expect(
        tester.getRect(find.byKey(const ValueKey('phone-session-viewport'))).top,
        59,
      );

      await toggleAvoidObstructionsViaUi(tester);

      final viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      expect(viewport.top, 0);
      expect(viewport.left, 0);
      expect(viewport.right, portraitPhone.width);
    },
  );

  testWidgets(
    'iPad without cutout has zero extra horizontal or vertical blank space',
    (tester) async {
      await pumpSession(
        tester,
        size: landscapeIPad,
        viewPadding: const FakeViewPadding(bottom: 20),
        landscape: true,
        platform: TargetPlatform.iOS,
      );

      final viewport = tester.getRect(
        find.byKey(const ValueKey('phone-session-viewport')),
      );
      final dock = tester.getRect(find.byType(ORSessionDock));

      expect(
        viewport,
        Rect.fromLTWH(0, 0, landscapeIPad.width, landscapeIPad.height),
      );
      expect(dock.right, landscapeIPad.width);
    },
  );

  for (final (name, size, radius, panelWidth) in [
    ('phone', landscapePhone, BorderRadius.zero, 310.0),
    ('tablet', landscapeIPad, BorderRadius.circular(28), 360.0),
  ]) {
    testWidgets('landscape $name uses its own dock shape and panel width', (tester) async {
      await pumpSession(
        tester,
        size: size,
        viewPadding: FakeViewPadding.zero,
        landscape: true,
      );
      final dock = find.byType(ORSessionDock);
      final glass = tester.widget<ORSessionGlass>(
        find.descendant(of: dock, matching: find.byType(ORSessionGlass)),
      );
      expect(glass.borderRadius, radius);
      await tester.tap(find.descendant(of: dock, matching: find.byIcon(AppIcons.tune)));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('operations-side'));
      expect(tester.getSize(panel).width, panelWidth);
      // A floating tablet panel keeps clear of the dock and the screen edges.
      final gap = name == 'tablet' ? ORSpace.md : 0.0;
      final panelRect = tester.getRect(panel);
      expect(tester.getRect(dock).left - panelRect.right, gap);
      expect(panelRect.top, gap);
      expect(size.height - panelRect.bottom, gap);
      final clip = tester.widget<ClipRRect>(
        find.ancestor(of: panel, matching: find.byType(ClipRRect)).first,
      );
      // The panel's edge beside the dock is rounded exactly when the dock is.
      expect((clip.borderRadius as BorderRadius).topRight, radius.topRight);
      expect((clip.borderRadius as BorderRadius).bottomRight, radius.bottomRight);
    });
  }

  testWidgets('portrait tablet floats the panel above the bottom dock', (tester) async {
    const size = Size(800, 1280);
    await pumpSession(
      tester,
      size: size,
      viewPadding: const FakeViewPadding(bottom: 20),
      landscape: false,
    );
    await tester.tap(
      find.descendant(of: find.byType(ORSessionDock), matching: find.byIcon(AppIcons.tune)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('operations-side')), findsNothing);
    final list = find.byKey(const ValueKey('session-panel-controls'));
    final panel = tester.getRect(
      find.ancestor(of: list, matching: find.byType(BackdropFilter)).first,
    );
    final dock = tester.getRect(find.byType(ORSessionDock));
    expect(dock.top - panel.bottom, ORSpace.md);
    expect(panel.center.dx, size.width / 2);
    // The quick buttons share the whole width.
    final tiles = find.descendant(of: list, matching: find.byType(ORActionTile));
    expect(tester.getRect(tiles.first).left - panel.left, ORSpace.md);
    expect(panel.right - tester.getRect(tiles.last).right, ORSpace.md);
    // Tapping the dock closes the panel.
    await tester.tapAt(dock.center);
    await tester.pumpAndSettle();
    expect(list, findsNothing);
  });
}
