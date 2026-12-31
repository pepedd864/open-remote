// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

package main

import (
	"flag"
	"io"
	"slices"
	"testing"
)

func TestSTUNURLs(t *testing.T) {
	const a, b = "stun:a.example.org:3478", "stun:[2001:db8::1]:3478"
	for _, tt := range []struct {
		name    string
		args    []string
		want    []string
		invalid bool
	}{
		{"omitted", nil, nil, false},
		{"empty", []string{"-stun-url="}, nil, false},
		{"single", []string{"-stun-url", a}, []string{a}, false},
		{"repeated", []string{"-stun-url=" + a, "-stun-url=" + b}, []string{a, b}, false},
		{"mixed", []string{"-stun-url=" + b + ", " + a, "-stun-url=" + b}, []string{b, a}, false},
		{"wrong scheme", []string{"-stun-url=" + a + ",turn:b.example.org:3478"}, nil, true},
		{"missing address", []string{"-stun-url=" + a + ",," + b}, nil, true},
		{"missing port", []string{"-stun-url=" + a, "-stun-url=stun:bad"}, nil, true},
	} {
		t.Run(tt.name, func(t *testing.T) {
			fs := flag.NewFlagSet("signal", flag.ContinueOnError)
			fs.SetOutput(io.Discard)
			var got stunURLs
			fs.Func("stun-url", "", got.add)
			err := fs.Parse(tt.args)
			if (err != nil) != tt.invalid {
				t.Fatalf("Parse(%q) error = %v, want invalid = %v", tt.args, err, tt.invalid)
			}
			if !tt.invalid && !slices.Equal(got, tt.want) {
				t.Fatalf("got %q, want %q", got, tt.want)
			}
		})
	}
}
