# devops-toolkit

[![lint](https://github.com/Parthasarathy28/devops-toolkit/actions/workflows/lint.yml/badge.svg)](https://github.com/Parthasarathy28/devops-toolkit/actions/workflows/lint.yml)
![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)

Small, dependency-free scripts, configs and runbooks for the problems that actually
page you on a Linux + Docker server. Each one came from a real incident.

- **Bash only.** No agents, no Python, nothing to install. Copy a script and run it.
- **Read-only or dry-run by default.** Nothing changes until you pass `--apply`.
- **Explains itself.** Each file says what it fixes and why.

![ssl-expiry-check.sh output](docs/ssl-expiry-check.png)

## What's inside

| Problem | Tool |
|---|---|
| Disk 90% full but `docker system df` says "0B reclaimable" | [`scripts/disk-report.sh`](scripts/disk-report.sh) |
| Free space safely (journald, rotated logs, apt, old /tmp, build cache) | [`scripts/safe-cleanup.sh`](scripts/safe-cleanup.sh) |
| Certificates expiring without anyone noticing | [`scripts/ssl-expiry-check.sh`](scripts/ssl-expiry-check.sh) |
| Unhealthy / crash-looping / OOM-killed containers, missing log limits | [`scripts/docker-health.sh`](scripts/docker-health.sh) |
| A backup job that "succeeds" but writes a tiny or stale file (local dir or S3) | [`scripts/backup-check.sh`](scripts/backup-check.sh) |
| Cron jobs that run twice, point at missing scripts, lose their output or overlap | [`scripts/cron-audit.sh`](scripts/cron-audit.sh) |
| Databases and admin UIs listening on 0.0.0.0 (Docker bypasses ufw!) | [`scripts/port-exposure-audit.sh`](scripts/port-exposure-audit.sh) |
| 403 Forbidden on `/blog` of a static or prerendered site | [`nginx/section-redirects.conf`](nginx/section-redirects.conf) |
| Security headers done right | [`nginx/security-headers.conf`](nginx/security-headers.conf) |
| A compose file that avoids the classic outages | [`docker/docker-compose.template.yml`](docker/docker-compose.template.yml) |
| Prometheus + Grafana + alerts in one command | [`monitoring/`](monitoring) |

## Quick start

```bash
git clone https://github.com/Parthasarathy28/devops-toolkit.git
cd devops-toolkit

sudo ./scripts/disk-report.sh                 # what is filling the disk?
sudo ./scripts/safe-cleanup.sh                # what can be freed? (dry run)
./scripts/ssl-expiry-check.sh example.com     # days until the cert expires
./scripts/docker-health.sh                    # which containers need attention?
sudo ./scripts/port-exposure-audit.sh         # what is exposed to the internet?
./scripts/backup-check.sh /var/backups/db     # is last night's backup really there?
sudo ./scripts/cron-audit.sh                  # which cron jobs are broken or duplicated?
```

Scripts exit non-zero when they find a problem, so they work in cron and CI:

```cron
0 8 * * *  /opt/devops-toolkit/scripts/ssl-expiry-check.sh -f /etc/ssl-domains.txt
*/15 * * * * /opt/devops-toolkit/scripts/docker-health.sh >/dev/null || echo "check containers" | mail -s alert you@example.com
```

## Monitoring stack

Prometheus, Alertmanager (Telegram), Grafana, node-exporter and cAdvisor, all bound to
localhost, with alert rules that fire on **trends** (disk full within 24h) instead of
fixed thresholds.

Grafana starts with the Prometheus data source and a **Host + Docker overview**
dashboard already loaded (no clicking through import screens): CPU, memory, disk,
"hours until the disk is full", disk I/O, network, load, top containers by CPU and
memory, container restarts and firing alerts.

```bash
cd monitoring
cp .env.example .env    # set GRAFANA_ADMIN_PASSWORD
# put your Telegram bot token + chat id in alertmanager.yml
docker compose up -d
```

## Runbooks

Step-by-step guides for when it is 2 a.m. and something is down:

- [Disk is full](runbooks/disk-full.md)
- [403 on section URLs of a static site](runbooks/static-site-403.md)
- [Container keeps restarting](runbooks/container-crash-loop.md)
- [SSL certificate expiring](runbooks/ssl-expiry.md)

## Lessons baked in

A few things learned the hard way, each one handled somewhere in this repo:

1. `docker system df` does not count buildx builder volumes. They can hold 10+ GB.
2. A port published as `"5432:5432"` is open to the internet even with ufw enabled.
3. Renaming a compose project's folder silently creates **new, empty** volumes. Pin `name:`.
4. Recreating a service with `:latest` can roll you back. Recreate with the tag that was running.
5. Deleting a log file a process still writes to frees nothing. Truncate it instead.
6. `pkill -f pattern` inside `bash -c "...pattern..."` kills its own shell.
7. Older cAdvisor images silently lose container names on Docker 29 (API 1.41 rejected). Use v0.53+.

## Contributing

Issues and pull requests are welcome, especially new runbooks from real incidents.
Keep scripts in plain Bash, read-only or dry-run by default, and passing ShellCheck.

## License

[MIT](LICENSE)
