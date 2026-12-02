#!/usr/bin/env bash
# ssl-expiry-check.sh - days until each TLS certificate expires, with optional alerts.
#
# Usage:
#   ./ssl-expiry-check.sh example.com api.example.com:8443
#   ./ssl-expiry-check.sh -f domains.txt          # one host[:port] per line, # comments ok
#
# Alerts (optional, sent only for certs under WARN_DAYS):
#   TELEGRAM_BOT_TOKEN + TELEGRAM_CHAT_ID   or   SLACK_WEBHOOK_URL
#
# Exit code: 0 all fine, 1 something expires within WARN_DAYS, 2 a check failed.
# Cron example:  0 8 * * * /opt/devops-toolkit/scripts/ssl-expiry-check.sh -f /etc/ssl-domains.txt

set -uo pipefail

WARN_DAYS="${WARN_DAYS:-21}"
hosts=()

if [ "${1:-}" = "-f" ]; then
  [ -r "${2:-}" ] || { echo "Cannot read file: ${2:-}" >&2; exit 2; }
  while IFS= read -r line; do
    line="${line%%#*}"; line="${line// /}"
    [ -n "$line" ] && hosts+=("$line")
  done < "$2"
else
  hosts=("$@")
fi

[ "${#hosts[@]}" -gt 0 ] || { sed -n '2,12p' "$0"; exit 2; }

alert() {
  local msg="$1"
  if [ -n "${TELEGRAM_BOT_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT_ID:-}" ]; then
    curl -fsS -m 10 "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
      --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" --data-urlencode "text=${msg}" >/dev/null || true
  fi
  if [ -n "${SLACK_WEBHOOK_URL:-}" ]; then
    curl -fsS -m 10 -H 'Content-Type: application/json' \
      -d "{\"text\": \"${msg//\"/\\\"}\"}" "$SLACK_WEBHOOK_URL" >/dev/null || true
  fi
}

status=0
now=$(date +%s)
printf '%-40s %8s  %s\n' "HOST" "DAYS" "EXPIRES"

for entry in "${hosts[@]}"; do
  host="${entry%%:*}"
  port="443"
  [[ "$entry" == *:* ]] && port="${entry##*:}"

  end=$(echo | timeout 10 openssl s_client -servername "$host" -connect "$host:$port" 2>/dev/null \
        | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2)

  if [ -z "$end" ]; then
    printf '%-40s %8s  %s\n' "$entry" "ERR" "could not fetch certificate"
    alert "SSL check FAILED for $entry (no certificate returned)"
    status=2
    continue
  fi

  days=$(( ( $(date -d "$end" +%s) - now ) / 86400 ))
  printf '%-40s %8s  %s\n' "$entry" "$days" "$end"

  if [ "$days" -lt "$WARN_DAYS" ]; then
    alert "SSL certificate for $entry expires in $days days ($end)"
    [ "$status" -eq 0 ] && status=1
  fi
done

exit "$status"
