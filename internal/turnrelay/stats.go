// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

package turnrelay

import (
	"crypto/subtle"
	"encoding/json"
	"errors"
	"hash/maphash"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/pion/turn/v5"
)

const maxStatsUsers = 16384

// Traffic counts TURN payload, from the client's perspective.
type Traffic struct {
	Up, Down, UpPackets, DownPackets uint64
	Last                             int64
}
type Snapshot struct {
	Users           map[string]Traffic
	Ingress, Egress uint64
	Started         int64
}
type counter struct {
	up, down, upPackets, downPackets atomic.Uint64
	last                             atomic.Int64
	expiry                           int64
}
type meter struct {
	turn.RelayAddressGenerator
	public          net.IP
	ports           [65536]atomic.Pointer[meterConn]
	mu              sync.Mutex
	users           map[string]*counter
	ingress, egress atomic.Uint64
	started         int64
}
type meterConn struct {
	net.PacketConn
	m    *meter
	port int
	user atomic.Pointer[counter]
	// Ephemeral per-allocation fingerprints only. No addresses in snapshots.
	seed        maphash.Seed
	permissions sync.Map
	channels    sync.Map
}

func (m *meter) AllocatePacketConn(conf turn.AllocateListenerConfig) (net.PacketConn, net.Addr, error) {
	c, a, e := m.RelayAddressGenerator.AllocatePacketConn(conf)
	if e != nil {
		return nil, nil, e
	}
	mc := &meterConn{seed: maphash.MakeSeed(), PacketConn: c, m: m, port: a.(*net.UDPAddr).Port}
	m.ports[mc.port].Store(mc)
	return mc, a, nil
}
func (c *meterConn) Close() error {
	c.m.ports[c.port].CompareAndSwap(c, nil)
	return c.PacketConn.Close()
}

// Pion calls this after authentication and before starting the allocation reader.
// Both UDP and TCP TURN access use the same UDP relay socket.
func (m *meter) created(_, _ net.Addr, _, user, _ string, a net.Addr, _ int) {
	c := m.ports[a.(*net.UDPAddr).Port].Load()
	if c == nil {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	v := m.users[user]
	if v == nil && len(m.users) < maxStatsUsers {
		stamp, _, _ := strings.Cut(user, ":")
		expiry, _ := strconv.ParseInt(stamp, 10, 64)
		v = &counter{expiry: expiry}
		m.users[user] = v
	}
	c.user.Store(v)
}

// Pion checks permissions after ReadFrom. Ignore unsolicited datagrams in
// downstream counters, including after a permission expires. Channel bindings
// can outlive permissions. These mirrors never participate in access control.
func (m *meter) permission(add bool) func(net.Addr, net.Addr, string, string, string, net.Addr, net.IP) {
	return func(_, _ net.Addr, _, _, _ string, a net.Addr, ip net.IP) {
		if c := m.ports[a.(*net.UDPAddr).Port].Load(); c != nil {
			key := maphash.Bytes(c.seed, ip.To16())
			if add {
				c.permissions.Store(key, true)
			} else {
				c.permissions.Delete(key)
			}
		}
	}
}

type channelKey struct {
	fingerprint uint64
	port        int
}

func (m *meter) channel(add bool) func(net.Addr, net.Addr, string, string, string, net.Addr, net.Addr, uint16) {
	return func(_, _ net.Addr, _, _, _ string, a, peer net.Addr, _ uint16) {
		if c := m.ports[a.(*net.UDPAddr).Port].Load(); c != nil {
			addr := peer.(*net.UDPAddr)
			key := channelKey{maphash.Bytes(c.seed, addr.IP.To16()), addr.Port}
			if add {
				c.channels.Store(key, true)
			} else {
				c.channels.Delete(key)
			}
		}
	}
}
func (c *meterConn) allowed(peer *net.UDPAddr) bool {
	key := maphash.Bytes(c.seed, peer.IP.To16())
	if _, ok := c.permissions.Load(key); ok {
		return true
	}
	_, ok := c.channels.Load(channelKey{key, peer.Port})
	return ok
}

func (c *meterConn) record(n int, a net.Addr, up bool) {
	if n <= 0 {
		return
	}
	// A local allocation-to-allocation hop never crosses the external interface.
	peer, ok := a.(*net.UDPAddr)
	local := ok && peer.IP.Equal(c.m.public) && c.m.ports[peer.Port].Load() != nil
	if up {
		c.m.ingress.Add(uint64(n))
		if !local {
			c.m.egress.Add(uint64(n))
		}
	} else {
		if !local {
			c.m.ingress.Add(uint64(n))
		}
		if !ok || !c.allowed(peer) {
			return
		}
		c.m.egress.Add(uint64(n))
	}
	if v := c.user.Load(); v != nil {
		if up {
			v.up.Add(uint64(n))
			v.upPackets.Add(1)
		} else {
			v.down.Add(uint64(n))
			v.downPackets.Add(1)
		}
		v.last.Store(time.Now().Unix())
	}
}
func (c *meterConn) WriteTo(p []byte, a net.Addr) (int, error) {
	n, e := c.PacketConn.WriteTo(p, a)
	c.record(n, a, true)
	return n, e
}
func (c *meterConn) ReadFrom(p []byte) (int, net.Addr, error) {
	n, a, e := c.PacketConn.ReadFrom(p)
	c.record(n, a, false)
	return n, a, e
}
func (m *meter) sweep(out map[string]Traffic) {
	m.mu.Lock()
	defer m.mu.Unlock()
	now := time.Now().Unix()
	for k, v := range m.users {
		if v.expiry <= now {
			delete(m.users, k)
			continue
		}
		if out != nil {
			out[k] = Traffic{v.up.Load(), v.down.Load(), v.upPackets.Load(), v.downPackets.Load(), v.last.Load()}
		}
	}
}
func StatsToken(secret string) string { return password(secret, "openremote/relay-stats/v1") }
func (m *meter) handler(secret string) http.Handler {
	token := []byte("Bearer " + StatsToken(secret))
	mux := http.NewServeMux()
	mux.HandleFunc("GET /stats", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		if subtle.ConstantTimeCompare(token, []byte(r.Header.Get("Authorization"))) != 1 {
			w.WriteHeader(401)
			return
		}
		s := Snapshot{Users: make(map[string]Traffic), Ingress: m.ingress.Load(), Egress: m.egress.Load(), Started: m.started}
		m.sweep(s.Users)
		_ = json.NewEncoder(w).Encode(s)
	})
	return mux
}
func (r *Relay) startStats(addr, secret string, m *meter) error {
	h, _, err := net.SplitHostPort(addr)
	if err != nil || !net.ParseIP(h).IsLoopback() {
		return errors.New("stats requires a loopback IP")
	}
	l, err := net.Listen("tcp", addr)
	if err != nil {
		return err
	}
	r.StatsAddr = l.Addr()
	r.stats = &http.Server{Handler: m.handler(secret), ReadTimeout: 3 * time.Second, WriteTimeout: 5 * time.Second, IdleTimeout: 15 * time.Second}
	done := make(chan struct{})
	go func() {
		t := time.NewTicker(time.Minute)
		defer t.Stop()
		for {
			select {
			case <-done:
				return
			case <-t.C:
				m.sweep(nil)
			}
		}
	}()
	go func() { defer close(done); _ = r.stats.Serve(l) }()
	return nil
}
func (r *Relay) Close() error {
	if r.stats != nil {
		_ = r.stats.Close()
	}
	return r.Server.Close()
}
