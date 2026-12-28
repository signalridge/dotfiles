#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=.chezmoitemplates/sing-box/lan-dns.sh
source .chezmoitemplates/sing-box/lan-dns.sh

temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT

probe_rc=0
probe_out=

lan_dns_tcp_probe() {
    printf '%s\t%s\n' "$1" "$2" >>"$temporary/calls"
    printf '%s\n' "$probe_out"
    return "$probe_rc"
}

check_transport() {
    local expected="$1" got
    got="$(lan_dns_transport 192.168.1.1)"
    [ "$got" = "$expected" ] || {
        printf 'expected %s, got %s\n' "$expected" "$got" >&2
        exit 1
    }
}

# Router closes TCP port 53 with EOF on cache miss -> must fall back to UDP.
probe_rc=0
probe_out=';; communications error to 192.168.1.1#53: end of file'
check_transport udp

# TCP timeout / non-zero exit -> must fall back to UDP (and not trip set -e).
probe_rc=9
probe_out=';; connection timed out; no servers could be reached'
check_transport udp

# Upstream TCP SERVFAIL or REFUSED -> must fall back to UDP.
probe_rc=0
probe_out=';; ->>HEADER<<- opcode: QUERY, status: SERVFAIL, id: 1234'
check_transport udp

probe_rc=0
probe_out=';; ->>HEADER<<- opcode: QUERY, status: REFUSED, id: 1235'
check_transport udp

# Working TCP recursive resolver returns NXDOMAIN for an uncached probe name -> TCP.
probe_rc=0
probe_out=';; ->>HEADER<<- opcode: QUERY, status: NXDOMAIN, id: 1236'
check_transport tcp

# Captive portal wildcarding queries over TCP returns NOERROR -> TCP.
probe_rc=0
probe_out=';; ->>HEADER<<- opcode: QUERY, status: NOERROR, id: 1237'
check_transport tcp

# Each probe must use an uncached subdomain (never bare captive.apple.com)
# and vary across consecutive calls so cache hits cannot mask broken TCP.
probe_a="$(sed -n '1p' "$temporary/calls" | cut -f2)"
probe_b="$(sed -n '2p' "$temporary/calls" | cut -f2)"
[ "$probe_a" != "captive.apple.com" ]
[ "$probe_a" != "$probe_b" ]

# Empty server address must fail rather than emit a transport.
if lan_dns_transport "" >/dev/null 2>&1; then
    printf 'expected failure for empty server\n' >&2
    exit 1
fi

printf 'ok - LAN DNS transport probe falls back to UDP on TCP EOF/errors and uses TCP when uncached probes answer\n'
