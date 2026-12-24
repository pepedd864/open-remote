// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:openremote_app/pages/phone_session.dart';
import 'package:openremote_app/pages/session/remote_models.dart';
import 'package:openremote_ui/openremote_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('openremote_native/remote');
const _failed = {'kind': 'video-decoder-unavailable', 'codec': 'h265'};
const _frame = {'kind': 'video-size', 'width': 1920, 'height': 1080};

Map<String, Object?> _options({bool avc = true, String preference = 'auto'}) =>
    {
      'kind': 'codec-options',
      'codec': 'h265',
      'codecPreference': preference,
      'codecs': [
        {'codec': 'h265', 'hardware': true},
        if (avc) {'codec': 'h264', 'hardware': true},
      ],
    };

class _Session {
  _Session(this.tester);
  final WidgetTester tester;
  final commands = <Map>[];
  final formats = <Map>[];
  int frames = 0;

  Future<void> open({TargetPlatform platform = TargetPlatform.android}) async {
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(430, 930);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'viewerStart') {
        return {'id': 'decoder-test', 'textureId': 1};
      }
      if (call.method == 'viewerQuality') {
        final command = (call.arguments as Map)['command'] as Map;
        if (command['kind'] == 'video-codec-set') commands.add(command);
        if (command['kind'] == 'video-format-set') formats.add(command);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    await tester.pumpWidget(
      MaterialApp(
        theme: ORTheme.build(brightness: Brightness.dark),
        home: PhoneSessionPage(
          deviceName: 'Test PC',
          remote: RemoteTarget(
            server: 'https://remote.example.com',
            token: 'test',
            source: 'phone',
            target: 'pc',
            platform: 'windows',
          ),
          onFirstFrame: () => frames++,
        ),
      ),
    );
    await tester.pump();
    await event({'kind': 'accepted', 'mode': 'control'});
    await event({'kind': 'state', 'state': 'connected'});
  }

  Future<void> event(Map<String, Object?> e) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('viewerEvent', {'id': 'decoder-test', 'event': e}),
      ),
      (_) {},
    );
    await tester.pump();
  }

  Future<void> close() => tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  for (final first in [true, false]) {
    testWidgets(
      'HEVC startup failure requests AVC once, failure first=$first',
      (tester) async {
        final session = _Session(tester);
        await session.open();
        await session.event(first ? _failed : _options());
        expect(session.commands, isEmpty);
        await session.event(first ? _options() : _failed);
        final command = session.commands.single;
        expect(command['codec'], 'h264');
        await session.event(_failed);
        await session.event({
          'kind': 'codec-applied',
          'id': command['id'],
          'codec': 'h264',
          'codecPreference': 'h264',
        });
        await session.event(_frame);
        expect(session.frames, 1);
        expect(session.commands, hasLength(1));
        await session.close();
      },
    );
  }

  testWidgets('an unsuccessful AVC fallback does not start a retry loop', (
    tester,
  ) async {
    final session = _Session(tester);
    await session.open();
    await session.event(_options());
    await session.event(_failed);
    await session.event({
      'kind': 'codec-error',
      'id': session.commands.single['id'],
      'codec': 'h265',
    });
    await session.event(_options());
    await session.event(_failed);
    expect(session.commands, hasLength(1));
    await session.close();
  });

  testWidgets('a first frame cancels fallback while waiting for codecs', (
    tester,
  ) async {
    final session = _Session(tester);
    await session.open();
    await session.event(_failed);
    await session.event(_frame);
    await session.event(_options());
    expect(session.frames, 1);
    expect(session.commands, isEmpty);
    await session.close();
  });

  for (final forced in [false, true]) {
    testWidgets(
      'wait for the format change and respect a new HEVC choice, forced=$forced',
      (tester) async {
        final session = _Session(tester);
        await session.open();
        await session.event({
          'kind': 'quality-ready',
          'videoFormat': true,
          'limitWidth': 1280,
          'limitHeight': 720,
          'fps': 30,
        });
        final format = session.formats.single;
        await session.event(_options());
        await session.event(_failed);
        expect(session.commands, isEmpty);

        if (forced) await session.event(_options(preference: 'h265'));
        await session.event({'kind': 'video-applied', 'id': 'old-request'});
        expect(session.commands, isEmpty);
        await session.event({
          'kind': 'video-applied',
          'id': format['id'],
          'limitWidth': format['limitWidth'],
          'limitHeight': format['limitHeight'],
          'fps': format['fps'],
        });
        if (forced) {
          expect(session.commands, isEmpty);
        } else {
          expect(session.commands.single['codec'], 'h264');
        }
        expect(session.formats, hasLength(1));
        await session.close();
      },
    );
  }

  testWidgets('defer the fallback until the viewer is in the foreground', (
    tester,
  ) async {
    final session = _Session(tester);
    await session.open();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await session.event(_options());
    await session.event(_failed);
    expect(session.commands, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(session.commands.single['codec'], 'h264');
    await session.close();
  });

  for (final scenario in [
    'streaming',
    'forced',
    'no AVC',
    'iOS',
    'network delay',
  ]) {
    testWidgets('leave the codec unchanged for $scenario', (tester) async {
      final session = _Session(tester);
      await session.open(
        platform: scenario == 'iOS'
            ? TargetPlatform.iOS
            : TargetPlatform.android,
      );
      await session.event(
        _options(
          avc: scenario != 'no AVC',
          preference: scenario == 'forced' ? 'h265' : 'auto',
        ),
      );
      if (scenario == 'streaming') await session.event(_frame);
      if (scenario != 'network delay') await session.event(_failed);
      await tester.pump(const Duration(seconds: 2));
      expect(session.commands, isEmpty);
      await session.close();
    });
  }
}
