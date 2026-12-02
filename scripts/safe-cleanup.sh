#!/usr/bin/env bash
# safe-cleanup.sh - free disk space using only things that regenerate themselves.
#
# DRY RUN by default: it prints what it would do and how much it would free.
# Pass --apply to actually do it.
#
#   sudo ./safe-cleanup.sh            # show plan
#   sudo ./safe-cleanup.sh --apply    # run it
#
# Never touches: Docker images, containers or volumes, databases, app data.
# Tunables (env): JOURNAL_KEEP=200M  TMP_DAYS=7

set -uo pipefail

APPLY=0
[ "${1:-}" = "--apply" ] && APPLY=1
JOURNAL_KEEP="${JOURNAL_KEEP:-200M}"
TMP_DAYS="${TMP_DAYS:-7}"

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root (sudo) so every step can see its files." >&2
  exit 1
fi

before=$(df --output=avail -B1 / | tail -1)

step() {
  # step "<description>" <command...>
  local desc="$1"; shift
  if [ "$APPLY" -eq 1 ]; then
    printf '[run ] %s\n' "$desc"
    "$@" >/dev/null 2>&1 || printf '       (skipped: %s failed)\n' "$1"
  else
    printf '[plan] %s\n' "$desc"
  fi
}

bytes_of() { find "$@" -printf '%s\n' 2>/dev/null | awk '{s+=$1} END {printf "%.1fM", s/1048576}'; }

if command -v journalctl >/dev/null; then
  step "Vacuum journald down to $JOURNAL_KEEP (now $(journalctl --disk-usage 2>/dev/null | grep -oE '[0-9.]+[KMGT]' | head -1))" \
    journalctl --vacuum-size="$JOURNAL_KEEP"
fi

step "Delete rotated logs in /var/log ($(bytes_of /var/log -type f \( -name '*.gz' -o -name '*.[0-9]' \)))" \
  find /var/log -type f \( -name '*.gz' -o -name '*.[0-9]' \) -delete

if command -v apt-get >/dev/null; then
  step "Clean apt package cache ($(du -sh /var/cache/apt 2>/dev/null | cut -f1))" apt-get clean
fi

step "Delete files in /tmp older than $TMP_DAYS days ($(bytes_of /tmp -xdev -type f -mtime +"$TMP_DAYS"))" \
  find /tmp -xdev -type f -mtime +"$TMP_DAYS" -delete

step "Delete crash dumps in /var/crash ($(bytes_of /var/crash -type f))" \
  find /var/crash -type f -delete

if command -v docker >/dev/null && docker info >/dev/null 2>&1; then
  step "Remove Docker build cache older than 7 days (default builder only)" \
    docker builder prune -f --filter until=168h
fi

if [ "$APPLY" -eq 1 ]; then
  after=$(df --output=avail -B1 / | tail -1)
  echo
  echo "Freed: $(( (after - before) / 1048576 )) MB"
else
  echo
  echo "Dry run only. Re-run with --apply to free the space."
fi
