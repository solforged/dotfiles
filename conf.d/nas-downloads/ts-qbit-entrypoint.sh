#!/bin/sh
# Kernel-level kill-switch inside ts-qbit's shared network namespace.
# tailscaled runs as UID 0 and manages eth0 -> Mullvad WireGuard -> tailscale0.
# qBittorrent runs as UID 2000 and may ONLY send:
#   - loopback traffic (lo)
#   - replies to inbound WebUI / *arr API requests (ESTABLISHED,RELATED)
#   - Tailscale MagicDNS queries over tailscale0
#   - public internet traffic over tailscale0 (Mullvad exit node)
# All traffic to other tailnet peers or raw eth0 WAN is dropped by the kernel.
set -eu

qbit_uid=2000

ensure_rule() {
  bin="$1"
  shift
  if ! "$bin" -C "$@" 2>/dev/null; then
    "$bin" -A "$@"
  fi
}

if command -v iptables >/dev/null 2>&1 && iptables -L OUTPUT >/dev/null 2>&1; then
  ensure_rule iptables OUTPUT -m owner --uid-owner "$qbit_uid" -o lo -j ACCEPT
  ensure_rule iptables OUTPUT -m owner --uid-owner "$qbit_uid" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
  ensure_rule iptables OUTPUT -m owner --uid-owner "$qbit_uid" -o tailscale0 -d 100.100.100.100 -j ACCEPT
  ensure_rule iptables OUTPUT -m owner --uid-owner "$qbit_uid" -d 100.64.0.0/10 -j DROP
  ensure_rule iptables OUTPUT -m owner --uid-owner "$qbit_uid" -o tailscale0 -j ACCEPT
  ensure_rule iptables OUTPUT -m owner --uid-owner "$qbit_uid" -j DROP
else
  echo "ERROR: iptables unavailable inside ts-qbit; refusing to start without kill-switch." >&2
  exit 1
fi

if command -v ip6tables >/dev/null 2>&1 && ip6tables -L OUTPUT >/dev/null 2>&1; then
  ensure_rule ip6tables OUTPUT -m owner --uid-owner "$qbit_uid" -o lo -j ACCEPT
  ensure_rule ip6tables OUTPUT -m owner --uid-owner "$qbit_uid" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
  ensure_rule ip6tables OUTPUT -m owner --uid-owner "$qbit_uid" -o tailscale0 -d fd7a:115c:a1e0::53 -j ACCEPT
  ensure_rule ip6tables OUTPUT -m owner --uid-owner "$qbit_uid" -d fd7a:115c:a1e0::/48 -j DROP
  ensure_rule ip6tables OUTPUT -m owner --uid-owner "$qbit_uid" -o tailscale0 -j ACCEPT
  ensure_rule ip6tables OUTPUT -m owner --uid-owner "$qbit_uid" -j DROP
fi

exec /usr/local/bin/containerboot
