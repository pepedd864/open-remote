// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

package agent

import (
	"bytes"
	"encoding/json"
	"strings"
	"testing"
	"time"

	"github.com/pepedd864/open-remote/internal/signal/proto"
)

func TestReferenceKeyRefreshAfterRamp(t *testing.T) {
	var buf bytes.Buffer
	s := &hostSession{
		connected:        true,
		profile:          proto.Profile{MaxBitrate: 30_000_000},
		workerMaxBitrate: 30_000_000,
		qualityCeiling:   30_000_000,
		events:           &eventWriter{out: json.NewEncoder(&buf)},
	}
	t0 := time.Now()
	keys := func() int {
		return strings.Count(buf.String(), `"kind":"keyframe"`)
	}
	s.noteConfirmedVideoRate(t0, 1_000_000)
	s.noteConfirmedVideoRate(t0.Add(time.Second), 10_000_000)
	if keys() != 0 {
		t.Fatalf("asked for keyframe before reaching ceiling: %s", buf.String())
	}
	s.noteConfirmedVideoRate(t0.Add(2*time.Second), 30_000_000)
	if keys() != 1 {
		t.Fatalf("want one keyframe at ceiling, got %d: %s", keys(), buf.String())
	}
	s.noteConfirmedVideoRate(t0.Add(3*time.Second), 30_000_000)
	if keys() != 1 {
		t.Fatalf("repeated confirmation asked again: %s", buf.String())
	}
	// A heavy-loss dip arms one refresh on recovery, no quicker than 3 s.
	s.noteConfirmedVideoRate(t0.Add(4*time.Second), 8_000_000)
	s.noteConfirmedVideoRate(t0.Add(4*time.Second+500*time.Millisecond), 30_000_000)
	if keys() != 1 {
		t.Fatalf("recovery keyframe ignored cooldown: %s", buf.String())
	}
	s.noteConfirmedVideoRate(t0.Add(8*time.Second), 30_000_000)
	if keys() != 2 {
		t.Fatalf("want recovery keyframe, got %d: %s", keys(), buf.String())
	}
	s.noteConfirmedVideoRate(t0.Add(12*time.Second), 30_000_000)
	if keys() != 2 {
		t.Fatalf("recovery keyframe repeated without another dip: %s", buf.String())
	}
}
