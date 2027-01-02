// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

package turnrelay

import (
	"errors"
	"net"
	"sync"

	"github.com/pion/turn/v5"
)

// localRelayGenerator keeps traffic between its own allocations on the host
// and translates the local hop back to the addresses advertised by TURN.
type localRelayGenerator struct {
	*turn.RelayAddressGeneratorPortRange
	network     string
	localIP     net.IP
	mu          sync.RWMutex
	allocations map[int]*localRelayConn
}

// TCP is a client-to-server transport only. Keep relay sockets UDP-only
// when using Pion v5, including when the stats wrapper is disabled.
var errTCPAllocation = errors.New("TCP relay allocations are not supported")

func (g *localRelayGenerator) AllocateListener(turn.AllocateListenerConfig) (net.Listener, net.Addr, error) {
	return nil, nil, errTCPAllocation
}

func (g *localRelayGenerator) AllocateConn(turn.AllocateConnConfig) (net.Conn, error) {
	return nil, errTCPAllocation
}

func (g *localRelayGenerator) AllocatePacketConn(conf turn.AllocateListenerConfig) (net.PacketConn, net.Addr, error) {
	if conf.Network != g.network {
		return nil, nil, errors.New("unsupported TURN allocation address family")
	}
	if port := conf.RequestedPort; port != 0 && (port < int(g.MinPort) || port > int(g.MaxPort)) {
		return nil, nil, errors.New("requested TURN port outside allocation range")
	}
	conn, address, err := g.RelayAddressGeneratorPortRange.AllocatePacketConn(conf)
	if err != nil || g.localIP.Equal(g.RelayAddress) {
		return conn, address, err
	}
	port := address.(*net.UDPAddr).Port // The port-range generator allocates UDP sockets.
	local := &localRelayConn{PacketConn: conn, generator: g, port: port}
	g.mu.Lock()
	g.allocations[port] = local
	g.mu.Unlock()
	return local, address, nil
}

type localRelayConn struct {
	net.PacketConn
	generator *localRelayGenerator
	port      int
}

func (c *localRelayConn) WriteTo(packet []byte, peer net.Addr) (int, error) {
	g := c.generator
	if addr, ok := peer.(*net.UDPAddr); ok && addr.IP.Equal(g.RelayAddress) {
		g.mu.RLock()
		if g.allocations[addr.Port] != nil {
			defer g.mu.RUnlock()
			return c.PacketConn.WriteTo(packet, &net.UDPAddr{IP: g.localIP, Port: addr.Port})
		}
		g.mu.RUnlock()
	}
	return c.PacketConn.WriteTo(packet, peer)
}

func (c *localRelayConn) ReadFrom(packet []byte) (int, net.Addr, error) {
	n, peer, err := c.PacketConn.ReadFrom(packet)
	g := c.generator
	if addr, ok := peer.(*net.UDPAddr); err == nil && ok && addr.IP.Equal(g.localIP) {
		g.mu.RLock()
		local := g.allocations[addr.Port] != nil
		g.mu.RUnlock()
		if local {
			peer = &net.UDPAddr{IP: g.RelayAddress, Port: addr.Port}
		}
	}
	return n, peer, err
}

func (c *localRelayConn) Close() error {
	g := c.generator
	g.mu.Lock()
	defer g.mu.Unlock()
	if g.allocations[c.port] == c {
		delete(g.allocations, c.port)
	}
	return c.PacketConn.Close()
}
