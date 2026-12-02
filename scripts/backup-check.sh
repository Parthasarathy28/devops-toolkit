#!/usr/bin/env bash
# backup-check.sh - is the newest backup recent, big enough, and not suspiciously small?
#
# A backup job that "succeeds" but writes a 0-byte or half-size file is worse than
# a failing one: nobody notices until the restore. This checks the newest file in
# a local directory or an S3 prefix.
#
# Usage:
#   ./backup-check.sh /var/backups/postgres
#   ./backup-check.sh s3://my-bucket/db/daily/
#
# Env:
#   MAX_AGE_HOURS=26   newest backup must be younger than this
#   MIN_BYTES=1024     newest backup must be at least this big
#   MAX_DROP_PCT=50    fail if newest is this % smaller than the one before it
#   PATTERN='*'        only consider files matching this glob (local only)
#
# Exit code: 0 ok, 1 a check failed, 2 could not read the location.

set -uo pipefail

LOC="${1:-}"
MAX_AGE_HOURS="${MAX_AGE_HOURS:-26}"
MIN_BYTES="${MIN_BYTES:-1024}"
MAX_DROP_PCT="${MAX_DROP_PCT:-50}"
PATTERN="${PATTERN:-*}"

[ -n "$LOC" ] || { sed -n '2,19p' "$0"; exit 2; }

# Each listing line: <epoch> <bytes> <name>, newest first.
list_local() {
  find "$LOC" -maxdepth 1 -type f -name "$PATTERN" -printf '%T@ %s %f\n' 2>/dev/null \
    | awk '{printf "%d %s %s\n", $1, $2, $3}' | sort -rn
}

list_s3() {
  command -v aws >/dev/null || { echo "aws CLI not found" >&2; return 1; }
  aws s3 ls "$LOC" 2>/dev/null | awk 'NF>=4 {print $1" "$2, $3, $4}' \
    | while read -r d t size name; do
        printf '%s %s %s\n' "$(date -d "$d $t" +%s)" "$size" "$name"
      done | sort -rn
}

human() { numfmt --to=iec --suffix=B "$1" 2>/dev/null || echo "${1}B"; }

case "$LOC" in
  s3://*) listing="$(list_s3)" ;;
  *)      [ -d "$LOC" ] || { echo "not a directory: $LOC" >&2; exit 2; }
          listing="$(list_local)" ;;
esac

if [ -z "$listing" ]; then
  echo "FAIL  no backup files found in $LOC"
  exit 1
fi

read -r t1 s1 n1 < <(echo "$listing" | sed -n 1p)
read -r _  s2 n2 < <(echo "$listing" | sed -n 2p)

age_h=$(( ( $(date +%s) - t1 ) / 3600 ))
status=0

echo "location : $LOC"
echo "newest   : $n1  ($(human "$s1"), ${age_h}h old)"
[ -n "${n2:-}" ] && echo "previous : $n2  ($(human "$s2"))"
echo

if [ "$age_h" -ge "$MAX_AGE_HOURS" ]; then
  echo "FAIL  newest backup is ${age_h}h old (limit ${MAX_AGE_HOURS}h) - is the job still running?"
  status=1
else
  echo "ok    age ${age_h}h < ${MAX_AGE_HOURS}h"
fi

if [ "$s1" -lt "$MIN_BYTES" ]; then
  echo "FAIL  newest backup is only $(human "$s1") (minimum $(human "$MIN_BYTES"))"
  status=1
else
  echo "ok    size $(human "$s1") >= $(human "$MIN_BYTES")"
fi

if [ -n "${s2:-}" ] && [ "$s2" -gt 0 ]; then
  drop=$(( (s2 - s1) * 100 / s2 ))
  if [ "$drop" -ge "$MAX_DROP_PCT" ]; then
    echo "FAIL  newest is ${drop}% smaller than the previous backup - check for a partial dump"
    status=1
  else
    echo "ok    size change vs previous: $(( -drop ))%"
  fi
fi

exit "$status"
