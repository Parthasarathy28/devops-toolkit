#!/usr/bin/env bash
# cron-audit.sh - list every scheduled job on a host and flag the ones likely to break.
#
# Covers: user crontabs, /etc/crontab, /etc/cron.d/*, and systemd timers.
# Flags:
#   DUPLICATE   the same command scheduled twice (runs twice, races itself)
#   MISSING     the script/binary at the start of the command does not exist
#   NO-LOG      output not redirected - errors are mailed to nobody and lost
#   NO-LOCK     runs every few minutes with no flock - slow runs pile up
#
# Usage: sudo ./cron-audit.sh        (sudo reads every user's crontab)
# Exit code: 0 nothing flagged, 1 at least one job flagged. Read-only.

set -uo pipefail

flagged=0
jobs_file="$(mktemp)"
trap 'rm -f "$jobs_file"' EXIT

# Emit "<source>|<schedule>|<user>|<command>" for each job.
collect() {
  local u
  if [ "$(id -u)" -eq 0 ]; then
    while IFS=: read -r u _; do
      crontab -l -u "$u" 2>/dev/null | grep -vE '^\s*(#|$)' | grep -vE '^[A-Z_]+=' \
        | awk -v u="$u" '{ if ($1 ~ /^@/) {s=$1; $1=""} else {s=$1" "$2" "$3" "$4" "$5; $1=$2=$3=$4=$5=""}
                           sub(/^ +/, ""); print "crontab:" u "|" s "|" u "|" $0 }'
    done < /etc/passwd
  else
    crontab -l 2>/dev/null | grep -vE '^\s*(#|$)' | grep -vE '^[A-Z_]+=' \
      | awk -v u="$(id -un)" '{ if ($1 ~ /^@/) {s=$1; $1=""} else {s=$1" "$2" "$3" "$4" "$5; $1=$2=$3=$4=$5=""}
                               sub(/^ +/, ""); print "crontab:" u "|" s "|" u "|" $0 }'
  fi
  local f
  for f in /etc/crontab /etc/cron.d/*; do
    [ -r "$f" ] || continue
    grep -vE '^\s*(#|$)' "$f" | grep -vE '^[A-Z_]+=' \
      | awk -v f="$f" '{ if ($1 ~ /^@/) {s=$1; usr=$2; $1=$2=""} else {s=$1" "$2" "$3" "$4" "$5; usr=$6; $1=$2=$3=$4=$5=$6=""}
                         sub(/^ +/, ""); print f "|" s "|" usr "|" $0 }'
  done
}

collect > "$jobs_file"

# How many times each exact command appears (for DUPLICATE).
declare -A seen=()
while IFS='|' read -r _ _ _ c; do seen["$c"]=$(( ${seen["$c"]:-0} + 1 )); done < "$jobs_file"

printf '%-26s %-16s %-10s %-22s %s\n' SOURCE SCHEDULE USER FLAGS COMMAND
while IFS='|' read -r src sched usr cmd; do
  flags=""
  # first word of the command after any leading "cd X &&" or env assignments
  first="$(echo "$cmd" | sed -E 's/^cd [^;&]+(&&|;) *//; s/^([A-Za-z_]+=[^ ]+ +)+//' | awk '{print $1}')"
  case "$first" in
    /*) [ -e "$first" ] || flags+="MISSING " ;;
  esac
  [ "${seen["$cmd"]}" -gt 1 ] && flags+="DUPLICATE "
  [[ "$cmd" == *">"* ]] || flags+="NO-LOG "
  if [[ "$sched" =~ ^\*/([0-9]+)\ \* ]] && [ "${BASH_REMATCH[1]}" -le 15 ] && [[ "$cmd" != *flock* ]]; then
    flags+="NO-LOCK "
  fi
  [ -n "$flags" ] && flagged=1
  printf '%-26s %-16s %-10s %-22s %.70s\n' "${src:0:26}" "$sched" "$usr" "${flags:--}" "$cmd"
done < "$jobs_file"

[ -s "$jobs_file" ] || echo "(no cron jobs found)"

if command -v systemctl >/dev/null; then
  printf '\n== systemd timers\n'
  systemctl list-timers --all --no-pager 2>/dev/null | head -20
fi

printf '\nFlags: DUPLICATE runs twice | MISSING script not found | NO-LOG output lost | NO-LOCK may overlap (use flock -n)\n'
exit "$flagged"
