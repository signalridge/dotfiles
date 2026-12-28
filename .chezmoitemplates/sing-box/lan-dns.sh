#!/usr/bin/env bash
# Included in the Mac LaunchDaemon. Selects the transport for the DHCP-leased
# LAN DNS server: prefer TCP when the server actually answers uncached TCP
# queries (avoids networks that drop or intercept UDP DNS), else fall back to
# UDP for routers whose TCP port 53 drops or closes cache misses.

lan_dns_tcp_probe() {
    local server="$1" name="$2"
    /usr/bin/dig +tcp +time=2 +tries=1 @"$server" "$name" A 2>/dev/null
}

lan_dns_transport() {
    local server="$1" nonce probe out
    [ -n "$server" ] || return 1
    # Random label so a router that only serves cached entries over TCP
    # cannot pass the probe from a prior UDP lookup.
    nonce="$(/usr/bin/od -An -tx1 -N4 /dev/urandom | /usr/bin/tr -d ' \n')"
    probe="probe-$nonce.captive.apple.com"
    out="$(lan_dns_tcp_probe "$server" "$probe")" || true
    if printf '%s\n' "$out" | /usr/bin/grep -Eq '^;; ->>HEADER<<- .*status: (NOERROR|NXDOMAIN),'; then
        printf 'tcp\n'
    else
        printf 'udp\n'
    fi
}
