// SPDX-License-Identifier: GPL-3.0-only
// OpenRemote original portions only. Copyright (c) 2026 pepedd864.
// See LICENSE and NOTICE (GPLv3 section 7(b) attribution). No warranty.
// Third-party materials retain their own licenses. See THIRD_PARTY.md.

package turnrelay

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"fmt"
	"net"
	"net/http"
	"net/netip"
	"strconv"
	"strings"
	"time"

	"github.com/pion/logging"
	"github.com/pion/turn/v5"
)

const Realm = "open-remote"

type Config struct {
	StatsListen      string
	Listen           string
	RelayBind        string
	PublicIP         net.IP
	MinPort, MaxPort uint16
	Secret           string
	TCP              bool
	// AllowLoopback is for isolated local smoke tests. Both sockets must bind to loopback.
	AllowLoopback bool
}

type Relay struct {
	*turn.Server
	Addr      net.Addr
	StatsAddr net.Addr
	stats     *http.Server
}

func NewSecret() string {
	var key [32]byte
	_, _ = rand.Read(key[:])
	return base64.RawURLEncoding.EncodeToString(key[:])
}

func Credentials(secret string, expires time.Time) (string, string) {
	var nonce [12]byte
	_, _ = rand.Read(nonce[:])
	user := strconv.FormatInt(expires.Unix(), 10) + ":" + base64.RawURLEncoding.EncodeToString(nonce[:])
	return user, password(secret, user)
}

func password(secret, username string) string {
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(username))
	return base64.StdEncoding.EncodeToString(mac.Sum(nil))
}

func authHandler(secret string) turn.AuthHandler {
	return func(req *turn.RequestAttributes) (string, []byte, bool) {
		username, realm := req.Username, req.Realm
		stamp, nonce, ok := strings.Cut(username, ":")
		expiry, err := strconv.ParseInt(stamp, 10, 64)
		now := time.Now()
		if !ok || err != nil || realm != Realm || len(nonce) != 16 || expiry <= now.Unix() || expiry > now.Add(25*time.Hour).Unix() {
			return "", nil, false
		}
		return username, turn.GenerateAuthKey(username, realm, password(secret, username)), true
	}
}

var globalIPv6 = netip.MustParsePrefix("2000::/3")

var nonPublicRanges = []netip.Prefix{
	netip.MustParsePrefix("0.0.0.0/8"),
	netip.MustParsePrefix("100.64.0.0/10"),
	netip.MustParsePrefix("192.0.0.0/24"),
	netip.MustParsePrefix("192.0.2.0/24"),
	netip.MustParsePrefix("198.18.0.0/15"),
	netip.MustParsePrefix("198.51.100.0/24"),
	netip.MustParsePrefix("203.0.113.0/24"),
	netip.MustParsePrefix("240.0.0.0/4"),
	// Exclude special-use, transition and documentation prefixes inside
	// the current global unicast range (IANA IPv6 Special-Purpose Registry).
	netip.MustParsePrefix("2001::/23"),
	netip.MustParsePrefix("2001:db8::/32"),
	netip.MustParsePrefix("2002::/16"),
	netip.MustParsePrefix("3ffe::/16"),
	netip.MustParsePrefix("3fff::/20"),
}

func publicPeer(ip net.IP) bool {
	addr, ok := netip.AddrFromSlice(ip)
	addr = addr.Unmap()
	if !ok || !addr.IsGlobalUnicast() || addr.IsPrivate() {
		return false
	}
	if addr.Is6() && !globalIPv6.Contains(addr) {
		return false
	}
	for _, prefix := range nonPublicRanges {
		if prefix.Contains(addr) {
			return false
		}
	}
	return true
}

func Open(config Config) (*Relay, error) {
	if len(config.Secret) < 32 {
		return nil, fmt.Errorf("OPENREMOTE_TURN_SECRET must contain at least 32 bytes")
	}
	if config.MinPort == 0 || config.MaxPort < config.MinPort {
		return nil, fmt.Errorf("TURN needs a valid UDP allocation range")
	}
	bind := net.ParseIP(config.RelayBind)
	if bind == nil || config.PublicIP.To16() == nil {
		return nil, fmt.Errorf("TURN needs valid relay-bind and public-ip addresses")
	}
	listenIP, _, err := net.SplitHostPort(config.Listen)
	if err != nil {
		return nil, err
	}
	// One relay serves one address family. Keep :port and hostnames working
	// by letting the family-specific listeners resolve them.
	listen := net.ParseIP(listenIP)
	ipv4 := config.PublicIP.To4() != nil
	if (bind.To4() != nil) != ipv4 || (listen != nil && (listen.To4() != nil) != ipv4) {
		return nil, fmt.Errorf("TURN listen, relay-bind and public-ip must use the same address family")
	}
	if config.AllowLoopback {
		if !listen.IsLoopback() || !bind.IsLoopback() || !config.PublicIP.IsLoopback() {
			return nil, fmt.Errorf("local TURN tests require loopback for all addresses")
		}
	} else if !publicPeer(config.PublicIP) {
		return nil, fmt.Errorf("specify a public IPv4 or IPv6 address for TURN")
	}
	udp, tcp, loopback := "udp6", "tcp6", net.IPv6loopback
	if ipv4 {
		udp, tcp, loopback = "udp4", "tcp4", net.IPv4(127, 0, 0, 1)
	}
	conn, err := net.ListenPacket(udp, config.Listen)
	if err != nil {
		return nil, err
	}
	localIP := bind
	if bind.IsUnspecified() {
		localIP = loopback
	}
	var generator turn.RelayAddressGenerator = &localRelayGenerator{
		RelayAddressGeneratorPortRange: &turn.RelayAddressGeneratorPortRange{
			RelayAddress: config.PublicIP, Address: bind.String(), MinPort: config.MinPort, MaxPort: config.MaxPort,
		},
		network: udp, localIP: localIP, allocations: make(map[int]*localRelayConn),
	}
	peerAllowed := func(_ net.Addr, ip net.IP) bool {
		if (ip.To4() != nil) != ipv4 {
			return false
		}
		return publicPeer(ip) || (config.AllowLoopback && ip.IsLoopback())
	}
	var m *meter
	var events turn.EventHandler
	if config.StatsListen != "" {
		m = &meter{RelayAddressGenerator: generator, public: config.PublicIP, users: make(map[string]*counter), started: time.Now().UnixNano()}
		generator = m
		events.OnAllocationCreated = m.created
		events.OnPermissionCreated = m.permission(true)
		events.OnPermissionDeleted = m.permission(false)
		events.OnChannelCreated = m.channel(true)
		events.OnChannelDeleted = m.channel(false)
	}
	// Pion errors can include TURN usernames. Keep credential-bearing diagnostics private.
	serverConfig := turn.ServerConfig{
		LoggerFactory:     &logging.DefaultLoggerFactory{DefaultLogLevel: logging.LogLevelDisabled},
		EventHandler:      events,
		Realm:             Realm,
		AuthHandler:       authHandler(config.Secret),
		PacketConnConfigs: []turn.PacketConnConfig{{PacketConn: conn, RelayAddressGenerator: generator, PermissionHandler: peerAllowed}},
	}
	var listener net.Listener
	if config.TCP {
		listener, err = net.Listen(tcp, conn.LocalAddr().String())
		if err != nil {
			conn.Close()
			return nil, err
		}
		serverConfig.ListenerConfigs = []turn.ListenerConfig{{Listener: listener, RelayAddressGenerator: generator, PermissionHandler: peerAllowed}}
	}
	srv, err := turn.NewServer(serverConfig)
	if err != nil {
		if listener != nil {
			listener.Close()
		}
		conn.Close()
		return nil, err
	}
	r := &Relay{Server: srv, Addr: conn.LocalAddr()}
	if m != nil {
		if err := r.startStats(config.StatsListen, config.Secret, m); err != nil {
			_ = srv.Close()
			return nil, err
		}
	}
	return r, nil
}
