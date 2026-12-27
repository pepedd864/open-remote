// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

package agent

import (
	"testing"
	"time"
)

// A direct-path picture must never be released faster than 1.25x the current
// wire rate; the old shortcut blasted whole keyframes at 100-200 Mbps and
// overflowed phone/Wi-Fi receive buffers.
func TestDirectPicturePacingIsBoundedByPathRate(t *testing.T) {
	now := time.Unix(1000, 0)
	cases := []struct {
		name    string
		rate    int
		demand  int
		ack     int
		cost    int
		minSpan time.Duration
		maxSpan time.Duration
	}{
		{"keyframe at 30M", 30_000_000, 8_000_000, 30_000_000, 300 << 10, 55 * time.Millisecond, 70 * time.Millisecond},
		{"keyframe at 8M", 8_000_000, 5_000_000, 8_000_000, 300 << 10, 220 * time.Millisecond, 260 * time.Millisecond},
		{"small frame at 1M", 1_000_000, 900_000, 1_000_000, 40 << 10, 70 * time.Millisecond, 95 * time.Millisecond},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			p := &senderPacer{rate: tc.rate, demandBps: tc.demand, ackBps: tc.ack}
			au := &senderAU{cost: tc.cost}
			if delay := au.packetDelay(now, p); delay != 0 {
				t.Fatalf("first packet delay = %v, want 0", delay)
			}
			if au.span < tc.minSpan || au.span > tc.maxSpan {
				t.Fatalf("span = %v, want within [%v, %v]", au.span, tc.minSpan, tc.maxSpan)
			}
			if au.firstOut != now {
				t.Fatalf("firstOut = %v, want %v", au.firstOut, now)
			}
			// Halfway through the cumulative wire bytes, the next packet waits
			// for the remaining half of the span.
			au.started = true
			au.sentCost = tc.cost / 2
			half := now.Add(au.span / 2)
			if delay := au.packetDelay(half, p); delay > time.Millisecond || delay < -time.Millisecond {
				t.Fatalf("mid-frame delay = %v, want ~0", delay)
			}
			if delay := au.packetDelay(now, p); delay != au.span/2 {
				t.Fatalf("frame-start delay = %v, want %v", delay, au.span/2)
			}
		})
	}
}

// Admitted frames must still finish inside their pacer deadlines at the
// capped pacing speed, otherwise keyframes expire and the stream loops on
// blurry references.
func TestCappedPacingFitsRecoveryDeadline(t *testing.T) {
	now := time.Unix(1000, 0)
	for _, rate := range []int{2_000_000, 8_000_000, 20_000_000, 30_000_000} {
		p := &senderPacer{rate: rate, demandBps: rate / 2, ackBps: rate}
		limit := min(senderRecoveryMaxBytes, int(85*int64(rate)*senderRecoveryDeadline.Milliseconds()/800_000))
		au := &senderAU{cost: limit, idr: true}
		au.packetDelay(now, p)
		if au.span >= senderRecoveryDeadline*85/100 {
			t.Fatalf("rate %d: span %v leaves no margin inside %v", rate, au.span, senderRecoveryDeadline)
		}
		deltaLimit := int(int64(rate) * senderVideoDeadline.Milliseconds() / 8000)
		delta := &senderAU{cost: deltaLimit}
		delta.packetDelay(now, p)
		if delta.span >= senderVideoDeadline*90/100 {
			t.Fatalf("rate %d: delta span %v too close to %v", rate, delta.span, senderVideoDeadline)
		}
	}
}
