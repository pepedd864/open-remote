// SPDX-License-Identifier: GPL-3.0-only

package turnrelay

import (
	"context"
	"hash/maphash"
	"net"
	"testing"
	"time"

	"github.com/pion/turn/v5"
)

func TestIPv6PeerPolicy(t *testing.T) {
	for _, addr := range []string{"2606:4700:4700::1111", "2001:4860:4860::8888", "8.8.8.8", "::ffff:8.8.8.8"} {
		if !publicPeer(net.ParseIP(addr)) {
			t.Errorf("rejected public address %s", addr)
		}
	}
	for _, addr := range []string{
		"::", "::1", "::ffff:127.0.0.1", "::ffff:10.0.0.1", "64:ff9b::a00:1",
		"2001::1", "2001:2::1", "2001:db8::1", "2002::1", "3ffe::1", "3fff::1",
		"fc00::1", "fe80::1", "fec0::1", "ff02::1",
	} {
		if publicPeer(net.ParseIP(addr)) {
			t.Errorf("allowed special-use address %s", addr)
		}
	}
}

func TestRelayAddressFamily(t *testing.T) {
	for _, tc := range []struct{ listen, bind, public string }{
		{"127.0.0.1:0", "::1", "::1"},
		{"[::1]:0", "127.0.0.1", "::1"},
		{"[::1]:0", "::1", "127.0.0.1"},
		{"[::]:0", "::1", "::1"},
		{"[::1]:0", "::", "::1"},
	} {
		r, err := Open(Config{Listen: tc.listen, RelayBind: tc.bind, PublicIP: net.ParseIP(tc.public),
			MinPort: 49160, MaxPort: 49259, Secret: NewSecret(), AllowLoopback: true})
		if err == nil {
			r.Close()
			t.Errorf("accepted inconsistent or non-loopback test configuration %+v", tc)
		}
	}
}

func TestIPv6MeterPeers(t *testing.T) {
	m := &meter{}
	c := &meterConn{seed: maphash.MakeSeed()}
	a := &net.UDPAddr{IP: net.ParseIP("::1"), Port: 1234}
	b := &net.UDPAddr{IP: net.ParseIP("2001:db8::1"), Port: 5678}
	other := &net.UDPAddr{IP: net.ParseIP("2001:db8::2"), Port: b.Port}
	m.ports[a.Port].Store(c)
	m.permission(true)(nil, nil, "", "", "", a, b.IP)
	if !c.allowed(b) || c.allowed(other) {
		t.Fatal("permission must match the complete IPv6 address")
	}
	m.permission(false)(nil, nil, "", "", "", a, b.IP)
	m.channel(true)(nil, nil, "", "", "", a, b, 0)
	if !c.allowed(b) || c.allowed(other) || c.allowed(&net.UDPAddr{IP: b.IP, Port: b.Port + 1}) {
		t.Fatal("channel must match both IPv6 address and port")
	}
}

// Exercise STUN, TURN authentication, allocation and permissions over both
// transports without sending traffic outside the loopback interface.
func TestRelayRoundTrip(t *testing.T) {
	for _, host := range []string{"127.0.0.1", "::1"} {
		t.Run(host, func(t *testing.T) {
			addr := net.JoinHostPort(host, "0")
			if host == "::1" {
				requireIPv6(t)
			}
			cfg := Config{
				Listen: sharedLoopbackAddr(t, addr), RelayBind: host, PublicIP: net.ParseIP(host),
				MinPort: 30000, MaxPort: 39999, Secret: NewSecret(),
				TCP: true, AllowLoopback: true, StatsListen: addr,
			}
			r, err := Open(cfg)
			if err != nil {
				t.Fatal(err)
			}
			t.Cleanup(func() { r.Close() })
			udp, err := net.ListenPacket("udp", addr)
			if err != nil {
				t.Fatal(err)
			}
			t.Cleanup(func() { udp.Close() })
			tcp, err := net.DialTimeout("tcp", r.Addr.String(), 3*time.Second)
			if err != nil {
				t.Fatal(err)
			}
			t.Cleanup(func() { tcp.Close() })
			ca, a := allocate(t, cfg, r.Addr.String(), udp)
			cb, b := allocate(t, cfg, r.Addr.String(), turn.NewSTUNConn(tcp))
			if err := ca.CreatePermission(b.LocalAddr()); err != nil {
				t.Fatal(err)
			}
			if err := cb.CreatePermission(a.LocalAddr()); err != nil {
				t.Fatal(err)
			}
			exchange(t, a, b, a.LocalAddr(), b.LocalAddr())
			exchange(t, b, a, b.LocalAddr(), a.LocalAddr())
		})
	}
}

// TCP and UDP can have different excluded port ranges on Windows.
func sharedLoopbackAddr(t *testing.T, addr string) string {
	t.Helper()
	for range 10 {
		tcp, err := net.Listen("tcp", addr)
		if err != nil {
			t.Fatal(err)
		}
		candidate := tcp.Addr().String()
		udp, err := net.ListenPacket("udp", candidate)
		tcp.Close()
		if err == nil {
			udp.Close()
			return candidate
		}
	}
	t.Fatal("no loopback port available for both TCP and UDP")
	return ""
}

func allocate(t *testing.T, cfg Config, server string, conn net.PacketConn) (*turn.Client, net.PacketConn) {
	t.Helper()
	username, password := Credentials(cfg.Secret, time.Now().Add(time.Hour))
	client, err := turn.NewClient(&turn.ClientConfig{
		Conn: conn, STUNServerAddr: server, TURNServerAddr: server,
		Username: username, Password: password, Realm: Realm, RTO: 30 * time.Millisecond,
	})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(client.Close)
	if err = client.Listen(); err != nil {
		t.Fatal(err)
	}
	mapped, err := client.SendBindingRequest()
	if err != nil || mapped == nil || mapped.String() != conn.LocalAddr().String() {
		t.Fatalf("STUN mapped address %v, want %v (err %v)", mapped, conn.LocalAddr(), err)
	}
	ctx, cancel := context.WithTimeout(t.Context(), 5*time.Second)
	defer cancel()
	allocation, err := client.AllocateWithContext(ctx)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { allocation.Close() })
	got := allocation.LocalAddr().(*net.UDPAddr)
	if !got.IP.Equal(cfg.PublicIP) || got.Port < int(cfg.MinPort) || got.Port > int(cfg.MaxPort) {
		t.Fatalf("unexpected allocation %v", got)
	}
	return client, allocation
}

func exchange(t *testing.T, src, dst net.PacketConn, srcAddr, dstAddr net.Addr) {
	t.Helper()
	if err := dst.SetReadDeadline(time.Now().Add(3 * time.Second)); err != nil {
		t.Fatal(err)
	}
	const payload = "turn round trip"
	if _, err := src.WriteTo([]byte(payload), dstAddr); err != nil {
		t.Fatal(err)
	}
	var buf [64]byte
	n, from, err := dst.ReadFrom(buf[:])
	if err != nil {
		t.Fatal(err)
	}
	if from.String() != srcAddr.String() || string(buf[:n]) != payload {
		t.Fatalf("unexpected packet from %v: %q", from, buf[:n])
	}
}

func requireIPv6(t *testing.T) {
	t.Helper()
	probe, err := net.ListenPacket("udp6", "[::1]:0")
	if err != nil {
		t.Skipf("IPv6 loopback unavailable: %v", err)
	}
	probe.Close()
}

// Model a relay behind a port mapping. Only the two loopback sockets are
// reachable; both readers must see the advertised address as the source.
func TestLocalIPv6Allocations(t *testing.T) {
	requireIPv6(t)
	public := net.ParseIP("2001:db8::1")
	g := &localRelayGenerator{
		RelayAddressGeneratorPortRange: &turn.RelayAddressGeneratorPortRange{
			RelayAddress: public, Address: "::1", MinPort: 30000, MaxPort: 39999,
		},
		network: "udp6", localIP: net.IPv6loopback, allocations: make(map[int]*localRelayConn),
	}
	if err := g.Validate(); err != nil {
		t.Fatal(err)
	}
	for _, req := range []turn.AllocateListenerConfig{
		{Network: "udp4"}, {Network: "udp6", RequestedPort: int(g.MaxPort) + 1},
	} {
		if c, _, err := g.AllocatePacketConn(req); err == nil {
			c.Close()
			t.Fatalf("allowed invalid request %+v", req)
		}
	}
	if _, _, err := g.AllocateListener(turn.AllocateListenerConfig{Network: "tcp6"}); err == nil {
		t.Fatal("accepted TCP allocation")
	}
	open := func() (net.PacketConn, net.Addr) {
		t.Helper()
		c, addr, err := g.AllocatePacketConn(turn.AllocateListenerConfig{Network: "udp6"})
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { c.Close() })
		return c, addr
	}
	a, addrA := open()
	b, addrB := open()
	exchange(t, a, b, addrA, addrB)
	exchange(t, b, a, addrB, addrA)
}
