// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

import 'package:material_ui/material_ui.dart';

import '../lan_ui.dart';

import 'package:openremote_ui/openremote_ui.dart';

import '../mock.dart';
import '../state.dart';
import '../strings.dart';
import '../device_actions.dart';

/// Hardware rows shown by the device info dialog (desktop) and page (phone).
List<(String, String)> deviceSpecs(S s, MockDevice d) {
  final details = d.remote?.details;
  final memory = details?.memoryBytes;
  final software = d.remote?.software;
  final appVersion = software?.version;
  final appBuild = software?.build;
  final unavailable = s.deviceSpecUnavailable;
  return [
    if (appVersion != null)
      (s.aboutVersion, appBuild == null ? appVersion : '$appVersion ($appBuild)'),
    if (d.platform == ORDevicePlatform.windows) (s.mainboard, details?.mainboard ?? unavailable),
    (s.cpu, details?.cpu ?? unavailable),
    (s.nic, details?.network ?? unavailable),
    (s.totalMemory, memory == null ? unavailable : '${(memory / (1 << 20)).round()} MiB'),
    (s.osVersion, details?.osVersion ?? (d.os.isEmpty ? s.platformName(d.platform) : d.os)),
    (s.gpu, details?.gpu ?? unavailable),
  ];
}

/// Phone device details with management actions below the hardware.
class DeviceInfoPage extends StatelessWidget {
  const DeviceInfoPage({super.key, required MockDevice device, this.onOpenHome}) : initial = device;

  /// The device as first opened. [build] follows later account updates.
  final MockDevice initial;
  final VoidCallback? onOpenHome;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final g = AppScope.of(context);
    final device = g.devices.firstWhere((d) => d.id == initial.id, orElse: () => initial);
    final serverVersion = g.serverCompatibility?.version;
    final c = context.or.colors;
    final t = context.or.text;
    final m = context.or.metrics;
    Widget kv(String k, String v, {bool chevron = false, VoidCallback? onTap}) => ORListRow(
      title: k,
      onTap: onTap,
      showChevron: chevron,
      trailing: Flexible(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 170),
          child: Text(
            v,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: t.body.copyWith(color: c.textSecondary),
          ),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: c.background,
      appBar: ORTopBar.page(title: Text(device.name)),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: EdgeInsets.fromLTRB(m.pagePadding, ORSpace.md, m.pagePadding, ORSpace.xxl),
              children: [
                ORListGroup(
                  children: [
                    kv(
                      s.deviceName,
                      device.name,
                      chevron: true,
                      onTap: () => showRenameDeviceDialog(context, device),
                    ),
                  ],
                ),
                const SizedBox(height: ORSpace.lg),
                ORListGroup(children: [for (final (k, v) in deviceSpecs(s, device)) kv(k, v)]),
                if (!g.lanOnly(device.id) && serverVersion != null)
                  kv(s.serverVersion, serverVersion),
                if (device.supportsRemoteControl) ...[
                  const SizedBox(height: ORSpace.lg),
                  ORCardButton(
                    label: s.openDeviceHome,
                    onTap: onOpenHome ?? () => Navigator.of(context).maybePop(),
                  ),
                ],
                if (!g.lanOnly(device.id)) ...[
                  const SizedBox(height: ORSpace.lg),
                  ORCardButton(
                    label: s.deleteDevice,
                    destructive: true,
                    onTap: () async {
                      if (await showDeleteDeviceDialog(context, device) && context.mounted) {
                        Navigator.of(context).popUntil((r) => r.isFirst);
                      }
                    },
                  ),
                ],
                if (lanDeviceAction(context, device, phone: true) case final action?) ...[
                  const SizedBox(height: ORSpace.lg),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: action,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
