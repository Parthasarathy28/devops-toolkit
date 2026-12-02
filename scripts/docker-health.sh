#!/usr/bin/env bash
# docker-health.sh - one-screen health check for every container on a host.
#
# Shows: unhealthy / restarting / exited containers, restart counts,
# OOM kills, top memory users, and containers with no healthcheck or no log limit.
#
# Usage: ./docker-health.sh
# Exit code: 0 healthy, 1 at least one container needs attention.

set -uo pipefail

command -v docker >/dev/null || { echo "docker not found" >&2; exit 2; }
docker info >/dev/null 2>&1 || { echo "cannot talk to the docker daemon (try sudo)" >&2; exit 2; }

problems=0
hr() { printf '\n== %s\n' "$1"; }

hr "Containers that need attention"
printf '%-32s %-12s %-10s %-8s %s\n' NAME STATE HEALTH RESTARTS OOM
while read -r id; do
  # shellcheck disable=SC2016
  read -r name state health restarts oom < <(docker inspect -f \
    '{{.Name}} {{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}} {{.RestartCount}} {{.State.OOMKilled}}' "$id")
  name="${name#/}"
  if [ "$state" != "running" ] || [ "$health" = "unhealthy" ] || [ "$restarts" -gt 3 ] || [ "$oom" = "true" ]; then
    printf '%-32s %-12s %-10s %-8s %s\n' "$name" "$state" "$health" "$restarts" "$oom"
    problems=1
  fi
done < <(docker ps -aq)
[ "$problems" -eq 0 ] && echo "none - all containers running and healthy"

hr "Top 10 by memory"
docker stats --no-stream --format '{{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}' \
  | sort -t$'\t' -k3 -rh | head -10 | column -t -s$'\t'

hr "Running without a healthcheck"
for id in $(docker ps -q); do
  docker inspect -f '{{if not .Config.Healthcheck}}{{.Name}}{{end}}' "$id"
done | sed 's#^/##' | grep . || echo "none"

hr "Running without a log size limit (logs can fill the disk)"
for id in $(docker ps -q); do
  docker inspect -f '{{if and (eq .HostConfig.LogConfig.Type "json-file") (not (index .HostConfig.LogConfig.Config "max-size"))}}{{.Name}}{{end}}' "$id"
done | sed 's#^/##' | grep . || echo "none"

exit "$problems"
