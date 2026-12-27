// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

package turnrelay

import (
	"encoding/base64"
	"net"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/pion/turn/v4"
)

// authUsername builds a username in the shape Credentials produces:
// "<unix expiry>:<base64url nonce>".
func authUsername(expiry int64, nonce []byte) string {
	return strconv.FormatInt(expiry, 10) + ":" + base64.RawURLEncoding.EncodeToString(nonce)
}

func TestNewSecret(t *testing.T) {
	first := NewSecret()
	second := NewSecret()
	if first == second {
		t.Fatal("NewSecret returned the same value twice")
	}
	raw, err := base64.RawURLEncoding.DecodeString(first)
	if err != nil {
		t.Fatalf("NewSecret is not raw base64url: %v", err)
	}
	if len(raw) != 32 {
		t.Fatalf("NewSecret decoded %d bytes, want 32", len(raw))
	}
}

func TestCredentialsRoundTrip(t *testing.T) {
	secret := NewSecret()
	expires := time.Now().Add(time.Hour).Truncate(time.Second)
	user, pass := Credentials(secret, expires)

	stamp, nonce, ok := strings.Cut(user, ":")
	if !ok {
		t.Fatalf("Credentials username %q has no separator", user)
	}
	if stamp != strconv.FormatInt(expires.Unix(), 10) {
		t.Fatalf("username stamp = %q, want %d", stamp, expires.Unix())
	}
	raw, err := base64.RawURLEncoding.DecodeString(nonce)
	if err != nil {
		t.Fatalf("nonce %q is not raw base64url: %v", nonce, err)
	}
	if len(raw) != 12 {
		t.Fatalf("nonce decoded %d bytes, want 12", len(raw))
	}
	if want := password(secret, user); pass != want {
		t.Fatalf("password = %q, want %q", pass, want)
	}
	// The password must be standard base64 of a SHA-256 HMAC (44 chars).
	if len(pass) != 44 || !strings.HasSuffix(pass, "=") {
		t.Fatalf("password %q is not a standard base64 SHA-256 HMAC", pass)
	}
	if otherUser, _ := Credentials(secret, expires); otherUser == user {
		t.Fatal("Credentials reused the same nonce")
	}
}

func TestAuthHandler(t *testing.T) {
	secret := NewSecret()
	handler := authHandler(secret)
	now := time.Now().Unix()
	nonce := make([]byte, 12)
	future := now + int64(time.Hour/time.Second)

	tests := []struct {
		name     string
		username string
		realm    string
		want     bool
	}{
		{"valid one hour", authUsername(future, nonce), Realm, true},
		{"valid one day", authUsername(now+24*3600, nonce), Realm, true},
		{"expired a second ago", authUsername(now-1, nonce), Realm, false},
		{"expires now", authUsername(now, nonce), Realm, false},
		{"beyond 25h window", authUsername(now+25*3600+60, nonce), Realm, false},
		{"wrong realm", authUsername(future, nonce), "other-realm", false},
		{"short nonce", authUsername(future, nonce[:11]), Realm, false},
		{"empty nonce", authUsername(future, nil), Realm, false},
		{"no separator", strconv.FormatInt(future, 10), Realm, false},
		{"non numeric stamp", "abc:" + base64.RawURLEncoding.EncodeToString(nonce), Realm, false},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			key, ok := handler(test.username, test.realm, &net.UDPAddr{})
			if ok != test.want {
				t.Fatalf("auth(%q, %q) accepted = %v, want %v", test.username, test.realm, ok, test.want)
			}
			if !test.want {
				if key != nil {
					t.Fatalf("rejected credential returned key %x", key)
				}
				return
			}
			want := turn.GenerateAuthKey(test.username, Realm, password(secret, test.username))
			if string(key) != string(want) {
				t.Fatalf("auth key mismatch: got %x want %x", key, want)
			}
		})
	}
}

func TestPublicPeer(t *testing.T) {
	tests := []struct {
		ip   string
		want bool
	}{
		{"8.8.8.8", true},
		{"1.1.1.1", true},
		{"::ffff:8.8.8.8", true},
		{"10.0.0.1", false},
		{"172.16.0.1", false},
		{"192.168.1.10", false},
		{"127.0.0.1", false},
		{"0.0.0.0", false},
		{"100.64.0.1", false},
		{"169.254.1.1", false},
		{"192.0.2.1", false},
		{"198.18.0.1", false},
		{"203.0.113.9", false},
		{"224.0.0.1", false},
		{"240.0.0.1", false},
		{"2001:4860:4860::8888", false},
	}
	for _, test := range tests {
		if got := publicPeer(net.ParseIP(test.ip)); got != test.want {
			t.Errorf("publicPeer(%s) = %v, want %v", test.ip, got, test.want)
		}
	}
}

func TestStatsToken(t *testing.T) {
	secret := NewSecret()
	first := StatsToken(secret)
	if first != password(secret, "openremote/relay-stats/v1") {
		t.Fatal("StatsToken derivation changed")
	}
	if first != StatsToken(secret) {
		t.Fatal("StatsToken is not deterministic")
	}
	if first == StatsToken(NewSecret()) {
		t.Fatal("StatsToken ignored the secret")
	}
}
