// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

// Standalone Windows test: cl /std:c++20 /EHsc remote_headless_display_test.cpp
// No driver, display changes, Flutter runtime or wall-clock sleeps.
#include "remote_display.h"

#include <cassert>

using namespace openremote_native::virtual_display;
using namespace std::chrono_literals;

int main() {
  const std::chrono::steady_clock::time_point start{};
  Screen main_screen{};
  main_screen.managed = main_screen.primary = true;
  main_screen.device = L"primary";
  auto spare = main_screen;
  spare.primary = false;
  spare.device = L"spare";
  const std::vector<Screen> expanded{main_screen, spare, spare, spare};

  HeadlessStartup startup;
  assert(!startup.ShouldTrim(main_screen, expanded, start));  // Pre-existing desktop.
  startup.Start(main_screen, start);
  assert(!startup.ShouldTrim(main_screen, {main_screen}, start + 900ms));
  assert(startup.ShouldTrim(main_screen, expanded, start + 1500ms));
  assert(!startup.ShouldTrim(main_screen, {main_screen}, start + 3s));
  assert(startup.ShouldTrim(main_screen, expanded, start + 4500ms));  // Windows re-expanded it.
  assert(startup.ShouldTrim(main_screen, expanded, start + 6s));
  assert(!startup.ShouldTrim(main_screen, expanded, start + 7500ms));  // Bounded retries.

  startup.Start(main_screen, start);
  startup.Cancel();  // Explicit layout change.
  assert(!startup.ShouldTrim(main_screen, expanded, start + 2s));
  startup.Start(main_screen, start);
  assert(!startup.ShouldTrim(main_screen, {main_screen, Screen{}}, start + 1s));
  assert(!startup.ShouldTrim(main_screen, expanded, start + 2s));
  startup.Start(main_screen, start);
  assert(!startup.ShouldTrim(spare, expanded, start + 1s));
  startup.Start(main_screen, start);
  assert(!startup.ShouldTrim(main_screen, expanded, start + 16s));

  // The CCD snapshot can change between the inventory and the worker.
  std::vector<DISPLAYCONFIG_MODE_INFO> modes(4);
  std::vector<DISPLAYCONFIG_PATH_INFO> paths(4);
  for (UINT32 i = 0; i < 4; ++i) {
    paths[i].sourceInfo.id = paths[i].sourceInfo.modeInfoIdx = i;
    modes[i].infoType = DISPLAYCONFIG_MODE_INFO_TYPE_SOURCE;
    modes[i].sourceMode.position.x = (static_cast<LONG>(i) - 2) * 1920;
  }
  auto keep = [&](int foreign = -1) {
    return KeepHeadlessPrimary(paths, modes, main_screen.device,
        [foreign](const auto& path, bool strict) {
          return strict && static_cast<int>(path.sourceInfo.id) != foreign;
        },
        [](const auto& source) { return source.id == 2 ? L"primary" : L"other"; });
  };
  assert(!keep(3));  // Physical or foreign output arrived.
  paths[3].sourceInfo.modeInfoIdx = DISPLAYCONFIG_PATH_MODE_IDX_INVALID;
  assert(!keep());
  paths[3].sourceInfo.modeInfoIdx = 3;
  modes[0].sourceMode.position.x = 0;
  assert(!keep());  // Ambiguous primary.
  modes[2].sourceMode.position.x = 1920;
  assert(!keep());  // The primary changed.
  assert(paths.size() == 4);
  modes[0].sourceMode.position.x = -3840;
  modes[2].sourceMode.position.x = 0;
  assert(keep());
  assert(paths.size() == 1 && paths.front().sourceInfo.id == 2);
  assert(!keep());  // Never detach the last path.
}
