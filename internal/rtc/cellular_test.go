// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

package rtc

import (
	"net"
	"testing"
)

func TestCellularInterfaceFlags(t *testing.T) {
	const up = net.FlagUp | net.FlagRunning
	const ptp = up | net.FlagPointToPoint
	for _, tt := range []struct {
		goos, name string
		flags      net.Flags
		want       bool
	}{
		{"ios", "pdp_ip0", ptp, true},
		{"ios", "pdp_ip1", ptp, true},
		{"ios", "pdp_ip10", ptp, true},
		{"ios", "pdp_ip0", up, true},
		{"ios", "pdp_ip1", net.FlagPointToPoint, false},
		{"ios", "pdp_ip", ptp, false},
		{"ios", "pdp_ip0foo", ptp, false},
		{"ios", "utun0", ptp, false},
		{"ios", "en0", up, true},
		{"ios", "ppp0", ptp, false},
		{"darwin", "pdp_ip0", ptp, false},
		{"android", "rmnet_data0", ptp, true},
		{"linux", "ppp0", ptp, false},
	} {
		got := !ignoredInterfaceName(tt.name) && allowInterfaceFlags(tt.goos, tt.name, tt.flags)
		if got != tt.want {
			t.Errorf("%s/%s flags=%v: got %v, want %v", tt.goos, tt.name, tt.flags, got, tt.want)
		}
	}
}
