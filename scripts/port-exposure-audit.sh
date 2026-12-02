#!/usr/bin/env bash
# port-exposure-audit.sh - which services listen on every interface instead of localhost?
#
# A database or admin UI on 0.0.0.0 is one firewall mistake away from the internet.
# Docker port mappings like "5432:5432" bind to 0.0.0.0 AND bypass ufw rules.
#
# Usage: sudo ./port-exposure-audit.sh      (sudo shows process names)
# Exit code: 0 nothing risky exposed, 1 a risky port is exposed.

set -uo pipefail

# Ports that should almost never be public.
RISKY="${RISKY_PORTS:-2375 2376 3306 5432 5433 6379 9200 11211 27017 9090 9093 9100 3000 8080 15672}"

is_risky() { [[ " $RISKY " == *" $1 "* ]]; }

status=0
printf '%-8s %-24s %-10s %s\n' PROTO ADDRESS VERDICT PROCESS

while read -r proto addr proc; do
  port="${addr##*:}"
  host="${addr%:*}"
  case "$host" in
    127.*|"[::1]"|localhost) verdict="local" ;;
    *)
      if is_risky "$port"; then verdict="RISKY"; status=1; else verdict="public"; fi
      ;;
  esac
  printf '%-8s %-24s %-10s %s\n' "$proto" "$addr" "$verdict" "$proc"
done < <(ss -Hltnup 2>/dev/null | awk '{
    proc = ($7 ~ /users:/) ? $7 : "-";
    gsub(/users:\(\("|".*$/, "", proc);
    print $1, $5, proc
  }' | sort -u -k2)

if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
  printf '\n== Docker ports published on all interfaces (bypass ufw)\n'
  docker ps --format '{{.Names}}\t{{.Ports}}' | grep -E '0\.0\.0\.0:|\[::\]:' | column -t -s$'\t' \
    || echo "none"
  echo 'Fix: publish as "127.0.0.1:5432:5432" and put a reverse proxy in front.'
fi

exit "$status"
