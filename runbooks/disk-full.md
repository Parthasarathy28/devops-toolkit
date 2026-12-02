# Runbook: disk is full (or "Docker says 0B reclaimable")

**Symptoms:** `No space left on device`, builds failing, databases refusing writes,
`df -h` above 90%, yet `docker system df` shows almost nothing reclaimable.

## 1. Find out what is using the space (read-only)

```bash
sudo ./scripts/disk-report.sh
```

Look at, in order:

| Usual suspect | Why `docker system df` misses it | Safe fix |
|---|---|---|
| buildx builder volumes (`buildx_buildkit_*_state`) | They are volumes of a builder container, not "build cache" | `docker buildx prune --builder <name> -f --keep-storage 2gb` |
| journald | Not Docker at all | `journalctl --vacuum-size=200M` |
| One huge rotated log (`syslog.1`, 20 GB+) | Not Docker | Delete it, then fix the noisy service |
| Container `*-json.log` | Counted under containers, not reclaimable | Add `max-size` to the logging options, recreate |
| Deleted-but-open files | `du` cannot see them at all | Restart the process holding them (`lsof +L1`) |
| CI workspaces and old build history | Not Docker | Discard old builds in the CI job settings |

## 2. Free the safe things

```bash
sudo ./scripts/safe-cleanup.sh          # see the plan
sudo ./scripts/safe-cleanup.sh --apply  # do it
```

## 3. Stop it coming back

- Every container: `logging.options.max-size` (see `docker/docker-compose.template.yml`).
- A weekly cron that prunes each buildx builder with `--keep-storage`.
- Alert on the **trend**, not a threshold: `DiskWillFillIn24h` in `monitoring/rules/host-alerts.yml`.

## Never do this on a busy server

- `docker system prune -a --volumes` - deletes volumes, i.e. data.
- `rm` a log file a process still writes to - the space is not freed. Truncate instead: `: > file.log`.
