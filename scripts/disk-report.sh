#!/usr/bin/env bash
# disk-report.sh - find out what is really filling a Linux disk.
#
# `docker system df` often says "0B reclaimable" while the disk is 90% full.
# This report also covers what it misses: buildx builder volumes, journald,
# rotated logs, package caches and the biggest directories.
#
# Usage: sudo ./disk-report.sh [path]   (default path: /)
# Read-only. Every `du` is time-limited so a slow disk cannot hang the report.

set -uo pipefail

TARGET="${1:-/}"
LIMIT="${DU_TIMEOUT:-60}"

hr() { printf '\n== %s\n' "$1"; }
size() { timeout "$LIMIT" du -sh "$1" 2>/dev/null | cut -f1; }

hr "Filesystem"
df -h "$TARGET"

hr "Biggest directories (depth 2, ${LIMIT}s limit)"
timeout "$LIMIT" du -xh --max-depth=2 "$TARGET" 2>/dev/null | sort -rh | head -20

hr "Logs"
printf '%-40s %s\n' "/var/log" "$(size /var/log)"
if command -v journalctl >/dev/null; then
  printf '%-40s %s\n' "journald" "$(journalctl --disk-usage 2>/dev/null | grep -oE '[0-9.]+[KMGT]' | head -1)"
fi
printf '%-40s %s\n' "rotated logs (*.gz, *.1)" \
  "$(find /var/log -type f \( -name '*.gz' -o -name '*.[0-9]' \) -printf '%s\n' 2>/dev/null | awk '{s+=$1} END {printf "%.1fM", s/1048576}')"

hr "Package and tool caches"
for d in /var/cache/apt /root/.cache /home/*/.cache /root/.npm /home/*/.npm /root/go /home/*/go; do
  [ -d "$d" ] && printf '%-40s %s\n' "$d" "$(size "$d")"
done

if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
  hr "Docker (what docker system df shows)"
  docker system df

  hr "Docker volumes, largest first (includes buildx builder state)"
  ROOT="$(docker info -f '{{.DockerRootDir}}')"
  timeout "$LIMIT" du -sh "$ROOT"/volumes/* 2>/dev/null | sort -rh | head -10

  hr "Container logs over 100 MB"
  find "$ROOT/containers" -name '*-json.log' -size +100M -exec ls -lh {} \; 2>/dev/null \
    | awk '{print $5, $9}' || true

  if docker buildx ls >/dev/null 2>&1; then
    hr "buildx builders (their cache is NOT in 'reclaimable')"
    docker buildx ls
    echo "Prune one with: docker buildx prune --builder <name> -f --keep-storage 2gb"
  fi
fi

hr "Deleted files still held open (space not freed until the process restarts)"
if command -v lsof >/dev/null; then
  lsof -nP +L1 2>/dev/null | awk 'NR>1 {print $1, $2, $7, $NF}' | sort -k3 -rn | head -10
else
  echo "lsof not installed - skipped"
fi
